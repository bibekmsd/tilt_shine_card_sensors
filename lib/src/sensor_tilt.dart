import 'package:flutter/widgets.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';

import 'sensor_tilt_config.dart';
import 'sensor_tilt_driver.dart';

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
/// Sensors pause while the app is in the background, while the widget is in
/// an inactive route or tab ([TickerMode] off), and the card ignores them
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
  late SensorTiltDriver _driver;
  bool _tickerModeOn = true;
  bool _appActive = true;
  // Set when [SensorTilt.enabled] is turned on, to retry after an error.
  bool _retry = false;

  bool get _shouldRun => widget.enabled && _tickerModeOn && _appActive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _appActive = state == null || _isActive(state);
    _driver = _createDriver();
  }

  SensorTiltDriver _createDriver() => SensorTiltDriver(
    controller: widget.controller,
    config: widget.config,
    accelerometer: widget.accelerometer,
    gyroscope: widget.gyroscope,
    // Reads the current widget, so a new callback needs no new driver.
    onError: (error) => widget.onError?.call(error),
    vsync: this,
  );

  /// Starts or stops the driver to match the widget and app state. Restarts
  /// automatically only if the driver has not failed, or [_retry] is set.
  void _sync({bool resetCard = false}) {
    if (_shouldRun) {
      if (!_driver.isRunning && (_driver.error == null || _retry)) {
        _retry = false;
        _driver.start();
      }
    } else if (_driver.isRunning) {
      _driver.stop(resetCard: resetCard);
    }
  }

  @override
  void didUpdateWidget(SensorTilt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled && widget.enabled) _retry = true;
    if (oldWidget.controller != widget.controller ||
        oldWidget.accelerometer != widget.accelerometer ||
        oldWidget.gyroscope != widget.gyroscope) {
      _driver.dispose();
      _driver = _createDriver();
      _syncOrientation();
      _sync();
      return;
    }
    _driver.config = widget.config;
    _syncOrientation();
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
    _syncOrientation();
    _sync();
  }

  void _syncOrientation() {
    _driver.screenOrientation = widget.config.autoRotate
        ? (MediaQuery.maybeOrientationOf(context) ?? Orientation.portrait)
        : Orientation.portrait;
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
    _driver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
