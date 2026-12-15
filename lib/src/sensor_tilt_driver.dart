import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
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

  void _onSample(SensorSample s) {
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
