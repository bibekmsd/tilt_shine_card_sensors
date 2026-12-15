import 'package:flutter/foundation.dart';

/// How device movement is turned into card tilt.
enum SensorTiltMode {
  /// Uses the accelerometer (gravity) to read how the phone is held. The card
  /// stays tilted for as long as the phone is, like looking at a real card
  /// through a window. Stable and drift-free.
  orientation,

  /// Uses the gyroscope to react to movement. The card swings when the phone
  /// rotates and springs back to flat when it stops.
  motion,
}

/// Configuration for [SensorTilt] and [SensorTiltDriver].
@immutable
class SensorTiltConfig {
  /// Creates a sensor configuration.
  const SensorTiltConfig({
    this.mode = SensorTiltMode.orientation,
    this.range = 25,
    this.smoothing = 0.2,
    this.motionDecay = 3,
    this.invertX = false,
    this.invertY = false,
    this.pauseWhileInteracting = true,
    this.samplingPeriod = const Duration(milliseconds: 20),
    this.autoRotate = true,
  }) : assert(range > 0),
       assert(smoothing > 0 && smoothing <= 1),
       assert(motionDecay >= 0);

  /// Which sensor to use and how.
  final SensorTiltMode mode;

  /// Degrees the phone has to rotate (from its neutral position) to reach
  /// full card tilt.
  final double range;

  /// Low-pass filter strength per reading, from 0 (frozen) to 1 (raw).
  /// Smaller values remove jitter but add lag.
  final double smoothing;

  /// In [SensorTiltMode.motion], how quickly the card returns to flat after
  /// the phone stops moving, per second. `0` never returns.
  final double motionDecay;

  /// Reverses left/right.
  final bool invertX;

  /// Reverses up/down.
  final bool invertY;

  /// Ignore sensors while the user touches or hovers the card, so touch wins.
  final bool pauseWhileInteracting;

  /// How often the platform should deliver readings.
  final Duration samplingPeriod;

  /// Whether [SensorTilt] follows the screen orientation. Sensor axes are
  /// fixed to the device, so in landscape they are remapped to the screen
  /// and the neutral position is re-calibrated. Turn off if your app is
  /// locked to portrait or you remap axes yourself.
  final bool autoRotate;

  /// Returns a copy with the given fields replaced.
  SensorTiltConfig copyWith({
    SensorTiltMode? mode,
    double? range,
    double? smoothing,
    double? motionDecay,
    bool? invertX,
    bool? invertY,
    bool? pauseWhileInteracting,
    Duration? samplingPeriod,
    bool? autoRotate,
  }) {
    return SensorTiltConfig(
      mode: mode ?? this.mode,
      range: range ?? this.range,
      smoothing: smoothing ?? this.smoothing,
      motionDecay: motionDecay ?? this.motionDecay,
      invertX: invertX ?? this.invertX,
      invertY: invertY ?? this.invertY,
      pauseWhileInteracting:
          pauseWhileInteracting ?? this.pauseWhileInteracting,
      samplingPeriod: samplingPeriod ?? this.samplingPeriod,
      autoRotate: autoRotate ?? this.autoRotate,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SensorTiltConfig &&
      other.mode == mode &&
      other.range == range &&
      other.smoothing == smoothing &&
      other.motionDecay == motionDecay &&
      other.invertX == invertX &&
      other.invertY == invertY &&
      other.pauseWhileInteracting == pauseWhileInteracting &&
      other.samplingPeriod == samplingPeriod &&
      other.autoRotate == autoRotate;

  @override
  int get hashCode => Object.hash(
    mode,
    range,
    smoothing,
    motionDecay,
    invertX,
    invertY,
    pauseWhileInteracting,
    samplingPeriod,
    autoRotate,
  );
}
