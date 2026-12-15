import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

const _g = 9.81;
final _t0 = DateTime(2026);

/// Gravity reading for a phone rolled by [rollDeg] (right edge down is
/// positive) and pitched by [pitchDeg] from lying flat face up.
SensorSample _gravity({double rollDeg = 0, double pitchDeg = 0, int ms = 0}) {
  final r = rollDeg * math.pi / 180;
  final p = pitchDeg * math.pi / 180;
  return SensorSample(
    -_g * math.sin(r),
    _g * math.cos(r) * math.sin(p),
    _g * math.cos(r) * math.cos(p),
    _t0.add(Duration(milliseconds: ms)),
  );
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('orientation mode', () {
    test('first reading is neutral, rolling right tilts right', () async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: controller,
        config: const SensorTiltConfig(range: 20, smoothing: 1),
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity(pitchDeg: 40));
      await _flush();
      expect(controller.tilt, Offset.zero);

      sensor.add(_gravity(pitchDeg: 40, rollDeg: 10));
      await _flush();
      expect(controller.tilt.dx, closeTo(0.5, 0.02));
      expect(controller.tilt.dy.abs(), lessThan(0.05));

      driver.dispose();
      await sensor.close();
    });

    test('tilting the top away lifts the top edge', () async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: controller,
        config: const SensorTiltConfig(range: 20, smoothing: 1),
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity(pitchDeg: 40));
      sensor.add(_gravity(pitchDeg: 30));
      await _flush();
      expect(controller.tilt.dy, closeTo(-0.5, 0.02));

      driver.dispose();
      await sensor.close();
    });

    test('clamps, inverts, smooths and calibrates', () async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: controller,
        config: const SensorTiltConfig(
          range: 20,
          smoothing: 0.5,
          invertX: true,
        ),
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity());
      sensor.add(_gravity(rollDeg: 60));
      await _flush();
      // Clamped to -1 after inverting, then half-way by smoothing.
      expect(controller.tilt.dx, closeTo(-0.5, 1e-6));

      driver.calibrate();
      sensor.add(_gravity(rollDeg: 60));
      await _flush();
      // The new neutral target is 0; smoothing moves half-way there.
      expect(controller.tilt.dx, closeTo(-0.25, 1e-6));

      driver.dispose();
      await sensor.close();
    });
  });

  test('motion mode integrates rotation and decays back', () async {
    final controller = TiltShineController();
    final sensor = StreamController<SensorSample>();
    final driver = SensorTiltDriver(
      controller: controller,
      config: const SensorTiltConfig(
        mode: SensorTiltMode.motion,
        range: 20,
        smoothing: 1,
        motionDecay: 0,
      ),
      gyroscope: sensor.stream,
    )..start();

    // 1 rad/s around Y for 0.1 s = 5.7 degrees.
    sensor.add(SensorSample(0, 1, 0, _t0));
    sensor.add(
      SensorSample(0, 1, 0, _t0.add(const Duration(milliseconds: 100))),
    );
    await _flush();
    expect(controller.tilt.dx, closeTo(5.7296 / 20, 1e-3));

    driver.config = driver.config.copyWith(motionDecay: 50);
    sensor.add(
      SensorSample(0, 0, 0, _t0.add(const Duration(milliseconds: 200))),
    );
    await _flush();
    expect(controller.tilt.dx, lessThan(0.01));

    driver.dispose();
    await sensor.close();
  });

  test('landscape readings are remapped to screen axes', () async {
    final controller = TiltShineController();
    final sensor = StreamController<SensorSample>();
    final driver = SensorTiltDriver(
      controller: controller,
      config: const SensorTiltConfig(range: 20, smoothing: 1),
      accelerometer: sensor.stream,
    )..screenOrientation = Orientation.landscape;
    driver.start();

    // Phone turned counter-clockwise: its right edge (+x) points up, so
    // gravity reads mostly +x. Neutral first, then lower the screen's right
    // side, which is the device's bottom edge (-y).
    SensorSample landscape({double screenRollDeg = 0}) {
      final r = screenRollDeg * math.pi / 180;
      const lean = 40 * math.pi / 180;
      return SensorSample(
        _g * math.sin(lean) * math.cos(r),
        _g * math.sin(r),
        _g * math.cos(lean) * math.cos(r),
        _t0,
      );
    }

    sensor.add(landscape());
    await _flush();
    expect(controller.tilt, Offset.zero);
    sensor.add(landscape(screenRollDeg: 10));
    await _flush();
    expect(controller.tilt.dx, closeTo(0.5, 0.03));
    expect(controller.tilt.dy.abs(), lessThan(0.05));

    driver.dispose();
    await sensor.close();
  });

  test('naturally landscape devices are not remapped', () async {
    final controller = TiltShineController();
    final sensor = StreamController<SensorSample>();
    final driver = SensorTiltDriver(
      controller: controller,
      config: const SensorTiltConfig(range: 20, smoothing: 1),
      accelerometer: sensor.stream,
    )..screenOrientation = Orientation.landscape;
    driver.start();

    // A tablet held upright in its own frame: gravity mostly along +y.
    sensor.add(_gravity(pitchDeg: 50));
    sensor.add(_gravity(pitchDeg: 50, rollDeg: 10));
    await _flush();
    expect(controller.tilt.dx, closeTo(0.5, 0.03));

    driver.dispose();
    await sensor.close();
  });

  test('frozen controllers are left alone', () async {
    final controller = TiltShineController()..freeze();
    final sensor = StreamController<SensorSample>();
    final driver = SensorTiltDriver(
      controller: controller,
      config: const SensorTiltConfig(smoothing: 1),
      accelerometer: sensor.stream,
    )..start();
    sensor.add(_gravity());
    sensor.add(_gravity(rollDeg: 20));
    await _flush();
    expect(controller.tilt, Offset.zero);
    driver.dispose();
    await sensor.close();
  });

  test('errors stop the driver and are reported', () async {
    final sensor = StreamController<SensorSample>();
    Object? reported;
    final driver = SensorTiltDriver(
      controller: TiltShineController(),
      accelerometer: sensor.stream,
      onError: (e) => reported = e,
    )..start();
    sensor.addError(UnsupportedError('no sensor'));
    await _flush();
    expect(reported, isUnsupportedError);
    expect(driver.isRunning, isFalse);
    await sensor.close();
  });

  testWidgets('SensorTilt drives the card and stops when disabled', (
    tester,
  ) async {
    final controller = TiltShineController();
    final sensor = StreamController<SensorSample>.broadcast();
    addTearDown(sensor.close);

    Widget build({required bool enabled}) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 200,
          height: 300,
          child: SensorTilt(
            controller: controller,
            enabled: enabled,
            config: const SensorTiltConfig(range: 20, smoothing: 1),
            accelerometer: sensor.stream,
            child: TiltShineCard(
              controller: controller,
              child: const ColoredBox(color: Colors.teal),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(enabled: true));
    sensor.add(_gravity());
    sensor.add(_gravity(rollDeg: 20));
    await tester.pump();
    expect(controller.tilt.dx, closeTo(1, 1e-6));

    await tester.pumpWidget(build(enabled: false));
    await tester.pumpAndSettle();
    expect(controller.tilt, Offset.zero);
  });
}
