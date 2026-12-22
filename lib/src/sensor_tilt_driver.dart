import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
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
///
/// Readings set a target; the card moves toward it on the display's frames
/// when a [vsync] is given, so it stays smooth on 60, 90 and 120 Hz screens
/// whatever the sensor rate. Without a [vsync] the card is updated on each
/// reading instead, with the same time-based smoothing.
///
/// Tilt is sent with [TiltSource.sensor], so the card's
/// [TiltConfig.axis], [TiltConfig.invert], reduce-motion setting and
/// freezing apply.
class SensorTiltDriver {
  /// Creates a driver. [accelerometer] and [gyroscope] replace the device
  /// sensors, which is useful in tests.
  SensorTiltDriver({
    required this.controller,
    SensorTiltConfig config = const SensorTiltConfig(),
    Stream<SensorSample>? accelerometer,
    Stream<SensorSample>? gyroscope,
    this.onError,
    TickerProvider? vsync,
  }) : _config = config,
       _accelerometer = accelerometer,
       _gyroscope = gyroscope,
       _vsync = vsync;

  /// The card's controller.
  final TiltShineController controller;

  /// Called when the sensor is unavailable or fails, for example on
  /// desktop, or sends nothing within [SensorTiltConfig.noDataTimeout], for
  /// example in a browser without motion permission. The driver stops and
  /// keeps the error in [error].
  void Function(Object error)? onError;

  final Stream<SensorSample>? _accelerometer;
  final Stream<SensorSample>? _gyroscope;
  final TickerProvider? _vsync;

  SensorTiltConfig _config;
  StreamSubscription<SensorSample>? _subscription;
  // Motion mode in landscape: reads gravity until the device's turn is known.
  StreamSubscription<SensorSample>? _turnProbe;
  Timer? _noDataTimer;
  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  Object? _error;

  Orientation _screenOrientation = Orientation.portrait;
  // Device quarter turns counter-clockwise, as seen by the user.
  int _quarterTurns = 0;
  // Whether [_quarterTurns] has been read from gravity since the last
  // orientation change.
  bool _turnsLocked = true;

  // Orientation mode: neutral position, in radians, and the readings
  // collected to find it.
  ({double roll, double pitch})? _neutral;
  final List<SensorSample> _calibration = [];
  // Motion mode: integrated rotation, in degrees.
  Offset _motionAngle = Offset.zero;
  DateTime? _lastTimestamp;

  // The tilt the latest reading asks for, and the smoothed tilt sent to
  // the card. [_target] is null until the first usable reading.
  Offset? _target;
  Offset _smoothed = Offset.zero;
  bool _hasSmoothed = false;

  // Hand-off: blend from the card's own tilt to the sensor's.
  bool _handoffPending = true;
  double _handoffLeft = 0;

  /// The current configuration.
  SensorTiltConfig get config => _config;

  /// Changes the configuration. Switching mode or sampling period restarts
  /// the sensors.
  set config(SensorTiltConfig value) {
    if (value == _config) return;
    final restart =
        value.mode != _config.mode ||
        value.samplingPeriod != _config.samplingPeriod;
    final recalibrate = value.calibrationSamples != _config.calibrationSamples;
    _config = value;
    if (recalibrate) calibrate();
    if (restart && isRunning) {
      stop(resetCard: false);
      start();
    }
  }

  /// The orientation of the screen. In landscape, readings are remapped so
  /// that "left" and "up" match the screen; which way the device is turned
  /// is read from gravity, in [SensorTiltMode.motion] too. Changing it
  /// re-calibrates. [SensorTilt] sets this for you when
  /// [SensorTiltConfig.autoRotate] is on.
  Orientation get screenOrientation => _screenOrientation;
  set screenOrientation(Orientation value) {
    if (value == _screenOrientation) return;
    _screenOrientation = value;
    _quarterTurns = 0;
    _turnsLocked = value == Orientation.portrait;
    calibrate();
    if (isRunning) _syncTurnProbe();
  }

  /// Whether readings are being received.
  bool get isRunning => _subscription != null;

  /// The error that stopped the driver, if any. Cleared by [start].
  Object? get error => _error;

  /// The tilt the sensors currently ask for, after smoothing.
  Offset get tilt => _smoothed;

