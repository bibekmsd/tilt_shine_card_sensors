import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';

import 'device_sensors.dart';
import 'sensor_sample.dart';
import 'sensor_tilt_config.dart';

/// What a [SensorTiltSource] tells the drivers that follow it. Not exported.
class SensorTiltFollower {
  /// Creates a follower.
  const SensorTiltFollower({
    required this.onTarget,
    required this.onRestart,
    required this.onFailure,
  });

  /// There is a new [SensorTiltSource.target], from a reading taken at
  /// [timestamp].
  final void Function(DateTime timestamp) onTarget;

  /// The sensors were started again from scratch.
  final void Function() onRestart;

  /// The sensors stopped with [error].
  final void Function(Object error) onFailure;
}

/// Reads the motion sensors and works out how far cards should tilt.
///
/// One source can serve any number of cards: the sensors are read and the
/// neutral position is found once, and the cards move together. They run
/// while at least one driver that uses the source does.
///
/// With widgets, use [SensorTiltScope], which has one. Without, give the
/// same source to several drivers:
///
/// ```dart
/// final source = SensorTiltSource(config: const SensorTiltConfig(range: 20));
/// final drivers = [
///   for (final controller in controllers)
///     SensorTiltDriver.shared(source: source, controller: controller)..start(),
/// ];
/// source.calibrate(); // all cards
/// ```
class SensorTiltSource {
  /// Creates a source. [accelerometer] and [gyroscope] replace the device
  /// sensors, which is useful in tests. Use broadcast streams, as they are
  /// listened to again after a pause.
  SensorTiltSource({
    SensorTiltConfig config = const SensorTiltConfig(),
    Stream<SensorSample>? accelerometer,
    Stream<SensorSample>? gyroscope,
    this.onError,
  }) : _config = config,
       _accelerometerStream = accelerometer,
       _gyroscopeStream = gyroscope;

  /// Called once when the sensors are unavailable or fail. Each driver
  /// reports the error too.
  void Function(Object error)? onError;

  final Stream<SensorSample>? _accelerometerStream;
  final Stream<SensorSample>? _gyroscopeStream;

  SensorTiltConfig _config;
  final Set<SensorTiltFollower> _followers = {};
  bool _running = false;
  Object? _error;
  Timer? _noDataTimer;

  SensorFeed? _accelerometer;
  SensorFeed? _gyroscope;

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
  // Where the phone was when it last moved out of the jitter zone, in
  // degrees.
  Offset? _held;

  // Fusion: which way is up, in device axes, and when each sensor last
  // changed it.
  SensorSample? _up;
  DateTime? _lastTurn;

  // Motion mode: integrated rotation, in degrees.
  Offset _motionAngle = Offset.zero;
  DateTime? _lastRate;

  // Saving power: since when the phone has been still, and how it was held.
  bool _idle = false;
  DateTime? _stillSince;
  SensorSample? _stillAt;

  Offset? _target;

  /// The tilt the latest reading asks for, before smoothing, or `null`
  /// until there is one.
  Offset? get target => _target;

  /// Whether readings are being received.
  bool get isRunning => _running;

  /// The error that stopped the sensors, if any. Cleared by [retry] and when
  /// a driver is started.
  Object? get error => _error;

  /// How often readings are asked for at the moment. Differs from
  /// [SensorTiltConfig.samplingPeriod] when [SensorTiltConfig.sampling]
  /// saves power.
  Duration get samplingPeriod {
    final period = switch (_config.sampling) {
      SensorSampling.lowPower => _config.samplingPeriod * 3,
      _ => _config.samplingPeriod,
    };
    return _idle && period < _idlePeriod ? _idlePeriod : period;
  }

  static const Duration _idlePeriod = Duration(milliseconds: 200);
  static const Duration _idleAfter = Duration(seconds: 2);

  /// The current configuration.
  SensorTiltConfig get config => _config;

