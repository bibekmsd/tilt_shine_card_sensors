import 'package:flutter/material.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

import 'check_page.dart';
import 'list_page.dart';

void main() => runApp(const SensorsExampleApp());

class SensorsExampleApp extends StatelessWidget {
  const SensorsExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'tilt_shine_card_sensors',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF5B6CD8),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0E1012),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _page = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: switch (_page) {
      0 => const SensorsPage(),
      1 => const ListPage(),
      _ => const CheckPage(),
    },
    bottomNavigationBar: NavigationBar(
      selectedIndex: _page,
      onDestinationSelected: (i) => setState(() => _page = i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.style), label: 'Card'),
        NavigationDestination(icon: Icon(Icons.grid_view), label: 'List'),
        NavigationDestination(icon: Icon(Icons.speed), label: 'Check'),
      ],
    ),
  );
}

class SensorsPage extends StatefulWidget {
  const SensorsPage({super.key});

  @override
  State<SensorsPage> createState() => _SensorsPageState();
}

class _SensorsPageState extends State<SensorsPage> {
  final _controller = TiltShineController();
  final _sensorKey = GlobalKey();
  SensorTiltConfig _config = const SensorTiltConfig();
  bool _enabled = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _calibrate() {
    final context = _sensorKey.currentContext;
    if (context != null) SensorTilt.maybeOf(context)?.calibrate();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gyroscope tilt')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: SizedBox(
              width: 260,
              height: 360,
              child: SensorTilt(
                key: _sensorKey,
                controller: _controller,
                enabled: _enabled,
                config: _config,
                onError: (e) => setState(() {
                  _error =
                      'Motion sensors are not available here. '
                      'Run this example on a phone.';
                  _enabled = false;
                }),
                child: TiltShineCard(
                  controller: _controller,
                  shine: const ShineConfig.holographic(intensity: 0.55),
                  shadow: const ShadowConfig(),
                  child: const DemoCard(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          SegmentedButton<SensorTiltMode>(
            segments: const [
              ButtonSegment(
                value: SensorTiltMode.orientation,
                label: Text('Orientation'),
                icon: Icon(Icons.screen_rotation_alt),
              ),
              ButtonSegment(
                value: SensorTiltMode.motion,
                label: Text('Motion'),
                icon: Icon(Icons.vibration),
              ),
            ],
            selected: {_config.mode},
            onSelectionChanged: (s) =>
                setState(() => _config = _config.copyWith(mode: s.first)),
          ),
          const SizedBox(height: 8),
          Text(
            _config.mode == SensorTiltMode.orientation
                ? 'The card follows how you hold the phone.'
                : 'The card swings when you move the phone, then settles.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Sensors on'),
            value: _enabled,
            onChanged: (v) => setState(() {
              _enabled = v;
              if (v) _error = null;
            }),
          ),
          SwitchListTile(
            title: const Text('Fusion'),
            subtitle: const Text('Ignore shaking, with the gyroscope'),
            value: _config.fusion,
            onChanged: _config.mode == SensorTiltMode.motion
                ? null
                : (v) => setState(
                    () => _config = _config.copyWith(
                      fusion: v,
                      smoothing: v ? 0.5 : 0.2,
                    ),
                  ),
          ),
          SwitchListTile(
            title: const Text('Save power'),
            subtitle: const Text('Read less often while the phone is still'),
            value: _config.sampling == SensorSampling.adaptive,
            onChanged: (v) => setState(
              () => _config = _config.copyWith(
                sampling: v ? SensorSampling.adaptive : SensorSampling.standard,
              ),
            ),
          ),
          ListTile(
            title: Text('Dead zone ${_config.deadZone.round()}°'),
            subtitle: Slider(
              value: _config.deadZone,
              max: 10,
              divisions: 10,
              onChanged: (v) =>
                  setState(() => _config = _config.copyWith(deadZone: v)),
            ),
          ),
          ListTile(
            title: const Text('Set current position as flat'),
            trailing: const Icon(Icons.center_focus_strong),
            enabled: _enabled && _config.mode == SensorTiltMode.orientation,
            onTap: _calibrate,
          ),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final a = _controller.angles;
              return Text(
                'x ${a.x.toStringAsFixed(1)}°   y ${a.y.toStringAsFixed(1)}°',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class DemoCard extends StatelessWidget {
  const DemoCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A1B5C), Color(0xFF5B6CD8), Color(0xFFC7B7E8)],
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.explore, size: 88, color: Colors.white),
            SizedBox(height: 12),
            Text(
              'Move your phone',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
