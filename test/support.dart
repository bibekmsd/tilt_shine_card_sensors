import 'dart:async';
import 'dart:math' as math;

import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

const g = 9.81;
final t0 = DateTime(2026);

/// Gravity for a phone rolled by [roll] (right edge down is positive) and
/// pitched by [pitch], in degrees, from lying flat face up.
SensorSample gravity({double roll = 0, double pitch = 0, int ms = 0}) {
  final r = roll * math.pi / 180;
  final p = pitch * math.pi / 180;
  return SensorSample(
    -g * math.sin(r),
    g * math.cos(r) * math.sin(p),
    g * math.cos(r) * math.cos(p),
    t0.add(Duration(milliseconds: ms)),
  );
}

/// Turning rates, in degrees per second.
SensorSample turning({double x = 0, double y = 0, double z = 0, int ms = 0}) =>
    SensorSample(
      x * math.pi / 180,
      y * math.pi / 180,
      z * math.pi / 180,
      t0.add(Duration(milliseconds: ms)),
    );

/// A pair of sensors that deliver at once.
class FakeSensors {
  final accelerometer = StreamController<SensorSample>.broadcast(sync: true);
  final gyroscope = StreamController<SensorSample>.broadcast(sync: true);

  (bool, bool) get listening =>
      (accelerometer.hasListener, gyroscope.hasListener);

  void close() {
    accelerometer.close();
    gyroscope.close();
  }
}

/// Single-reading calibration and no smoothing, so the numbers are exact.
const exact = SensorTiltConfig(range: 20, smoothing: 1, calibrationSamples: 1);