  /// Starts listening to the sensor. Clears [error].
  void start() {
    if (isRunning) return;
    _error = null;
    _lastTimestamp = null;
    _lastStepTimestamp = null;
    _target = null;
    _hasSmoothed = false;
    _handoffPending = true;
    _handoffLeft = 0;
    _subscription = _stream(
      _config.mode,
    ).listen(_onSample, onError: _fail, cancelOnError: true);
    final timeout = _config.noDataTimeout;
    if (timeout != null) {
      _noDataTimer = Timer(timeout, () {
        _fail(
          TimeoutException(
            'No motion sensor readings within $timeout. The device or '
            'browser may have no motion sensors, or need permission '
            '(see requestMotionPermission).',
            timeout,
          ),
        );
      });
    }
    _syncTurnProbe();
  }

  /// Stops listening. With [resetCard], the card animates back to flat.
  void stop({bool resetCard = true}) {
    _subscription?.cancel();
    _subscription = null;
    _turnProbe?.cancel();
    _turnProbe = null;
    _noDataTimer?.cancel();
    _noDataTimer = null;
    _ticker?.stop();
    _unwatchController();
    _smoothed = Offset.zero;
    _target = null;
    _motionAngle = Offset.zero;
    if (resetCard) controller.reset();
  }

  /// Treats the way the phone is held right now as "flat". Applies to
  /// [SensorTiltMode.orientation]: the next
  /// [SensorTiltConfig.calibrationSamples] readings are averaged into the
  /// neutral position. In [SensorTiltMode.motion] it returns the card to
  /// flat.
  void calibrate() {
    _neutral = null;
    _calibration.clear();
    _motionAngle = Offset.zero;
  }

  /// Stops listening and releases resources.
  void dispose() {
    stop(resetCard: false);
    _ticker?.dispose();
    _ticker = null;
  }

  void _fail(Object error) {
    stop();
    _error = error;
    onError?.call(error);
  }

