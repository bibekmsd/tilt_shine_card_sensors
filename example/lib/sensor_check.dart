import 'dart:math' as math;

import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

/// Measures how good a phone's sensors are from readings taken at rest.
class SensorCheck {
  final List<SensorSample> accelerometer = [];
  final List<SensorSample> gyroscope = [];

  /// The results, ready to paste into a bug report.
  String report() => [
    'Accelerometer: ${_timing(accelerometer)}',
    if (accelerometer.length > 1)
      '  noise ${_noise().toStringAsFixed(2)}° (standard deviation)',
    'Gyroscope: ${_timing(gyroscope)}',
    if (gyroscope.length > 1)
      '  drift ${_drift().toStringAsFixed(2)}° per second',
  ].join('\n');

  static String _timing(List<SensorSample> samples) {
    if (samples.length < 2) return 'no readings';
    final gaps = [
      for (var i = 1; i < samples.length; i++)
        samples[i].timestamp
                .difference(samples[i - 1].timestamp)
                .inMicroseconds /
            1000,
    ];
    final mean = gaps.reduce((a, b) => a + b) / gaps.length;
    final rate = mean > 0 ? (1000 / mean).toStringAsFixed(0) : '?';
    return '$rate readings per second, '
        'longest gap ${gaps.reduce(math.max).toStringAsFixed(0)} ms';
  }

  /// How far single readings are from the average direction, in degrees.
  double _noise() {
    var x = 0.0, y = 0.0, z = 0.0;
    for (final s in accelerometer) {
      x += s.x;
      y += s.y;
      z += s.z;
    }
    var squares = 0.0;
    for (final s in accelerometer) {
      final cross = math.sqrt(
        math.pow(s.y * z - s.z * y, 2) +
            math.pow(s.z * x - s.x * z, 2) +
            math.pow(s.x * y - s.y * x, 2),
      );
      final angle = math.atan2(cross, s.x * x + s.y * y + s.z * z);
      squares += angle * angle;
    }
    return math.sqrt(squares / accelerometer.length) * 180 / math.pi;
  }

  /// The turning rate the gyroscope reports at rest, in degrees per second.
  double _drift() {
    var x = 0.0, y = 0.0, z = 0.0;
    for (final s in gyroscope) {
      x += s.x;
      y += s.y;
      z += s.z;
    }
    return math.sqrt(x * x + y * y + z * z) / gyroscope.length * 180 / math.pi;
  }
}
