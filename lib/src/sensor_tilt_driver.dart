import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';

import 'sensor_sample.dart';
import 'sensor_tilt_config.dart';
import 'sensor_tilt_source.dart';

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
///
/// For several cards, create one [SensorTiltSource] and give it to a
/// [SensorTiltDriver.shared] for each.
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
  }) : source = SensorTiltSource(
         config: config,
         accelerometer: accelerometer,
         gyroscope: gyroscope,
       ),
       _ownsSource = true,
       _vsync = vsync;

  /// Creates a driver that follows a [source] it shares with others. The
  /// [source] is not disposed with it.
  SensorTiltDriver.shared({
    required this.source,
    required this.controller,
    this.onError,
    TickerProvider? vsync,
  }) : _ownsSource = false,
       _vsync = vsync;

  /// Where the tilt comes from: the sensors and what is made of them.
  final SensorTiltSource source;

  final bool _ownsSource;

  /// The card's controller.
  final TiltShineController controller;

  /// Called when the sensor is unavailable or fails, for example on
  /// desktop, or sends nothing within [SensorTiltConfig.noDataTimeout], for
  /// example in a browser without motion permission. The driver stops and
  /// keeps the error in [error].
  void Function(Object error)? onError;

  final TickerProvider? _vsync;

  late final SensorTiltFollower _follower = SensorTiltFollower(
    onTarget: _onTarget,
    onRestart: _onRestart,
    onFailure: _onFailure,
  );

  // Whether [start] was called, and not [stop]. Stays set after an error, so
  // that this card runs again when another one sharing the source retries.
  bool _started = false;
  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  DateTime? _lastStepTimestamp;

  // The smoothed tilt sent to the card.
  Offset _smoothed = Offset.zero;
  bool _hasSmoothed = false;
  // What the card showed after the last update.
  ({Offset tilt, bool attached})? _shown;

  // Hand-off: blend from the card's own tilt to the sensor's.
  bool _handoffPending = true;
  double _handoffLeft = 0;

  /// The current configuration.
  SensorTiltConfig get config => source.config;

  /// Changes the configuration, for every card that shares the [source].
  /// Switching mode, fusion or sampling period restarts the sensors.
  set config(SensorTiltConfig value) => source.config = value;

  /// See [SensorTiltSource.screenOrientation].
  Orientation get screenOrientation => source.screenOrientation;
  set screenOrientation(Orientation value) => source.screenOrientation = value;

  /// Whether readings are being received.
  bool get isRunning => _started && source.isRunning;

  /// Whether the driver was started and not stopped, even if the sensors
  /// failed since.
  @internal
  bool get isStarted => _started;

  /// The error that stopped the sensors, if any. Cleared by [start].
  Object? get error => source.error;

  /// The tilt the sensors currently ask for, after smoothing.
  Offset get tilt => _smoothed;

  /// Starts following the sensors. Clears [error].
  void start() {
    if (isRunning) return;
    join();
    source.retry();
  }

  /// Like [start], but does not try again after an [error]: the driver then
  /// runs once something else calls [SensorTiltSource.retry].
  @internal
  void join() {
    if (_started) return;
    _started = true;
    _onRestart();
    source.follow(_follower);
  }

  /// Stops following the sensors. They are turned off unless another driver
  /// uses the same [source]. With [resetCard], the card animates back to
  /// flat.
  void stop({bool resetCard = true}) {
    _started = false;
    source.unfollow(_follower);
    _halt(resetCard: resetCard);
  }

  void _halt({required bool resetCard}) {
    _ticker?.stop();
    _unwatchController();
    _smoothed = Offset.zero;
    if (resetCard) controller.reset();
  }

  /// Treats the way the phone is held right now as "flat". Applies to
  /// [SensorTiltMode.orientation]: the next
  /// [SensorTiltConfig.calibrationSamples] readings are averaged into the
  /// neutral position. In [SensorTiltMode.motion] it returns the card to
  /// flat. With a shared [source], this is for all its cards.
  void calibrate() => source.calibrate();

  /// Stops listening and releases resources.
  void dispose() {
    stop(resetCard: false);
    _ticker?.dispose();
    _ticker = null;
    if (_ownsSource) source.dispose();
  }

  void _onFailure(Object error) {
    _halt(resetCard: true);
    onError?.call(error);
  }

  void _onRestart() {
    _lastStepTimestamp = null;
    _hasSmoothed = false;
    _handoffPending = true;
    _handoffLeft = 0;
    _shown = null;
  }

  ({Offset tilt, bool attached}) get _showing =>
      (tilt: controller.tilt, attached: controller.isAttached);

  void _onTarget(DateTime timestamp) {
    final vsync = _vsync;
    if (vsync == null) {
      // No frames to follow: step on each reading, by the time since the
      // last one.
      _step(_sampleInterval(timestamp));
      return;
    }
    // While the card is touched or frozen, no frames are needed for it.
    if (_watching && _blocked) return;
    final ticker = _ticker ??= vsync.createTicker(_onTick);
    if (!ticker.isActive && !_atTarget) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  /// Whether the card already shows what the sensors ask for, and nothing
  /// else, such as a touch, has moved it since.
  bool get _atTarget =>
      _hasSmoothed &&
      !_handoffPending &&
      _handoffLeft <= 0 &&
      _smoothed == source.target &&
      _shown == _showing;

  double _sampleInterval(DateTime timestamp) {
    final last = _lastStepTimestamp;
    _lastStepTimestamp = timestamp;
    final period = config.samplingPeriod.inMicroseconds / 1e6;
    if (last == null) return period;
    final dt = timestamp.difference(last).inMicroseconds / 1e6;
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
    final target = source.target;
    if (target == null) return true;

    if (!_hasSmoothed) {
      // Start at the reading; the hand-off blends the card there.
      _smoothed = target;
      _hasSmoothed = true;
    } else {
      _smoothed = Offset.lerp(_smoothed, target, _blend(dt))!;
      if ((_smoothed - target).distance < 1e-4) _smoothed = target;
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
      _handoffLeft = config.handoffDuration.inMicroseconds / 1e6;
      if (_handoffLeft > 0) {
        controller.setTilt(
          _smoothed,
          duration: config.handoffDuration,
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
    _shown = _showing;
    return _smoothed == target;
  }

  bool get _blocked =>
      (config.pauseWhileInteracting && controller.presence > 0.01) ||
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
    if (ticker != null && !ticker.isActive && isRunning) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  /// The fraction of the way to the target to move in [dt] seconds, such
  /// that one [SensorTiltConfig.samplingPeriod] moves
  /// [SensorTiltConfig.smoothing] of the way.
  double _blend(double dt) {
    final k = config.smoothing;
    if (k >= 1) return 1;
    if (dt <= 0) return 0;
    final period = config.samplingPeriod.inMicroseconds / 1e6;
    if (period <= 0) return 1;
    // k = 1 - exp(-period / tau)  =>  blend = 1 - (1 - k)^(dt / period).
    return 1 - math.pow(1 - k, dt / period).toDouble();
  }
}
