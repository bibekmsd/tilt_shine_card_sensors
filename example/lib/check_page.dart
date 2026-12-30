import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'sensor_check.dart';

/// Tests the sensors of a real phone: numbers at rest, then live angles with
/// and without fusion, to compare by eye.
class CheckPage extends StatefulWidget {
  const CheckPage({super.key});

  @override
  State<CheckPage> createState() => _CheckPageState();
}

class _CheckPageState extends State<CheckPage> {
  static const _duration = Duration(seconds: 10);
  static const _period = Duration(milliseconds: 20);

  // The full tilt is 90 degrees, so a tilt times 90 is an angle.
  static const _angles = SensorTiltConfig(
    range: 90,
    smoothing: 1,
    autoRotate: false,
  );

  final _controllers = [TiltShineController(), TiltShineController()];
  late final _drivers = [
    SensorTiltDriver(controller: _controllers[0], config: _angles),
    SensorTiltDriver(
      controller: _controllers[1],
      config: _angles.copyWith(fusion: true),
    ),
  ];

  final List<StreamSubscription<Object>> _subscriptions = [];
  Timer? _checkTimer;
  late final Timer _repaint;
  String? _report;

  @override
  void initState() {
    super.initState();
    for (final driver in _drivers) {
      driver.start();
    }
    _repaint = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _repaint.cancel();
    _stopCheck();
    for (final driver in _drivers) {
      driver.dispose();
    }
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _stopCheck() {
    _checkTimer?.cancel();
    _checkTimer = null;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
  }

  void _startCheck() {
    final check = SensorCheck();
    // A missing sensor shows up as "no readings".
    void ignore(Object _) {}
    _subscriptions.addAll([
      accelerometerEventStream(samplingPeriod: _period).listen(
        (e) =>
            check.accelerometer.add(SensorSample(e.x, e.y, e.z, e.timestamp)),
        onError: ignore,
      ),
      gyroscopeEventStream(samplingPeriod: _period).listen(
        (e) => check.gyroscope.add(SensorSample(e.x, e.y, e.z, e.timestamp)),
        onError: ignore,
      ),
    ]);
    setState(() {
      _report = null;
      _checkTimer = Timer(_duration, () {
        _stopCheck();
        setState(() => _report = check.report());
      });
    });
  }

  void _setFlat() {
    for (final driver in _drivers) {
      driver.calibrate();
    }
  }

  static String _format(Offset tilt) =>
      '${(tilt.dx * 90).toStringAsFixed(1)}°  '
      '${(tilt.dy * 90).toStringAsFixed(1)}°';

  @override
  Widget build(BuildContext context) {
    final checking = _checkTimer != null;
    const figures = TextStyle(
      fontSize: 18,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Check this phone')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            '1. Put the phone on a table and do not touch it for 10 seconds.',
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: checking ? null : _startCheck,
            child: Text(checking ? 'Measuring…' : 'Measure at rest'),
          ),
          if (_report case final report?) ...[
            const SizedBox(height: 12),
            SelectableText(report),
            TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: report)),
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
            ),
          ],
          const Divider(height: 40),
          const Text(
            '2. Set flat, turn and shake the phone, and put it back. Both '
            'angles should return to about 0. While shaking, the angle with '
            'fusion should be the calmer one.',
          ),
          const SizedBox(height: 12),
          ListTile(
            title: const Text('Accelerometer'),
            trailing: Text(_format(_drivers[0].tilt), style: figures),
          ),
          ListTile(
            title: const Text('With fusion'),
            trailing: Text(_format(_drivers[1].tilt), style: figures),
          ),
          if (_drivers[0].error != null)
            const Text('Motion sensors are not available here.'),
          OutlinedButton(onPressed: _setFlat, child: const Text('Set flat')),
        ],
      ),
    );
  }
}