  Stream<SensorSample> _stream(SensorTiltMode mode) {
    switch (mode) {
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

  /// In motion mode the gyroscope cannot tell which way a landscape device
  /// is turned, so read gravity until it is known.
  void _syncTurnProbe() {
    final needed =
        _config.mode == SensorTiltMode.motion &&
        !_turnsLocked &&
        _subscription != null;
    if (!needed) {
      _turnProbe?.cancel();
      _turnProbe = null;
      return;
    }
    _turnProbe ??= _stream(SensorTiltMode.orientation).listen(
      (s) {
        _detectTurns(s);
        if (_turnsLocked) {
          _turnProbe?.cancel();
          _turnProbe = null;
        }
      },
      // Without gravity the device's natural axes are used.
      onError: (Object _) => _turnProbe = null,
      cancelOnError: true,
    );
  }

  void _onSample(SensorSample raw) {
    _noDataTimer?.cancel();
    _noDataTimer = null;
    if (_config.mode == SensorTiltMode.orientation) _detectTurns(raw);
    final s = _toScreen(raw);
    final target = switch (_config.mode) {
      SensorTiltMode.orientation => _fromGravity(s),
      SensorTiltMode.motion => _fromRotationRate(s),
    };
    if (target == null) return;
    _target = target;

    final vsync = _vsync;
    if (vsync == null) {
      // No frames to follow: step on each reading, by the time since the
      // last one.
      _step(_sampleInterval(raw));
      return;
    }
    final ticker = _ticker ??= vsync.createTicker(_onTick);
    if (!ticker.isActive) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  DateTime? _lastStepTimestamp;

  double _sampleInterval(SensorSample s) {
    final last = _lastStepTimestamp;
    _lastStepTimestamp = s.timestamp;
    final period = _config.samplingPeriod.inMicroseconds / 1e6;
    if (last == null) return period;
    final dt = s.timestamp.difference(last).inMicroseconds / 1e6;
    // Equal or out-of-order timestamps: assume the nominal period.
    return dt > 0 && dt < 0.5 ? dt : period;
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final settled = _step(dt);
    if (settled) _ticker?.stop();
  }

  /// Moves the smoothed tilt [dt] seconds toward the target and sends it to
  /// the card. Returns whether there is nothing left to animate.
  bool _step(double dt) {
    final target = _target;
    if (target == null) return true;

    if (!_hasSmoothed) {
      // Start at the reading; the hand-off blends the card there.
      _smoothed = target;
      _hasSmoothed = true;
    } else {
      _smoothed = Offset.lerp(_smoothed, target, _blend(dt))!;
    }

    // Touch wins. A frozen card ignores sensor tilt anyway; both are
    // tracked here so the card blends back instead of jumping afterwards.
    if (_blocked) {
      _handoffPending = true;
      // No frames needed until the card is free again.
      _watchController();
      return true;
    }

    if (_handoffPending) {
      _handoffPending = false;
      _handoffLeft = _config.handoffDuration.inMicroseconds / 1e6;
      if (_handoffLeft > 0) {
        controller.setTilt(
          _smoothed,
          duration: _config.handoffDuration,
          curve: Curves.easeInOut,
          source: TiltSource.sensor,
        );
        return false;
      }
    }
    if (_handoffLeft > 0) {
      // Let the hand-off animation run; a direct update would cut it short.
      _handoffLeft -= dt;
      return false;
    }

    controller.setTilt(_smoothed, animate: false, source: TiltSource.sensor);
    return (_smoothed - target).distance < 1e-4;
  }

  bool get _blocked =>
      (_config.pauseWhileInteracting && controller.presence > 0.01) ||
      controller.isFrozen;

  bool _watching = false;

  void _watchController() {
    if (_vsync == null || _watching) return;
    _watching = true;
    controller.addListener(_onControllerChanged);
  }

  void _unwatchController() {
    if (!_watching) return;
    _watching = false;
    controller.removeListener(_onControllerChanged);
  }

  /// Restarts the frames once touch ends or the card is unfrozen.
  void _onControllerChanged() {
    if (_blocked) return;
    _unwatchController();
    final ticker = _ticker;
    if (ticker != null && !ticker.isActive && _subscription != null) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  /// The fraction of the way to the target to move in [dt] seconds, such
  /// that one [SensorTiltConfig.samplingPeriod] moves
  /// [SensorTiltConfig.smoothing] of the way.
  double _blend(double dt) {
    final k = _config.smoothing;
    if (k >= 1) return 1;
    if (dt <= 0) return 0;
    final period = _config.samplingPeriod.inMicroseconds / 1e6;
    if (period <= 0) return 1;
    // k = 1 - exp(-period / tau)  =>  blend = 1 - (1 - k)^(dt / period).
    return 1 - math.pow(1 - k, dt / period).toDouble();
  }

  /// Orientation mode: angle of the gravity vector relative to neutral.
  Offset? _fromGravity(SensorSample s) {
    final g = math.sqrt(s.x * s.x + s.y * s.y + s.z * s.z);
    if (g < 1e-3) return null;
    var neutral = _neutral;
    if (neutral == null) {
      _calibration.add(s);
      if (_calibration.length < _config.calibrationSamples) return null;
      // Average the vectors, not the angles, which can wrap around.
      var x = 0.0, y = 0.0, z = 0.0;
      for (final c in _calibration) {
        x += c.x;
        y += c.y;
        z += c.z;
      }
      _calibration.clear();
      neutral = _neutral = _angles(x, y, z);
    }
    final a = _angles(s.x, s.y, s.z);
    return _toTilt(
      // Right edge down reads negative x; that should lift the right edge.
      dxDegrees: -(a.roll - neutral.roll) * 180 / math.pi,
      // Top edge away from the viewer lowers y; that should lift the top.
      dyDegrees: _wrap(a.pitch - neutral.pitch) * 180 / math.pi,
    );
  }

  static ({double roll, double pitch}) _angles(double x, double y, double z) =>
      (roll: math.atan2(x, math.sqrt(y * y + z * z)), pitch: math.atan2(y, z));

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

  /// Reads which way a landscape device is turned from a gravity reading.
  ///
  /// Mostly along y: the device is already upright for this screen, as on
  /// tablets whose natural orientation is landscape. Mostly along x: a phone
  /// turned on its side. The OS only rotates the screen when the device is
  /// clearly on its side, so this is read once from the first clear reading
  /// and kept until the orientation changes again. Tilting during use
  /// cannot flip the axes.
  void _detectTurns(SensorSample gravity) {
    if (_turnsLocked) return;
    final ax = gravity.x.abs();
    final ay = gravity.y.abs();
    if (math.max(ax, ay) > 5 && math.max(ax, ay) > 1.5 * math.min(ax, ay)) {
      _quarterTurns = ay > ax ? 0 : (gravity.x > 0 ? 1 : 3);
      _turnsLocked = true;
      calibrate();
    }
  }

  /// Rotates a device-axis reading, from either sensor, into screen axes.
  SensorSample _toScreen(SensorSample s) {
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