  /// Changes the configuration, for all cards. Switching mode, fusion or
  /// sampling period restarts the sensors.
  set config(SensorTiltConfig value) {
    if (value == _config) return;
    final old = _config;
    _config = value;
    if (value.calibrationSamples != old.calibrationSamples) calibrate();
    if (value.jitterZone != old.jitterZone) _held = null;
    if (!_running) return;
    if (value.mode != old.mode ||
        value.fusion != old.fusion ||
        value.samplingPeriod != old.samplingPeriod) {
      _stop();
      _start();
    } else if (value.sampling != old.sampling) {
      _wake();
    }
  }

  /// The orientation of the screen. In landscape, readings are remapped so
  /// that "left" and "up" match the screen; which way the device is turned
  /// is read from gravity, in [SensorTiltMode.motion] too. Changing it
  /// re-calibrates. The widgets set this when [SensorTiltConfig.autoRotate]
  /// is on.
  Orientation get screenOrientation => _screenOrientation;
  set screenOrientation(Orientation value) {
    if (value == _screenOrientation) return;
    _screenOrientation = value;
    _quarterTurns = 0;
    _turnsLocked = value == Orientation.portrait;
    calibrate();
    _syncFeeds();
  }

  /// Treats the way the phone is held right now as "flat", for all cards.
  /// See [SensorTiltDriver.calibrate].
  void calibrate() {
    _neutral = null;
    _calibration.clear();
    _held = null;
    _motionAngle = Offset.zero;
    _wake();
  }

  /// Stops the sensors for good. Dispose the drivers first.
  void dispose() {
    _followers.clear();
    _stop();
  }

  /// Starts the sensors again after an [error], for all cards. Call this
  /// after the user has given permission, for example. Does nothing while
  /// they run or no driver is started.
  void retry() {
    if (!_running && _followers.isNotEmpty) _start();
  }

  /// Starts sending to [follower], and the sensors if they are off and have
  /// not failed.
  @internal
  void follow(SensorTiltFollower follower) {
    _followers.add(follower);
    if (!_running && _error == null) _start();
  }

  /// Stops sending to [follower], and the sensors if it was the last one.
  @internal
  void unfollow(SensorTiltFollower follower) {
    if (_followers.remove(follower) && _followers.isEmpty) _stop();
  }

  void _start() {
    _running = true;
    _error = null;
    _noGyroscope = false;
    for (final follower in _followers.toList()) {
      follower.onRestart();
    }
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
    _syncFeeds();
  }

  void _stop() {
    _running = false;
    _noDataTimer?.cancel();
    _noDataTimer = null;
    _syncFeeds();
    _target = null;
    _motionAngle = Offset.zero;
    _lastRate = null;
    _up = null;
    _held = null;
    _idle = false;
    _stillSince = null;
    _stillAt = null;
  }

  void _fail(Object error) {
    if (!_running) return;
    _stop();
    _error = error;
    for (final follower in _followers.toList()) {
      follower.onFailure(error);
    }
    onError?.call(error);
  }

  // ---- Sensors ----

  bool get _fusing =>
      _config.fusion && _config.mode == SensorTiltMode.orientation;

  /// Turns each sensor on or off, as needed right now.
  void _syncFeeds() {
    final motion = _config.mode == SensorTiltMode.motion;
    // In motion mode the gyroscope cannot tell which way a landscape device
    // is turned, so gravity is read until that is known.
    if (_running && (!motion || !_turnsLocked)) {
      _accelerometer ??= _listen(
        _accelerometerStream,
        DeviceSensor.accelerometer,
        motion ? _onTurnProbe : _onGravity,
        (error) {
          _accelerometer = null;
          // Without gravity, motion mode uses the device's natural axes.
          if (_config.mode == SensorTiltMode.orientation) _fail(error);
        },
      );
    } else {
      _accelerometer?.cancel();
      _accelerometer = null;
    }

    // Fusion does without the gyroscope, which needs the most power, while
    // the phone is still.
    if (_running && (motion || (_fusing && !_idle && !_noGyroscope))) {
      _gyroscope ??= _listen(
        _gyroscopeStream,
        DeviceSensor.gyroscope,
        motion ? _onRotation : _onTurn,
        (error) {
          _gyroscope = null;
          if (_config.mode == SensorTiltMode.motion) {
            _fail(error);
          } else {
            // Gravity alone works too.
            _noGyroscope = true;
          }
        },
      );
    } else {
      _gyroscope?.cancel();
      _gyroscope = null;
      _lastTurn = null;
    }
  }

