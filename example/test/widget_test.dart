import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';
import 'package:tilt_shine_card_sensors_example/main.dart';
import 'package:tilt_shine_card_sensors_example/sensor_check.dart';

void main() {
  testWidgets('example builds', (tester) async {
    await tester.pumpWidget(const SensorsExampleApp());
    expect(find.byType(TiltShineCard), findsOneWidget);
    expect(find.text('Orientation'), findsOneWidget);
  });

  testWidgets('all pages work, and leave nothing running', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SensorsExampleApp());
    await tester.tap(find.text('List'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(TiltShineCard), findsWidgets);

    await tester.tap(find.text('Check'));
    await tester.pump();
    await tester.tap(find.text('Measure at rest'));
    await tester.pump();
    expect(find.text('Measuring…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    expect(find.textContaining('no readings'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  test('the check measures rate, gaps, noise and drift', () {
    final check = SensorCheck();
    final start = DateTime(2026);
    for (var i = 0; i < 100; i++) {
      final at = start.add(Duration(milliseconds: 20 * i + (i > 50 ? 40 : 0)));
      // 1 degree to either side, and 1 degree per second.
      final x = 9.81 * math.sin((i.isEven ? 1 : -1) * math.pi / 180);
      check.accelerometer.add(SensorSample(x, 0, 9.81, at));
      check.gyroscope.add(SensorSample(0, math.pi / 180, 0, at));
    }
    final report = check.report();
    expect(report, contains('49 readings per second, longest gap 60 ms'));
    expect(report, contains('noise 1.00°'));
    expect(report, contains('drift 1.00°'));
  });
}
