import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';

import 'sensor_tilt_config.dart';

/// One reading from a 3-axis sensor.
class SensorSample {
  /// Creates a reading.
  const SensorSample(this.x, this.y, this.z, this.timestamp);

  /// X axis: toward the right edge of the screen.
  final double x;

  /// Y axis: toward the top edge of the screen.
  final double y;

  /// Z axis: out of the screen, toward the viewer.
  final double z;

  /// When the reading was taken.
  final DateTime timestamp;
}

/// Turns accelerometer or gyroscope readings into tilt on a
/// [TiltShineController].
///
/// Most apps use the [SensorTilt] widget, which manages a driver for you.
/// Use this class directly when you need control over its lifetime.
class SensorTiltDriver {
  /// Creates a driver. [accelerometer] and [gyroscope] replace the device
  /// sensors, which is useful in tests.
  SensorTiltDriver({
    required this.controller,
    SensorTiltConfig config = const SensorTiltConfig(),
    Stream<SensorSample>? accelerometer,
    Stream<SensorSample>? gyroscope,
    this.onError,
  }) : _config = config,
       _accelerometer = accelerometer,
       _gyroscope = gyroscope;

  /// The card's controller.
  final TiltShineController controller;

  /// Called when the sensor is unavailable or fails, for example on
  /// desktop or in a browser without motion permissions. The driver stops.
  final void Function(Object error)? onError;

  final Stream<SensorSample>? _accelerometer;
  final Stream<SensorSample>? _gyroscope;

  SensorTiltConfig _config;
  StreamSubscription<SensorSample>? _subscription;
  Orientation _screenOrientation = Orientation.portrait;
  // Device quarter turns counter-clockwise, as seen by the user.
  int _quarterTurns = 0;
  // Whether [_quarterTurns] has been read from gravity since the last
  // orientation change.
  bool _turnsLocked = true;

  // Orientation mode: neutral position, in radians.
  ({double roll, double pitch})? _neutral;
  // Motion mode: integrated rotation, in degrees.
  Offset _motionAngle = Offset.zero;
  DateTime? _lastTimestamp;
  Offset _smoothed = Offset.zero;

  /// The current configuration.
  SensorTiltConfig get config => _config;

  /// Changes the configuration. Switching mode restarts the sensors.
  set config(SensorTiltConfig value) {
    if (value == _config) return;
    final restart =
        value.mode != _config.mode ||
        value.samplingPeriod != _config.samplingPeriod;
    _config = value;
    if (restart && isRunning) {
      stop(resetCard: false);
      start();
    }
  }

  /// The orientation of the screen. In landscape, readings are remapped so
  /// that "left" and "up" match the screen; which way the device is turned
  /// is read from gravity in [SensorTiltMode.orientation]. Changing it
  /// re-calibrates. In [SensorTiltMode.motion] there is no gravity reading,
  /// so the device's natural axes are used. [SensorTilt] sets
  /// this for you when [SensorTiltConfig.autoRotate] is on.
  Orientation get screenOrientation => _screenOrientation;
  set screenOrientation(Orientation value) {
    if (value == _screenOrientation) return;
    _screenOrientation = value;
    _quarterTurns = 0;
    _turnsLocked = value == Orientation.portrait;
    calibrate();
  }

  /// Whether readings are being received.
  bool get isRunning => _subscription != null;

  /// The tilt the sensors currently ask for, after smoothing.
  Offset get tilt => _smoothed;

  /// Starts listening to the sensor.
  void start() {
    if (isRunning) return;
    _lastTimestamp = null;
    _subscription = _stream().listen(
      _onSample,
      onError: (Object error) {
        stop();
        onError?.call(error);
      },
      cancelOnError: true,
    );
  }

  /// Stops listening. With [resetCard], the card animates back to flat.
  void stop({bool resetCard = true}) {
    _subscription?.cancel();
    _subscription = null;
    _smoothed = Offset.zero;
    _motionAngle = Offset.zero;
    if (resetCard) controller.reset();
  }

  /// Treats the way the phone is held right now as "flat". Applies to
  /// [SensorTiltMode.orientation]; the next reading becomes the neutral
  /// position.
  void calibrate() {
    _neutral = null;
    _motionAngle = Offset.zero;
  }

  /// Stops listening and releases resources.
  void dispose() => stop(resetCard: false);

