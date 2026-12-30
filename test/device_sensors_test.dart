import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'support.dart';

/// Runs the drivers on the real sensors_plus, down to its platform channels.
void main() {
  const prefix = 'dev.fluttercommunity.plus/sensors';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  late List<String> calls;
  MockStreamHandlerEventSink? accelerometer;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(const MethodChannel('$prefix/method'), (
      call,
    ) async {
      calls.add('${call.method} ${(call.arguments as int) ~/ 1000} ms');
      return null;
    });
    messenger.setMockStreamHandler(
      const EventChannel('$prefix/accelerometer'),
      MockStreamHandler.inline(
        onListen: (_, sink) {
          calls.add('listen');
          accelerometer = sink;
        },
        onCancel: (_) {
          calls.add('cancel');
          accelerometer = null;
        },
      ),
    );
  });

  SensorTiltDriver driver(int ms) {
    final driver = SensorTiltDriver(
      controller: TiltShineController(),
      config: exact.copyWith(samplingPeriod: Duration(milliseconds: ms)),
    );
    addTearDown(driver.dispose);
    return driver;
  }

  Future<List<String>> after(void Function() action) async {
    calls.clear();
    action();
    await pumpEventQueue();
    return calls.toList();
  }

  void send(double roll) {
    final s = gravity(roll: roll);
    accelerometer!.success([s.x, s.y, s.z, 0.0]);
  }

  test('one listener, at the fastest rate any card needs', () async {
    const rate = 'setAccelerationSamplingPeriod';
    final slow = driver(100);
    final fast = driver(20);
    expect(
      await after(slow.start),
      unorderedEquals(['$rate 100 ms', 'listen']),
    );
    expect(await after(fast.start), ['$rate 20 ms']);

    final slower = driver(200);
    expect((await after(slower.start)).toSet(), {
      '$rate 20 ms',
    }, reason: 'does not slow the others down');

    send(0);
    send(10);
    await pumpEventQueue();
    for (final d in [slow, fast, slower]) {
      expect(d.tilt.dx, closeTo(0.5, 1e-6));
    }

    expect(await after(slower.stop), isEmpty);
    expect(await after(fast.stop), ['$rate 100 ms']);
    expect(await after(slow.stop), ['cancel']);
  });

  test('a missing sensor stops all, and can be tried again', () async {
    final a = driver(20);
    final b = driver(20);
    await after(() {
      a.start();
      b.start();
    });
    accelerometer!.error(code: 'NO_SENSOR');
    await pumpEventQueue();
    expect(a.error, isA<PlatformException>());
    expect(b.error, isA<PlatformException>());
    expect(await after(a.start), contains('listen'));
    expect((a.isRunning, b.isRunning), (true, false));
  });
}