  // Set when the gyroscope failed while fusing, not to ask for it again.
  bool _noGyroscope = false;

  SensorFeed _listen(
    Stream<SensorSample>? stream,
    DeviceSensor device,
    void Function(SensorSample) onData,
    void Function(Object) onError,
  ) => stream != null
      ? SensorFeed.of(stream, onData: onData, onError: onError)
      : device.listen(period: samplingPeriod, onData: onData, onError: onError);

  void _gotData() {
    _noDataTimer?.cancel();
    _noDataTimer = null;
  }

  void _send(Offset? target, DateTime timestamp) {
    if (target == null) return;
    _target = target;
    for (final follower in _followers.toList()) {
      follower.onTarget(timestamp);
    }
  }

  // ---- Saving power ----

  /// Reads less often once the phone has been still for a while.
  void _setStill(bool still, DateTime now) {
    if (_config.sampling == SensorSampling.standard) return;
    if (!still) {
      _stillSince = now;
      if (_idle) _wake();
      return;
    }
    final since = _stillSince ??= now;
    if (!_idle && now.difference(since) >= _idleAfter) {
      _idle = true;
      _applyPeriod();
    }
  }

  void _wake() {
    _idle = false;
    _stillSince = null;
    _stillAt = null;
    _applyPeriod();
  }

  void _applyPeriod() {
    _accelerometer?.period = samplingPeriod;
    _gyroscope?.period = samplingPeriod;
    _syncFeeds();
  }

  // ---- Orientation mode ----

  void _onGravity(SensorSample raw) {
    _gotData();
    _detectTurns(raw);

    final reference = _stillAt;
    // One degree: more than the noise of the sensor, less than a movement
    // anyone would notice on the card.
    final still = reference != null && _cosine(raw, reference) > 0.99985;
    if (!still) _stillAt = raw;
    _setStill(still, raw.timestamp);

    // With fusion the card is moved by the gyroscope's readings; here they
    // are only corrected.
    final corrects = _canCorrect(raw);
    final up = _correctUp(raw, corrects);
    if (!corrects) _send(_fromGravity(_toScreen(up)), raw.timestamp);
  }

  static double _length(SensorSample s) =>
      math.sqrt(s.x * s.x + s.y * s.y + s.z * s.z);

  static double _cosine(SensorSample a, SensorSample b) {
    final lengths = _length(a) * _length(b);
    return lengths < 1e-6 ? 0 : (a.x * b.x + a.y * b.y + a.z * b.z) / lengths;
  }

  /// How long gravity takes to correct the gyroscope, in seconds. Long
  /// enough to ignore shaking, short enough to hide the gyroscope's drift.
  static const double _correctionTime = 0.5;

  /// Whether the gyroscope is keeping [_up] current, so that [raw] only
  /// needs to correct it.
  bool _canCorrect(SensorSample raw) {
    final lastTurn = _lastTurn;
    return _fusing &&
        _up != null &&
        _neutral != null &&
        lastTurn != null &&
        raw.timestamp.difference(lastTurn).inMilliseconds.abs() <= 250;
  }

  /// Fusion, slow half: pulls [_up] toward the accelerometer's reading,
  /// which is right on average but also feels every push.
  ///
  /// Readings are averaged as they are. Making them equally long, or trusting
  /// those less that are not as long as gravity, favours one half of each
  /// shake, and leaves the card tilted while the phone is shaken.
  ///
  /// Without fusion, and while the gyroscope sends nothing, the reading is
  /// used as it is.
  SensorSample _correctUp(SensorSample raw, bool corrects) {
    final up = _up;
    if (!corrects || up == null) return _up = raw;
    final dt = raw.timestamp.difference(up.timestamp).inMicroseconds / 1e6;
    if (dt <= 0) return up;
    final blend = dt / (_correctionTime + dt);
    return _up = SensorSample(
      up.x + (raw.x - up.x) * blend,
      up.y + (raw.y - up.y) * blend,
      up.z + (raw.z - up.z) * blend,
      raw.timestamp,
    );
  }