  Stream<SensorSample> _stream() {
    switch (_config.mode) {
      case SensorTiltMode.orientation:
        return _accelerometer ??
            accelerometerEventStream(
              samplingPeriod: _config.samplingPeriod,
            ).map((e) => SensorSample(e.x, e.y, e.z, e.timestamp));
      case SensorTiltMode.motion:
        return _gyroscope ??
            gyroscopeEventStream(
              samplingPeriod: _config.samplingPeriod,
            ).map((e) => SensorSample(e.x, e.y, e.z, e.timestamp));
    }
  }

  void _onSample(SensorSample raw) {
    final s = _toScreen(raw);
    final target = switch (_config.mode) {
      SensorTiltMode.orientation => _fromGravity(s),
      SensorTiltMode.motion => _fromRotationRate(s),
    };
    if (target == null) return;

    final k = _config.smoothing;
    _smoothed = Offset.lerp(_smoothed, target, k)!;

    if (controller.isFrozen) return;
    if (_config.pauseWhileInteracting && controller.presence > 0.01) return;
    controller.setTilt(_smoothed, animate: false);
  }

  /// Orientation mode: angle of the gravity vector relative to neutral.
  Offset? _fromGravity(SensorSample s) {
    final g = math.sqrt(s.x * s.x + s.y * s.y + s.z * s.z);
    if (g < 1e-3) return null;
    final roll = math.atan2(s.x, math.sqrt(s.y * s.y + s.z * s.z));
    final pitch = math.atan2(s.y, s.z);
    final neutral = _neutral ??= (roll: roll, pitch: pitch);
    return _toTilt(
      // Right edge down reads negative x; that should lift the right edge.
      dxDegrees: -(roll - neutral.roll) * 180 / math.pi,
      // Top edge away from the viewer lowers y; that should lift the top.
      dyDegrees: _wrap(pitch - neutral.pitch) * 180 / math.pi,
    );
  }

  /// Motion mode: integrate rotation rates with a spring back to flat.
  Offset? _fromRotationRate(SensorSample s) {
    final last = _lastTimestamp;
    _lastTimestamp = s.timestamp;
    if (last == null) return _toTilt(dxDegrees: 0, dyDegrees: 0);
    final dt = s.timestamp.difference(last).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.5) return null;

    final decay = math.exp(-_config.motionDecay * dt);
    const toDeg = 180 / math.pi;
    _motionAngle = Offset(
      (_motionAngle.dx + s.y * dt * toDeg) * decay,
      (_motionAngle.dy + s.x * dt * toDeg) * decay,
    );
    final limit = _config.range;
    _motionAngle = Offset(
      _motionAngle.dx.clamp(-limit, limit),
      _motionAngle.dy.clamp(-limit, limit),
    );
    return _toTilt(dxDegrees: _motionAngle.dx, dyDegrees: _motionAngle.dy);
  }

  /// Rotates a device-axis reading into screen axes.
  SensorSample _toScreen(SensorSample s) {
    if (_screenOrientation == Orientation.portrait) return s;
    // In landscape, gravity tells how the device is turned (the
    // accelerometer reads "up"). Mostly along y: the device is already
    // upright for this screen, as on tablets whose natural orientation is
    // landscape. Mostly along x: a phone turned on its side.
    //
    // The OS only rotates the screen when the device is clearly on its side,
    // so read it once from the first clear reading, then keep it until the
    // orientation changes again. Tilting during use cannot flip the axes.
    if (!_turnsLocked && _config.mode == SensorTiltMode.orientation) {
      final ax = s.x.abs();
      final ay = s.y.abs();
      if (math.max(ax, ay) > 5 && math.max(ax, ay) > 1.5 * math.min(ax, ay)) {
        _quarterTurns = ay > ax ? 0 : (s.x > 0 ? 1 : 3);
        _turnsLocked = true;
        calibrate();
      }
    }
    return switch (_quarterTurns) {
      1 => SensorSample(-s.y, s.x, s.z, s.timestamp),
      3 => SensorSample(s.y, -s.x, s.z, s.timestamp),
      _ => s,
    };
  }

  Offset _toTilt({required double dxDegrees, required double dyDegrees}) {
    var dx = (dxDegrees / _config.range).clamp(-1.0, 1.0);
    var dy = (dyDegrees / _config.range).clamp(-1.0, 1.0);
    if (_config.invertX) dx = -dx;
    if (_config.invertY) dy = -dy;
    return Offset(dx, dy);
  }

  static double _wrap(double radians) {
    var r = radians;
    while (r > math.pi) {
      r -= 2 * math.pi;
    }
    while (r < -math.pi) {
      r += 2 * math.pi;
    }
    return r;
  }
}
