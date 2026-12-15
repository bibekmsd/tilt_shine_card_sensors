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
/// Sensors pause while the app is in the background, and while the user is
/// touching the card if [SensorTiltConfig.pauseWhileInteracting] is set.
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
  final bool enabled;

  /// Called if the sensor is unavailable, for example on desktop.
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

class _SensorTiltState extends State<SensorTilt> with WidgetsBindingObserver {
  late SensorTiltDriver _driver;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _driver = _createDriver();
    if (widget.enabled) _driver.start();
  }

  SensorTiltDriver _createDriver() => SensorTiltDriver(
    controller: widget.controller,
    config: widget.config,
    accelerometer: widget.accelerometer,
    gyroscope: widget.gyroscope,
    onError: widget.onError,
  );

  @override
  void didUpdateWidget(SensorTilt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.accelerometer != widget.accelerometer ||
        oldWidget.gyroscope != widget.gyroscope) {
      _driver.dispose();
      _driver = _createDriver();
      _syncOrientation();
      if (widget.enabled) _driver.start();
      return;
    }
    _driver.config = widget.config;
    _syncOrientation();
    if (widget.enabled && !_driver.isRunning) _driver.start();
    if (!widget.enabled && _driver.isRunning) _driver.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncOrientation();
  }

  void _syncOrientation() {
    _driver.screenOrientation = widget.config.autoRotate
        ? (MediaQuery.maybeOrientationOf(context) ?? Orientation.portrait)
        : Orientation.portrait;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.enabled) return;
    if (state == AppLifecycleState.resumed) {
      _driver.start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _driver.stop(resetCard: false);
    }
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
