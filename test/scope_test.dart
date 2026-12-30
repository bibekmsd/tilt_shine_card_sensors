import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'support.dart';

void main() {
  late FakeSensors sensors;
  late List<TiltShineController> controllers;
  setUp(() {
    sensors = FakeSensors();
    controllers = [for (var i = 0; i < 20; i++) TiltShineController()];
  });
  tearDown(() => sensors.close());

  Widget card(int i, {SensorTiltConfig config = const SensorTiltConfig()}) =>
      SensorTilt(
        key: ValueKey(i),
        controller: controllers[i],
        config: config,
        child: TiltShineCard(
          controller: controllers[i],
          child: const SizedBox(width: 200, height: 300),
        ),
      );

  Widget scope(
    Widget child, {
    SensorTiltConfig config = exact,
    void Function(Object)? onError,
  }) => MaterialApp(
    home: SensorTiltScope(
      config: config,
      accelerometer: sensors.accelerometer.stream,
      gyroscope: sensors.gyroscope.stream,
      onError: onError,
      child: child,
    ),
  );

  bool running(WidgetTester tester, int i) => SensorTilt.maybeOf(
    tester.element(
      find.byWidget(
        tester
            .widget<SensorTilt>(find.byKey(ValueKey(i), skipOffstage: false))
            .child,
        skipOffstage: false,
      ),
    ),
  )!.isRunning;

  Future<void> tiltBy(WidgetTester tester, double roll) async {
    sensors.accelerometer.add(gravity(roll: roll));
    await tester.pumpAndSettle();
  }

  // The test window is landscape: keep the axes as they are.
  final portrait = exact.copyWith(autoRotate: false);

  testWidgets('cards move together, and can be touched alone', (tester) async {
    await tester.pumpWidget(
      scope(Row(children: [card(0), card(1)]), config: portrait),
    );
    await tiltBy(tester, 0);
    await tiltBy(tester, 10);
    expect(controllers[0].tilt.dx, closeTo(0.5, 0.01));
    expect(controllers[1].tilt, controllers[0].tilt);

    final gesture = await tester.startGesture(
      tester.getRect(find.byType(TiltShineCard).first).centerLeft +
          const Offset(2, 0),
    );
    await tester.pumpAndSettle();
    expect(controllers[0].tilt.dx, lessThan(-0.9));
    expect(controllers[1].tilt.dx, closeTo(0.5, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    await tiltBy(tester, 10);
    expect(controllers[0].tilt.dx, closeTo(0.5, 0.01));
  });

  testWidgets('only cards in view follow the sensors', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      scope(
        SingleChildScrollView(
          controller: scroll,
          child: Column(children: [for (var i = 0; i < 10; i++) card(i)]),
        ),
        config: portrait,
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // The window is 600 high: two cards.
    expect(
      [for (var i = 0; i < 10; i++) running(tester, i)],
      [true, true, ...List.filled(8, false)],
    );
    await tiltBy(tester, 0);
    await tiltBy(tester, 10);
    expect(controllers[5].tilt, Offset.zero);

    scroll.jumpTo(1500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect((running(tester, 0), running(tester, 5)), (false, true));
    await tiltBy(tester, 10);
    expect(
      controllers[5].tilt.dx,
      closeTo(0.5, 0.01),
      reason: 'same neutral position',
    );
  });

  testWidgets('sensors stop when no card can be seen', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget build(SensorTiltConfig config) => scope(
      ListView(
        controller: scroll,
        children: [card(0), const SizedBox(height: 5000)],
      ),
      config: config,
    );
    await tester.pumpWidget(build(portrait));
    expect(sensors.listening, (true, false));
    scroll.jumpTo(400); // Outside, but kept in the list's cache.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey(0), skipOffstage: false), findsOneWidget);
    expect(sensors.listening, (false, false));

    await tester.pumpWidget(build(portrait.copyWith(pauseOffscreen: false)));
    expect(sensors.listening, (true, false));
    await tester.pumpWidget(build(portrait));
    await tester.pump(const Duration(milliseconds: 200));
    expect(sensors.listening, (false, false));
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(sensors.listening, (true, false));
  });

  testWidgets('hidden with Offstage or Opacity 0', (tester) async {
    Widget build({bool offstage = false, double opacity = 1}) => scope(
      Opacity(
        opacity: opacity,
        child: Offstage(offstage: offstage, child: card(0)),
      ),
    );
    Future<bool> listening(Widget widget) async {
      await tester.pumpWidget(widget);
      await tester.pump(const Duration(milliseconds: 200));
      return sensors.listening.$1;
    }

    expect(await listening(build()), isTrue);
    expect(await listening(build(offstage: true)), isFalse);
    expect(await listening(build()), isTrue);
    expect(await listening(build(opacity: 0)), isFalse);
    expect(await listening(build(opacity: 0.5)), isTrue);
  });

  testWidgets('a card with its own config stays out', (tester) async {
    await tester.pumpWidget(
      scope(
        Row(
          children: [
            card(0),
            SensorTilt(
              controller: controllers[1],
              accelerometer: sensors.accelerometer.stream,
              config: portrait.copyWith(range: 40),
              child: TiltShineCard(
                controller: controllers[1],
                child: const SizedBox(width: 200, height: 300),
              ),
            ),
          ],
        ),
        config: portrait,
      ),
    );
    await tiltBy(tester, 0);
    await tiltBy(tester, 10);
    expect(controllers[0].tilt.dx, closeTo(0.5, 0.01));
    expect(controllers[1].tilt.dx, closeTo(0.25, 0.01));
  });

  testWidgets('retry after an error, with a card added since', (tester) async {
    final errors = <Object>[];
    Widget build(int cards) => scope(
      Row(children: [for (var i = 0; i < cards; i++) card(i)]),
      onError: errors.add,
    );
    await tester.pumpWidget(build(1));
    sensors.accelerometer.addError(StateError('no permission'));
    await tester.pumpWidget(build(2));
    expect(errors, hasLength(1));
    expect(sensors.listening, (false, false));

    SensorTiltScope.maybeOf(
      tester.element(find.byKey(const ValueKey(0))),
    )!.retry();
    expect((running(tester, 0), running(tester, 1)), (true, true));
  });

  testWidgets('nothing is drawn while the phone wobbles', (tester) async {
    await tester.pumpWidget(
      scope(card(0), config: portrait.copyWith(jitterZone: 1, smoothing: 0.2)),
    );
    await tiltBy(tester, 0);
    await tiltBy(tester, 10);
    final tilt = controllers[0].tilt;
    for (final roll in [9.5, 8.5, 9.8]) {
      sensors.accelerometer.add(gravity(roll: roll));
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    // An app that moves the card itself does not leave it there.
    controllers[0].setTilt(Offset.zero, animate: false);
    await tiltBy(tester, 9.5);
    expect(controllers[0].tilt.dx, closeTo(tilt.dx, 1e-3));
  });

  testWidgets('new streams and removing the scope', (tester) async {
    await tester.pumpWidget(scope(card(0)));
    final old = sensors;
    sensors = FakeSensors();
    await tester.pumpWidget(scope(card(0)));
    expect(old.listening, (false, false));
    expect(sensors.listening, (true, false));
    old.close();
    await tester.pumpWidget(const SizedBox());
    expect(sensors.listening, (false, false));
  });
}
