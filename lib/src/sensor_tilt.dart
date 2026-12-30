import 'package:flutter/widgets.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';

import 'sensor_sample.dart';
import 'sensor_tilt_config.dart';
import 'sensor_tilt_driver.dart';
import 'sensor_tilt_scope.dart';
import 'visibility_monitor.dart';

/// Tilts a [TiltShineCard] when the phone moves.
///
/// Give the card and this widget the same controller:
///
/// ```dart
/// final controller = TiltShineController();
///
/// SensorTilt(
///   controller: controller,
///   child: TiltShineCard(controller: controller, child: MyCard()),
/// )
/// ```
///
/// For several cards, put a [SensorTiltScope] above them, so that they share
/// the sensors and move together.
///
/// Sensors pause while the app is in the background, while the widget is in
/// an inactive route or tab ([TickerMode] off) or cannot be seen (see
/// [SensorTiltConfig.pauseOffscreen]), and the card ignores them
/// while the user touches it if [SensorTiltConfig.pauseWhileInteracting] is
/// set. After an error, such as a platform without motion sensors, they
/// stay off until [enabled] is turned off and on again or
/// [SensorTiltDriver.start] is called.
class SensorTilt extends StatefulWidget {
  /// Creates a sensor-driven tilt.
  const SensorTilt({
    super.key,
    required this.controller,
    required this.child,
    this.config = const SensorTiltConfig(),
    this.enabled = true,
    this.onError,
    this.accelerometer,
    this.gyroscope,
  });

  /// The card's controller.
  final TiltShineController controller;

  /// Usually the [TiltShineCard].
  final Widget child;

  /// How readings are turned into tilt.
  ///
  /// Below a [SensorTiltScope], leave this out to use the scope's. With any
  /// other value than the default, this card reads the sensors on its own.
  final SensorTiltConfig config;

  /// Turns sensors on or off. When turned off the card returns to flat.
  /// Turning it on again also retries after an error.
  final bool enabled;

  /// Called if the sensor is unavailable, for example on desktop, or sends
  /// nothing within [SensorTiltConfig.noDataTimeout].
  final void Function(Object error)? onError;

  /// Replaces the device accelerometer. For tests.
  final Stream<SensorSample>? accelerometer;

  /// Replaces the device gyroscope. For tests.
  final Stream<SensorSample>? gyroscope;

  /// The driver of the nearest [SensorTilt], for example to call
  /// [SensorTiltDriver.calibrate] from a button inside it.
  static SensorTiltDriver? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<_SensorTiltState>()?._driver;

  @override
  State<SensorTilt> createState() => _SensorTiltState();
}

class _SensorTiltState extends State<SensorTilt>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  // Created with the first dependencies: a scope may have the source.
  SensorTiltDriver? _driver;
  bool _tickerModeOn = true;
  bool _appActive = true;
  // Until it has been laid out, a card counts as visible.
  bool _visible = true;
  // Set when [SensorTilt.enabled] is turned on, to retry after an error.
  bool _retry = false;

  bool get _shouldRun =>
      widget.enabled && _tickerModeOn && _appActive && _visible;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _appActive = state == null || _isActive(state);
  }

  /// The scope this card takes part in, if any.
  SharedSensors? get _shared =>
      widget.accelerometer == null &&
          widget.gyroscope == null &&
          widget.config == const SensorTiltConfig()
      ? context.dependOnInheritedWidgetOfExactType<SharedSensors>()
      : null;

  /// Makes [_driver] fit the widget and its place in the tree. With
  /// [replace], it cannot be kept.
  void _syncDriver({bool replace = false}) {
    final shared = _shared;
    final old = _driver;
    final fits =
        old != null &&
        !replace &&
        (shared == null ? !_isShared : old.source == shared.source);
    if (!fits) {
      old?.dispose();
      _isShared = shared != null;
      // Reads the current widget, so a new callback needs no new driver.
      void onError(Object error) => widget.onError?.call(error);
      _driver = shared != null
          ? SensorTiltDriver.shared(
              source: shared.source,
              controller: widget.controller,
              onError: onError,
              vsync: this,
            )
          : SensorTiltDriver(
              controller: widget.controller,
              config: widget.config,
              accelerometer: widget.accelerometer,
              gyroscope: widget.gyroscope,
              onError: onError,
              vsync: this,
            );
    }
    if (shared == null) {
      _driver!
        ..config = widget.config
        ..screenOrientation = screenOrientationOf(context, widget.config);
    }
    final watch = shared?.pauseOffscreen ?? widget.config.pauseOffscreen;
    if (watch && widget.enabled) {
      VisibilityMonitor.instance.add(_checkVisible);
    } else {
      VisibilityMonitor.instance.remove(_checkVisible);
      _visible = true;
    }
  }

  bool _isShared = false;

  void _checkVisible() {
    final object = context.findRenderObject();
    final visible = object == null || VisibilityMonitor.canBeSeen(object);
    if (visible == _visible) return;
    _visible = visible;
    _sync();
  }

  /// Starts or stops the driver to match the widget and app state. After an
  /// error it only starts again when [_retry] is set.
  void _sync({bool resetCard = false}) {
    final driver = _driver!;
    if (_shouldRun) {
      driver.join();
      if (_retry) driver.start();
      _retry = false;
    } else if (driver.isStarted) {
      driver.stop(resetCard: resetCard && driver.isRunning);
    }
  }

  @override
  void didUpdateWidget(SensorTilt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled && widget.enabled) _retry = true;
    _syncDriver(
      replace:
          oldWidget.controller != widget.controller ||
          oldWidget.accelerometer != widget.accelerometer ||
          oldWidget.gyroscope != widget.gyroscope,
    );
    // Turning sensors off sends the card back to flat.
    _sync(resetCard: oldWidget.enabled && !widget.enabled);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode.valuesOf replaces this after Flutter 3.35, but the oldest
    // supported Flutter (3.32) does not have it.
    // ignore: deprecated_member_use
    _tickerModeOn = TickerMode.of(context);
    _syncDriver();
    _sync();
  }

  static bool _isActive(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = _isActive(state);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VisibilityMonitor.instance.remove(_checkVisible);
    _driver?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
