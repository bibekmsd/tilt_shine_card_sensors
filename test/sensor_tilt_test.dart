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

/// Gravity for a phone turned counter-clockwise onto its side: its right
/// edge (+x) points up. [screenRollDeg] lowers the screen's right side,
/// which is the device's bottom edge (-y).
SensorSample _landscape({double screenRollDeg = 0}) {
  final r = screenRollDeg * math.pi / 180;
  const lean = 40 * math.pi / 180;
  return SensorSample(
    _g * math.sin(lean) * math.cos(r),
    _g * math.sin(r),
    _g * math.cos(lean) * math.cos(r),
    _t0,
  );
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

/// Single-reading calibration and no smoothing, so the numbers are exact.
const _exact = SensorTiltConfig(range: 20, smoothing: 1, calibrationSamples: 1);

void main() {
  test('requestMotionPermission is granted outside the web', () async {
    expect(await requestMotionPermission(), isTrue);
  });

  group('orientation mode', () {
    test('first reading is neutral, rolling right tilts right', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: _exact,
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity(pitchDeg: 40));
      await _flush();
      expect(driver.tilt, Offset.zero);

      sensor.add(_gravity(pitchDeg: 40, rollDeg: 10));
      await _flush();
      expect(driver.tilt.dx, closeTo(0.5, 0.02));
      expect(driver.tilt.dy.abs(), lessThan(0.05));

      driver.dispose();
      await sensor.close();
    });

    test('tilting the top away lifts the top edge', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: _exact,
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity(pitchDeg: 40));
      sensor.add(_gravity(pitchDeg: 30));
      await _flush();
      expect(driver.tilt.dy, closeTo(-0.5, 0.02));

      driver.dispose();
      await sensor.close();
    });

    test('clamps, inverts, smooths and calibrates', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: const SensorTiltConfig(
          range: 20,
          smoothing: 0.5,
          invertX: true,
          calibrationSamples: 1,
        ),
        accelerometer: sensor.stream,
      )..start();

      sensor.add(_gravity());
      await _flush();
      // The first reading after starting is taken as is.
      expect(driver.tilt, Offset.zero);

      sensor.add(_gravity(rollDeg: 60));
      await _flush();
      // Clamped to -1 after inverting, then half-way by smoothing.
      expect(driver.tilt.dx, closeTo(-0.5, 1e-6));

      driver.calibrate();
      sensor.add(_gravity(rollDeg: 60));
      await _flush();
      // The new neutral target is 0; smoothing moves half-way there.
      expect(driver.tilt.dx, closeTo(-0.25, 1e-6));

      driver.dispose();
      await sensor.close();
    });

    test('averages several readings for the neutral position', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: const SensorTiltConfig(range: 20, smoothing: 1),
        accelerometer: sensor.stream,
      )..start();
      expect(driver.config.calibrationSamples, 5);

      // A shaky start: +4, -4, +4, -4, 0 degrees average to 0.
      for (final roll in [4.0, -4.0, 4.0, -4.0]) {
        sensor.add(_gravity(rollDeg: roll));
        await _flush();
        // Still calibrating: nothing is sent.
        expect(driver.tilt, Offset.zero);
      }
      sensor.add(_gravity());
      sensor.add(_gravity(rollDeg: 10));
      await _flush();
      // Trusting the first reading alone would give (10 - 4) / 20 = 0.3.
      expect(driver.tilt.dx, closeTo(0.5, 0.02));

      driver.dispose();
      await sensor.close();
    });

    test('smoothing depends on time, not on how often readings come', () {
      Future<double> after20ms(int samplesIn20ms) async {
        final sensor = StreamController<SensorSample>();
        final driver = SensorTiltDriver(
          controller: TiltShineController(),
          config: const SensorTiltConfig(
            range: 20,
            smoothing: 0.5,
            calibrationSamples: 1,
          ),
          accelerometer: sensor.stream,
        )..start();
        sensor.add(_gravity(ms: 0));
        final step = 20 ~/ samplesIn20ms;
        for (var i = 1; i <= samplesIn20ms; i++) {
          sensor.add(_gravity(rollDeg: 10, ms: i * step));
        }
        await _flush();
        final dx = driver.tilt.dx;
        driver.dispose();
        await sensor.close();
        return dx;
      }

      return expectLater(
        Future.wait([after20ms(1), after20ms(2), after20ms(4)]),
        completion(
          everyElement(closeTo(0.25, 1e-6)), // half of 0.5 in 20 ms
        ),
      );
    });
  });

  test('motion mode integrates rotation and decays back', () async {
    final sensor = StreamController<SensorSample>();
    final driver = SensorTiltDriver(
      controller: TiltShineController(),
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
    expect(driver.tilt.dx, closeTo(5.7296 / 20, 1e-3));

    driver.config = driver.config.copyWith(motionDecay: 50);
    sensor.add(
      SensorSample(0, 0, 0, _t0.add(const Duration(milliseconds: 200))),
    );
    await _flush();
    expect(driver.tilt.dx, lessThan(0.01));

    driver.dispose();
    await sensor.close();
  });

  group('landscape', () {
    test('orientation readings are remapped to screen axes', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: _exact,
        accelerometer: sensor.stream,
      )..screenOrientation = Orientation.landscape;
      driver.start();

      sensor.add(_landscape());
      await _flush();
      expect(driver.tilt, Offset.zero);
      sensor.add(_landscape(screenRollDeg: 10));
      await _flush();
      expect(driver.tilt.dx, closeTo(0.5, 0.03));
      expect(driver.tilt.dy.abs(), lessThan(0.05));

      driver.dispose();
      await sensor.close();
    });

    test('naturally landscape devices are not remapped', () async {
      final sensor = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: _exact,
        accelerometer: sensor.stream,
      )..screenOrientation = Orientation.landscape;
      driver.start();

      // A tablet held upright in its own frame: gravity mostly along +y.
      sensor.add(_gravity(pitchDeg: 50));
      sensor.add(_gravity(pitchDeg: 50, rollDeg: 10));
      await _flush();
      expect(driver.tilt.dx, closeTo(0.5, 0.03));

      driver.dispose();
      await sensor.close();
    });

    test('gyroscope rates are remapped in motion mode', () async {
      final gravity = StreamController<SensorSample>.broadcast();
      final gyro = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: const SensorTiltConfig(
          mode: SensorTiltMode.motion,
          range: 20,
          smoothing: 1,
          motionDecay: 0,
        ),
        accelerometer: gravity.stream,
        gyroscope: gyro.stream,
      )..screenOrientation = Orientation.landscape;
      driver.start();

      // Gravity is read only to learn which way the phone is turned.
      expect(gravity.hasListener, isTrue);
      gravity.add(_landscape());
      await _flush();
      expect(gravity.hasListener, isFalse);

      // Turning around the device's x axis, which is the screen's vertical
      // axis in landscape: the card swings left/right, not up/down.
      gyro.add(SensorSample(1, 0, 0, _t0));
      gyro.add(
        SensorSample(1, 0, 0, _t0.add(const Duration(milliseconds: 100))),
      );
      await _flush();
      expect(driver.tilt.dx, closeTo(5.7296 / 20, 1e-3));
      expect(driver.tilt.dy, 0);

      driver.dispose();
      await gravity.close();
      await gyro.close();
    });

    test('motion mode in portrait does not read gravity', () async {
      final gravity = StreamController<SensorSample>.broadcast();
      final gyro = StreamController<SensorSample>();
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: const SensorTiltConfig(mode: SensorTiltMode.motion),
        accelerometer: gravity.stream,
        gyroscope: gyro.stream,
      )..start();
      expect(gravity.hasListener, isFalse);
      driver.dispose();
      await gravity.close();
      await gyro.close();
    });
  });

  test('switching mode at runtime restarts with the other sensor', () async {
    final gravity = StreamController<SensorSample>.broadcast();
    final gyro = StreamController<SensorSample>.broadcast();
    final driver = SensorTiltDriver(
      controller: TiltShineController(),
      accelerometer: gravity.stream,
      gyroscope: gyro.stream,
    )..start();
    expect((gravity.hasListener, gyro.hasListener), (true, false));

    driver.config = driver.config.copyWith(mode: SensorTiltMode.motion);
    expect(driver.isRunning, isTrue);
    expect((gravity.hasListener, gyro.hasListener), (false, true));

    driver.config = driver.config.copyWith(mode: SensorTiltMode.orientation);
    expect((gravity.hasListener, gyro.hasListener), (true, false));

    driver.dispose();
    expect((gravity.hasListener, gyro.hasListener), (false, false));
    await gravity.close();
    await gyro.close();
  });

  group('errors', () {
    test('stop the driver, are reported and kept until start', () async {
      final sensor = StreamController<SensorSample>.broadcast();
      final reported = <Object>[];
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        accelerometer: sensor.stream,
        onError: reported.add,
      )..start();
      sensor.addError(UnsupportedError('no sensor'));
      await _flush();
      expect(reported.single, isUnsupportedError);
      expect(driver.isRunning, isFalse);
      expect(driver.error, isUnsupportedError);

      // The callback can be replaced.
      final later = <Object>[];
      driver
        ..onError = later.add
        ..start();
      expect(driver.error, isNull);
      sensor.addError(StateError('again'));
      await _flush();
      expect(reported, hasLength(1));
      expect(later.single, isStateError);
      await sensor.close();
    });

    test('no readings within noDataTimeout is an error', () async {
      final sensor = StreamController<SensorSample>.broadcast();
      Object? reported;
      final driver = SensorTiltDriver(
        controller: TiltShineController(),
        config: const SensorTiltConfig(
          noDataTimeout: Duration(milliseconds: 30),
        ),
        accelerometer: sensor.stream,
        onError: (e) => reported = e,
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reported, isA<TimeoutException>());
      expect(driver.isRunning, isFalse);
      expect(sensor.hasListener, isFalse);

      // A reading in time cancels the timeout.
      reported = null;
      driver.start();
      sensor.add(_gravity());
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reported, isNull);
      expect(driver.isRunning, isTrue);

      // So does turning it off.
      driver
        ..stop()
        ..config = const SensorTiltConfig(noDataTimeout: null)
        ..start();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reported, isNull);

      driver.dispose();
      await sensor.close();
    });
  });

  group('SensorTilt', () {
    const cardKey = Key('card');

    Widget app({
      required TiltShineController controller,
      required Stream<SensorSample> accelerometer,
      SensorTiltConfig config = _exact,
      TiltConfig tilt = const TiltConfig(),
      bool enabled = true,
      bool tickerMode = true,
      bool reduceMotion = false,
      void Function(Object)? onError,
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: MaterialApp(
        home: TickerMode(
          enabled: tickerMode,
          child: Center(
            child: SizedBox(
              width: 200,
              height: 300,
              child: SensorTilt(
                controller: controller,
                enabled: enabled,
                config: config,
                accelerometer: accelerometer,
                onError: onError,
                child: TiltShineCard(
                  key: cardKey,
                  controller: controller,
                  tilt: tilt,
                  child: const ColoredBox(color: Colors.teal),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('drives the card and stops when disabled', (tester) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);

      await tester.pumpWidget(
        app(controller: controller, accelerometer: sensor.stream),
      );
      sensor.add(_gravity());
      sensor.add(_gravity(rollDeg: 20));
      await tester.pumpAndSettle();
      expect(controller.tilt.dx, closeTo(1, 1e-6));

      await tester.pumpWidget(
        app(
          controller: controller,
          accelerometer: sensor.stream,
          enabled: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.tilt, Offset.zero);
      expect(sensor.hasListener, isFalse);
    });

    testWidgets('updates the card on frames, not on each reading', (
      tester,
    ) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      await tester.pumpWidget(
        app(
          controller: controller,
          accelerometer: sensor.stream,
          config: _exact.copyWith(handoffDuration: Duration.zero),
        ),
      );
      sensor.add(_gravity());
      await tester.pump();

      var updates = 0;
      controller.addListener(() => updates++);
      // Five readings arrive between two frames.
      for (var i = 1; i <= 5; i++) {
        sensor.add(_gravity(rollDeg: 2.0 * i));
      }
      await tester.pump(const Duration(milliseconds: 16));
      expect(updates, 1);
      expect(controller.tilt.dx, closeTo(0.5, 0.02));
    });

    group('card settings apply to sensor tilt', () {
      Future<TiltShineController> run(
        WidgetTester tester, {
        TiltConfig tilt = const TiltConfig(),
        bool reduceMotion = false,
      }) async {
        final controller = TiltShineController();
        final sensor = StreamController<SensorSample>.broadcast();
        addTearDown(sensor.close);
        await tester.pumpWidget(
          app(
            controller: controller,
            accelerometer: sensor.stream,
            tilt: tilt,
            reduceMotion: reduceMotion,
          ),
        );
        sensor.add(_gravity());
        sensor.add(_gravity(rollDeg: 10, pitchDeg: -10));
        await tester.pumpAndSettle();
        return controller;
      }

      testWidgets('axis lock', (tester) async {
        final controller = await run(
          tester,
          tilt: const TiltConfig(axis: TiltAxis.horizontal),
        );
        expect(controller.tilt.dx, closeTo(0.5, 0.03));
        expect(controller.tilt.dy, 0);
      });

      testWidgets('invert', (tester) async {
        final controller = await run(
          tester,
          tilt: const TiltConfig(invert: true),
        );
        // Pitching the top toward the viewer lowers dy; invert flips both.
        expect(controller.tilt.dx, closeTo(-0.5, 0.03));
        expect(controller.tilt.dy, closeTo(0.5, 0.03));
      });

      testWidgets('reduce motion', (tester) async {
        final controller = await run(tester, reduceMotion: true);
        expect(controller.tilt, Offset.zero);
      });

      testWidgets('without them', (tester) async {
        final controller = await run(tester);
        expect(controller.tilt.dx, closeTo(0.5, 0.03));
        expect(controller.tilt.dy, closeTo(-0.5, 0.03));
      });
    });

    testWidgets('a frozen card ignores sensors and blends back afterwards', (
      tester,
    ) async {
      final controller = TiltShineController()..freeze();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      await tester.pumpWidget(
        app(controller: controller, accelerometer: sensor.stream),
      );
      sensor.add(_gravity());
      sensor.add(_gravity(rollDeg: 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.tilt, Offset.zero);

      controller.unfreeze(reset: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      // Half-way through the 300 ms hand-off: moving, not there yet.
      expect(controller.tilt.dx, inExclusiveRange(0.05, 0.45));
      await tester.pumpAndSettle();
      expect(controller.tilt.dx, closeTo(0.5, 0.02));
    });

    testWidgets('touch wins, then the card blends back without a jump', (
      tester,
    ) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      await tester.pumpWidget(
        app(controller: controller, accelerometer: sensor.stream),
      );
      sensor.add(_gravity());
      sensor.add(_gravity(rollDeg: 10));
      await tester.pumpAndSettle();
      expect(controller.tilt.dx, closeTo(0.5, 0.02));

      // Touch the left edge: the card follows the finger, not the phone.
      final rect = tester.getRect(find.byKey(cardKey));
      final gesture = await tester.startGesture(
        rect.centerLeft + const Offset(2, 0),
      );
      await tester.pumpAndSettle();
      expect(controller.tilt.dx, lessThan(-0.9));
      sensor.add(_gravity(rollDeg: 10));
      await tester.pumpAndSettle();
      expect(controller.tilt.dx, lessThan(-0.9));

      // Release: the card returns to the sensor tilt in small steps.
      await gesture.up();
      var last = controller.tilt.dx;
      var biggestStep = 0.0;
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final dx = controller.tilt.dx;
        biggestStep = math.max(biggestStep, (dx - last).abs());
        last = dx;
      }
      expect(controller.tilt.dx, closeTo(0.5, 0.02));
      expect(biggestStep, lessThan(0.15));
    });

    testWidgets('pauses while TickerMode is off', (tester) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      Widget build(bool on) => app(
        controller: controller,
        accelerometer: sensor.stream,
        tickerMode: on,
      );

      await tester.pumpWidget(build(true));
      expect(sensor.hasListener, isTrue);
      await tester.pumpWidget(build(false));
      expect(sensor.hasListener, isFalse);
      await tester.pumpWidget(build(true));
      expect(sensor.hasListener, isTrue);
    });

    testWidgets('pauses in the background, not after an error', (tester) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      final errors = <Object>[];
      Widget build({bool enabled = true}) => app(
        controller: controller,
        accelerometer: sensor.stream,
        enabled: enabled,
        onError: errors.add,
      );
      void lifecycle(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);

      await tester.pumpWidget(build());
      expect(sensor.hasListener, isTrue);

      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        lifecycle(state);
        expect(sensor.hasListener, isFalse, reason: '$state');
        lifecycle(AppLifecycleState.resumed);
        expect(sensor.hasListener, isTrue, reason: 'resumed after $state');
      }
      lifecycle(AppLifecycleState.inactive);
      expect(sensor.hasListener, isTrue, reason: 'inactive keeps running');
      lifecycle(AppLifecycleState.resumed);

      // A permanent error: reported once, not retried on every resume.
      sensor.addError(UnsupportedError('no sensor'));
      await tester.pump();
      expect(errors, hasLength(1));
      expect(sensor.hasListener, isFalse);
      lifecycle(AppLifecycleState.paused);
      lifecycle(AppLifecycleState.resumed);
      await tester.pump();
      expect(sensor.hasListener, isFalse);
      expect(errors, hasLength(1));

      // Turning it off and on again retries.
      await tester.pumpWidget(build(enabled: false));
      await tester.pumpWidget(build());
      expect(sensor.hasListener, isTrue);

      // So does an explicit start.
      sensor.addError(UnsupportedError('no sensor'));
      await tester.pump();
      expect(sensor.hasListener, isFalse);
      final context = tester.element(find.byKey(cardKey));
      SensorTilt.maybeOf(context)!.start();
      expect(sensor.hasListener, isTrue);
      lifecycle(AppLifecycleState.paused);
      lifecycle(AppLifecycleState.resumed);
      expect(sensor.hasListener, isTrue);
    });

    testWidgets('a new onError is used without restarting', (tester) async {
      final controller = TiltShineController();
      final sensor = StreamController<SensorSample>.broadcast();
      addTearDown(sensor.close);
      final first = <Object>[];
      final second = <Object>[];
      await tester.pumpWidget(
        app(
          controller: controller,
          accelerometer: sensor.stream,
          onError: first.add,
        ),
      );
      final driver = SensorTilt.maybeOf(tester.element(find.byKey(cardKey)));
      await tester.pumpWidget(
        app(
          controller: controller,
          accelerometer: sensor.stream,
          onError: second.add,
        ),
      );
      expect(
        SensorTilt.maybeOf(tester.element(find.byKey(cardKey))),
        same(driver),
      );
      sensor.addError(StateError('boom'));
      await tester.pump();
      expect(first, isEmpty);
      expect(second.single, isStateError);
    });

    testWidgets('switches mode at runtime', (tester) async {
      final controller = TiltShineController();
      final gravity = StreamController<SensorSample>.broadcast();
      final gyro = StreamController<SensorSample>.broadcast();
      addTearDown(gravity.close);
      addTearDown(gyro.close);
      Widget build(SensorTiltMode mode) => MaterialApp(
        home: SensorTilt(
          controller: controller,
          // The test window is landscape, where motion mode also reads
          // gravity briefly; keep this about the mode switch.
          config: SensorTiltConfig(mode: mode, autoRotate: false),
          accelerometer: gravity.stream,
          gyroscope: gyro.stream,
          child: TiltShineCard(
            controller: controller,
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      );
      await tester.pumpWidget(build(SensorTiltMode.orientation));
      expect((gravity.hasListener, gyro.hasListener), (true, false));
      await tester.pumpWidget(build(SensorTiltMode.motion));
      expect((gravity.hasListener, gyro.hasListener), (false, true));
      await tester.pumpWidget(build(SensorTiltMode.orientation));
      expect((gravity.hasListener, gyro.hasListener), (true, false));
    });
  });
}
