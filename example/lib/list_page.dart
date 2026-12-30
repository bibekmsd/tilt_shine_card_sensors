import 'package:flutter/material.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'main.dart' show DemoCard;

/// Many cards that share the sensors. Only those in view use them.
class ListPage extends StatefulWidget {
  const ListPage({super.key});

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  final _controllers = [for (var i = 0; i < 30; i++) TiltShineController()];

  static const _shines = [
    ShineConfig.holographic(intensity: 0.55),
    ShineConfig.gold(),
    ShineConfig.silver(),
  ];

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SensorTiltScope(
      config: const SensorTiltConfig(
        fusion: true,
        smoothing: 0.5,
        jitterZone: 0.5,
        sampling: SensorSampling.adaptive,
      ),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Shared sensors'),
            actions: [
              IconButton(
                tooltip: 'Set current position as flat',
                icon: const Icon(Icons.center_focus_strong),
                onPressed: () => SensorTiltScope.maybeOf(context)?.calibrate(),
              ),
            ],
          ),
          body: GridView.builder(
            padding: const EdgeInsets.all(24),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisSpacing: 24,
              crossAxisSpacing: 24,
              childAspectRatio: 0.72,
            ),
            itemCount: _controllers.length,
            itemBuilder: (context, i) => SensorTilt(
              controller: _controllers[i],
              child: TiltShineCard(
                controller: _controllers[i],
                shine: _shines[i % _shines.length],
                child: const DemoCard(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