  /// Fusion, fast half: turns [_up] with the phone.
  void _onTurn(SensorSample rate) {
    final last = _lastTurn;
    _lastTurn = rate.timestamp;
    final up = _up;
    if (last == null || up == null || _neutral == null) return;
    final dt = rate.timestamp.difference(last).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.25) return;
    final speed = _length(rate);
    if (speed > 0) {
      // As the phone turns one way, the world turns the other way for it:
      // rotate by -angle about the axis (x, y, z).
      final x = rate.x / speed, y = rate.y / speed, z = rate.z / speed;
      final angle = speed * dt;
      final sin = -math.sin(angle);
      final cos = math.cos(angle);
      final along = (x * up.x + y * up.y + z * up.z) * (1 - cos);
      _up = SensorSample(
        up.x * cos + (y * up.z - z * up.y) * sin + x * along,
        up.y * cos + (z * up.x - x * up.z) * sin + y * along,
        up.z * cos + (x * up.y - y * up.x) * sin + z * along,
        // Still the time of the last correction.
        up.timestamp,
      );
    }
    _send(_fromGravity(_toScreen(_up!)), rate.timestamp);
  }

  /// The angle of the gravity vector relative to neutral.
  Offset? _fromGravity(SensorSample s) {
    if (_length(s) < 1e-3) return null;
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
      _steady(
        Offset(
          // Right edge down reads negative x; that should lift the right
          // edge.
          -(a.roll - neutral.roll) * 180 / math.pi,
          // Top edge away from the viewer lowers y; that should lift the
          // top.
          _wrap(a.pitch - neutral.pitch) * 180 / math.pi,
        ),
      ),
    );
  }

  /// Keeps the angle until the phone moves out of the jitter zone, and then
  /// drags it along at that distance, so nothing jumps.
  Offset _steady(Offset degrees) {
    final zone = _config.jitterZone;
    if (zone <= 0) return degrees;
    final held = _held ??= degrees;
    final moved = degrees - held;
    final distance = moved.distance;
    return distance <= zone
        ? held
        : _held = held + moved * ((distance - zone) / distance);
  }

  static ({double roll, double pitch}) _angles(double x, double y, double z) =>
      (roll: math.atan2(x, math.sqrt(y * y + z * z)), pitch: math.atan2(y, z));

  // ---- Motion mode ----

  void _onTurnProbe(SensorSample raw) {
    _detectTurns(raw);
    if (_turnsLocked) _syncFeeds();
  }

  /// Integrates rotation rates with a spring back to flat.
  void _onRotation(SensorSample raw) {
    _gotData();
    final s = _toScreen(raw);
    final last = _lastRate;
    _lastRate = s.timestamp;
    if (last == null) {
      _send(Offset.zero, s.timestamp);
      return;
    }
    final dt = s.timestamp.difference(last).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.5) return;

    final decay = math.exp(-_config.motionDecay * dt);
    const toDeg = 180 / math.pi;
    final limit = _config.range;
    _motionAngle = Offset(
      ((_motionAngle.dx + s.y * dt * toDeg) * decay).clamp(-limit, limit),
      ((_motionAngle.dy + s.x * dt * toDeg) * decay).clamp(-limit, limit),
    );
    // About 3 degrees per second, and back at flat.
    _setStill(
      _length(raw) < 0.05 &&
          (_config.motionDecay == 0 || _motionAngle.distance < 0.1),
      raw.timestamp,
    );
    _send(_toTilt(_motionAngle), s.timestamp);
  }

  // ---- Axes ----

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

  /// Turns [degrees] into a tilt: nothing inside the dead zone, and from its
  /// edge evenly up to the full tilt at [SensorTiltConfig.range].
  Offset _toTilt(Offset degrees) {
    final zone = _config.deadZone;
    final distance = degrees.distance;
    if (distance <= zone) return Offset.zero;
    final d = degrees * ((distance - zone) / distance / (_config.range - zone));
    final dx = d.dx.clamp(-1.0, 1.0);
    final dy = d.dy.clamp(-1.0, 1.0);
    return Offset(_config.invertX ? -dx : dx, _config.invertY ? -dy : dy);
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
