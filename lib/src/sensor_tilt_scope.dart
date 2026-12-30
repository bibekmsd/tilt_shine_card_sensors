import 'package:flutter/widgets.dart';

import 'sensor_sample.dart';
import 'sensor_tilt_config.dart';
import 'sensor_tilt_source.dart';

/// Lets all [SensorTilt] widgets below it share the sensors.
///
/// ```dart
/// SensorTiltScope(
///   config: const SensorTiltConfig(range: 20),
///   child: GridView(
///     children: [
///       for (final card in cards)
///         SensorTilt(controller: card.controller, child: card),
///     ],
///   ),
/// )
/// ```
///
/// The cards have one [config] and one neutral position, so they move
/// together, also a card that is scrolled into view later, and readings are
/// worked out once. Each card can still be touched, and blends back, on its
/// own. The sensors are off while none of the cards needs them.
///
/// A [SensorTilt] with its own [SensorTilt.config] or streams does not take
/// part.
class SensorTiltScope extends StatefulWidget {
  /// Creates a scope.
  const SensorTiltScope({
    super.key,
    required this.child,
    this.config = const SensorTiltConfig(),
    this.onError,
    this.accelerometer,
    this.gyroscope,
  });

  /// Contains the cards.
  final Widget child;

  /// How readings are turned into tilt, for all cards.
  final SensorTiltConfig config;

  /// Called once if the sensors are unavailable or fail; see
  /// [SensorTilt.onError].
  final void Function(Object error)? onError;

  /// Replaces the device accelerometer. For tests.
  final Stream<SensorSample>? accelerometer;

  /// Replaces the device gyroscope. For tests.
  final Stream<SensorSample>? gyroscope;

  /// The sensors of the nearest scope, for example to call
  /// [SensorTiltSource.calibrate] or [SensorTiltSource.retry] for all cards.
  /// Does not rebuild [context]
  /// when they change.
  static SensorTiltSource? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SharedSensors>()?.source;

  @override
  State<SensorTiltScope> createState() => _SensorTiltScopeState();
}

class _SensorTiltScopeState extends State<SensorTiltScope> {
  late SensorTiltSource _source = _createSource();

  SensorTiltSource _createSource() => SensorTiltSource(
    config: widget.config,
    accelerometer: widget.accelerometer,
    gyroscope: widget.gyroscope,
    onError: (error) => widget.onError?.call(error),
  );

  // The cards below move to a new source when they are rebuilt; this one is
  // disposed after that.
  void _replaceSource() {
    final old = _source;
    _source = _createSource();
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void didUpdateWidget(SensorTiltScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accelerometer != widget.accelerometer ||
        oldWidget.gyroscope != widget.gyroscope) {
      _replaceSource();
    }
    _source.config = widget.config;
    _syncOrientation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncOrientation();
  }

  void _syncOrientation() =>
      _source.screenOrientation = screenOrientationOf(context, widget.config);

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SharedSensors(
    source: _source,
    pauseOffscreen: widget.config.pauseOffscreen,
    child: widget.child,
  );
}

/// The orientation to read sensors for. Not exported.
Orientation screenOrientationOf(
  BuildContext context,
  SensorTiltConfig config,
) => config.autoRotate
    ? (MediaQuery.maybeOrientationOf(context) ?? Orientation.portrait)
    : Orientation.portrait;

/// Hands the source of a [SensorTiltScope] to the cards. Not exported.
class SharedSensors extends InheritedWidget {
  /// Creates the widget.
  const SharedSensors({
    super.key,
    required this.source,
    required this.pauseOffscreen,
    required super.child,
  });

  /// What the cards follow.
  final SensorTiltSource source;

  /// See [SensorTiltConfig.pauseOffscreen].
  final bool pauseOffscreen;

  @override
  bool updateShouldNotify(SharedSensors oldWidget) =>
      oldWidget.source != source || oldWidget.pauseOffscreen != pauseOffscreen;
}
