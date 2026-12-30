import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'support.dart';

void main() {
  late FakeSensors sensors;
  setUp(() => sensors = FakeSensors());
  tearDown(() => sensors.close());

  SensorTiltDriver start(SensorTiltConfig config) {
    final driver = SensorTiltDriver(
      controller: TiltShineController(),
      config: config,
      accelerometer: sensors.accelerometer.stream,
      gyroscope: sensors.gyroscope.stream,
    )..start();
    addTearDown(driver.dispose);
    return driver;
  }

  group('dead zone', () {
    test('holds flat, then grows evenly to the full tilt at range', () {
      final driver = start(exact.copyWith(deadZone: 4));
      double at(double roll) {
        sensors.accelerometer.add(gravity(roll: roll));
        return driver.tilt.dx;
      }

      expect(at(0), 0);
      expect(at(3.9), 0);
      expect(at(4.1), inExclusiveRange(0, 0.01), reason: 'no jump');
      expect(at(12), closeTo(0.5, 1e-6));
      expect(at(20), closeTo(1, 1e-6));
      expect(at(-12), closeTo(-0.5, 1e-6));
    });

    test('works in motion mode', () {
      final driver = start(
        exact.copyWith(
          mode: SensorTiltMode.motion,
          motionDecay: 0,
          deadZone: 4,
        ),
      );
      sensors.gyroscope
        ..add(turning(y: 30))
        ..add(turning(y: 30, ms: 100));
      expect(driver.tilt.dx, 0);
      sensors.gyroscope.add(turning(y: 30, ms: 400));
      expect(driver.tilt.dx, closeTo(0.5, 1e-6));
    });

    test('must be smaller than the range', () {
      expect(
        () => SensorTiltConfig(range: 5, deadZone: 5),
        throwsAssertionError,
      );
      expect(() => SensorTiltConfig(jitterZone: -1), throwsAssertionError);
    });
  });

  test('jitter zone ignores wobble at any angle, without jumps', () {
    final driver = start(exact.copyWith(jitterZone: 1));
    double at(double roll) {
      sensors.accelerometer.add(gravity(roll: roll));
      return driver.tilt.dx * 20;
    }

    at(0);
    expect(at(0.9), 0);
    expect(at(10), closeTo(9, 1e-6));
    for (final wobble in [9.5, 8.2, 9.9, 8.1]) {
      expect(at(wobble), closeTo(9, 1e-6));
    }
    expect(at(10.1), closeTo(9.1, 1e-6));
    expect(at(5), closeTo(6, 1e-6));
  });

  group('fusion', () {
    test('follows the gyroscope and uses gravity to correct it', () {
      final driver = start(exact.copyWith(fusion: true));
      sensors.accelerometer.add(gravity());
      sensors.gyroscope.add(turning());
      // 100 degrees per second for 0.1 seconds, about each axis.
      sensors.gyroscope.add(turning(y: 100, ms: 100));
      expect(driver.tilt.dx, closeTo(0.5, 1e-6));
      sensors.gyroscope.add(turning(y: -100, ms: 200));
      sensors.gyroscope.add(turning(x: 100, ms: 300));
      expect(driver.tilt.dx, closeTo(0, 1e-6));
      // The same signs as gravity alone.
      sensors.accelerometer.add(gravity(pitch: 10, ms: 300));
      expect(driver.tilt.dy.abs(), closeTo(0.5, 1e-3));
      final fused = driver.tilt.dy;
      final plain = start(exact);
      sensors.accelerometer
        ..add(gravity())
        ..add(gravity(pitch: 10));
      expect(plain.tilt.dy.sign, fused.sign);
    });

    test('works without a gyroscope, and asks for it once', () {
      final driver = start(exact.copyWith(fusion: true));
      expect(sensors.listening, (true, true));
      sensors.gyroscope.addError(StateError('no gyroscope'));
      expect(driver.isRunning, isTrue);
      expect(driver.error, isNull);
      sensors.accelerometer
        ..add(gravity())
        ..add(gravity(roll: 10));
      expect(driver.tilt.dx, closeTo(0.5, 1e-6));
      driver.calibrate();
      expect(sensors.listening, (true, false));
    });

    test('gravity takes over when the gyroscope goes silent', () {
      final driver = start(exact.copyWith(fusion: true));
      sensors.accelerometer.add(gravity());
      sensors.gyroscope.add(turning());
      sensors.accelerometer.add(gravity(roll: 10, ms: 300));
      expect(driver.tilt.dx, closeTo(0.5, 1e-6));
    });

    // A phone turned to and fro by 12 degrees, while walking shakes it at
    // 0.3 g, with sensor noise and a gyroscope that drifts by 1 degree per
    // second.
    ({double all, double drift}) errors(SensorTiltConfig config) {
      final driver = start(config);
      final random = math.Random(1);
      double noise(double size) => (random.nextDouble() * 2 - 1) * size;
      sensors.accelerometer.add(gravity());
      var squares = 0.0, sum = 0.0;
      var count = 0;
      for (var ms = 20; ms <= 30000; ms += 20) {
        final t = ms / 1000;
        const w = 2 * math.pi * 0.4;
        final roll = 12 * math.sin(w * t);
        final up = gravity(roll: roll, ms: ms);
        final shake = 0.3 * g * math.sin(2 * math.pi * 4.3 * t);
        sensors.gyroscope.add(
          turning(y: 12 * w * math.cos(w * t) + 1 + noise(0.5), ms: ms),
        );
        sensors.accelerometer.add(
          SensorSample(
            up.x + shake + noise(0.05),
            up.y + noise(0.05),
            up.z + 0.5 * shake + noise(0.05),
            up.timestamp,
          ),
        );
        if (t < 2) continue;
        final error = driver.tilt.dx * config.range - roll;
        squares += error * error;
        sum += error;
        count++;
      }
      driver.dispose();
      return (all: math.sqrt(squares / count), drift: sum / count);
    }

    test('is much closer to the truth on a shaken phone', () {
      const config = SensorTiltConfig(range: 40, calibrationSamples: 1);
      final raw = errors(config.copyWith(smoothing: 1));
      final smoothed = errors(config);
      final fused = errors(config.copyWith(smoothing: 1, fusion: true));

      printOnFailure('raw $raw, smoothed $smoothed, fused $fused');
      expect(fused.all, lessThan(raw.all / 5));
      expect(fused.all, lessThan(smoothed.all / 2));
      expect(fused.drift.abs(), lessThan(1), reason: 'no build-up of drift');
    });
  });

  group('sampling', () {
    const fast = Duration(milliseconds: 20);
    const slow = Duration(milliseconds: 200);

    test('slows down while the phone is still', () {
      final driver = start(
        exact.copyWith(fusion: true, sampling: SensorSampling.adaptive),
      );
      final source = driver.source;
      expect(source.samplingPeriod, fast);
      var ms = 0;
      void rest(int duration, {double roll = 0}) {
        for (final end = ms + duration; ms < end; ms += 20) {
          sensors.accelerometer.add(gravity(roll: roll, ms: ms));
          sensors.gyroscope.add(turning(ms: ms));
        }
      }

      rest(1900);
      expect((source.samplingPeriod, sensors.listening), (fast, (true, true)));
      rest(300);
      expect((source.samplingPeriod, sensors.listening), (slow, (true, false)));
      rest(1000, roll: 0.5);
      expect(source.samplingPeriod, slow, reason: 'within the noise');

      sensors.accelerometer.add(gravity(roll: 5, ms: ms += 200));
      expect((source.samplingPeriod, sensors.listening), (fast, (true, true)));
      expect(driver.tilt.dx, closeTo(0.25, 1e-6));

      rest(2500, roll: 5);
      expect(source.samplingPeriod, slow);
      driver.calibrate();
      expect(source.samplingPeriod, fast);
    });

    test('slows down in motion mode once the card is flat', () {
      final driver = start(
        exact.copyWith(
          mode: SensorTiltMode.motion,
          sampling: SensorSampling.adaptive,
        ),
      );
      final source = driver.source;
      for (var ms = 0; ms <= 8000; ms += 20) {
        sensors.gyroscope.add(turning(y: ms < 200 ? 50 : 0, ms: ms));
        if (ms == 2300) expect(source.samplingPeriod, fast);
      }
      expect(source.samplingPeriod, slow);
      sensors.gyroscope.add(turning(y: 20, ms: 8200));
      expect(source.samplingPeriod, fast);
    });

    test('low power reads a third as often; standard never changes', () {
      final low = start(exact.copyWith(sampling: SensorSampling.lowPower));
      expect(low.source.samplingPeriod, fast * 3);
      final standard = start(exact);
      for (var ms = 0; ms <= 5000; ms += 20) {
        sensors.accelerometer.add(gravity(ms: ms));
      }
      expect(low.source.samplingPeriod, slow);
      expect(standard.source.samplingPeriod, fast);
      low.config = exact;
      expect(low.source.samplingPeriod, fast);
    });
  });

  group('shared source', () {
    late SensorTiltSource source;
    late List<SensorTiltDriver> drivers;
    late List<Object> errors;
    setUp(() {
      errors = [];
      source = SensorTiltSource(
        config: exact,
        accelerometer: sensors.accelerometer.stream,
        gyroscope: sensors.gyroscope.stream,
        onError: errors.add,
      );
      drivers = [
        for (var i = 0; i < 2; i++)
          SensorTiltDriver.shared(
            source: source,
            controller: TiltShineController(),
            onError: errors.add,
          ),
      ];
    });
    tearDown(() {
      for (final driver in drivers) {
        driver.dispose();
      }
      source.dispose();
    });

    test('runs while any driver does, with one neutral position', () {
      final [a, b] = drivers;
      expect(sensors.listening, (false, false));
      a.start();
      sensors.accelerometer.add(gravity(roll: 5));
      b.start();
      sensors.accelerometer.add(gravity(roll: 15));
      expect(b.tilt, a.tilt);
      expect(b.tilt.dx, closeTo(0.5, 1e-6));

      a.stop();
      expect((a.isRunning, b.isRunning), (false, true));
      expect(sensors.listening, (true, false));
      sensors.accelerometer.add(gravity(roll: 5));
      expect(a.tilt, Offset.zero);
      expect(b.tilt.dx, closeTo(0, 1e-6));
      b.stop();
      expect(sensors.listening, (false, false));

      a.start();
      sensors.accelerometer.add(gravity(roll: 15));
      expect(a.tilt.dx, closeTo(0.5, 1e-6), reason: 'neutral is kept');
      source.calibrate();
      sensors.accelerometer.add(gravity(roll: 15));
      expect(a.tilt, Offset.zero);
    });

    test('an error stops all; retry starts all', () {
      final [a, b] = drivers;
      a.start();
      b.start();
      sensors.accelerometer.addError(StateError('gone'));
      expect(errors, hasLength(3));
      expect((a.isRunning, b.isRunning), (false, false));
      expect(b.error, isStateError);
      source.retry();
      expect((a.isRunning, b.isRunning), (true, true));
      expect(b.error, isNull);

      sensors.accelerometer.addError(StateError('gone'));
      a.start();
      expect((a.isRunning, b.isRunning), (true, true));
    });
  });

  test('config: copyWith and equality cover the new fields', () {
    const base = SensorTiltConfig();
    final changed = [
      base.copyWith(fusion: true),
      base.copyWith(deadZone: 1),
      base.copyWith(jitterZone: 1),
      base.copyWith(sampling: SensorSampling.lowPower),
      base.copyWith(pauseOffscreen: false),
    ];
    expect({base, ...changed}, hasLength(6));
    for (final config in changed) {
      expect(config.copyWith(), config);
      expect(config.copyWith().hashCode, config.hashCode);
    }
  });
}
