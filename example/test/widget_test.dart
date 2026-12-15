import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors_example/main.dart';

void main() {
  testWidgets('example builds', (tester) async {
    await tester.pumpWidget(const SensorsExampleApp());
    expect(find.byType(TiltShineCard), findsOneWidget);
    expect(find.text('Orientation'), findsOneWidget);
  });
}
