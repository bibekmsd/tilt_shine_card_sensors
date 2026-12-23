// Renders the README and pub.dev media of tilt_shine_card_sensors:
//
//   cd tool/media && flutter test
//
// Writes to screenshots/ in the package root. Needs the tilt_shine_card and
// tilt_shine_card_export repositories checked out next to this one.
//
// There is no phone here: the accelerometer readings are simulated, and the
// GIF says so. Everything after them is the real SensorTilt pipeline
// (calibration, smoothing, range) driving a real TiltShineCard.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_media/faces.dart';
import 'package:tilt_shine_card_media/studio.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

const _screenshots = '../../screenshots';

const _g = 9.81;

/// The simulated phone angles, in degrees, at loop position [t].
({double roll, double pitch}) _angles(double t) => (
  roll: 16 * math.sin(2 * math.pi * t),
  pitch: 11 * math.cos(2 * math.pi * t),
);

/// The accelerometer reading of a phone rolled by [roll] (right edge down is
/// positive) and pitched by [pitch] (top edge toward the viewer is
/// positive) from lying flat, face up.
SensorSample _gravity(double roll, double pitch, DateTime time) {
  final r = roll * math.pi / 180;
  final p = pitch * math.pi / 180;
  return SensorSample(
    -_g * math.sin(r),
    _g * math.cos(r) * math.sin(p),
    _g * math.cos(r) * math.cos(p),
    time,
  );
}

void main() {
  testWidgets('sensor_tilt_demo.gif', (tester) async {
    const fps = 15;
    const seconds = 2.4;
    const count = (fps * seconds) ~/ 1;
    const step = Duration(microseconds: 1000000 ~/ fps);
    await startStudio(tester, const Size(520, 420));

    final sensor = StreamController<SensorSample>.broadcast();
    final controller = TiltShineController();
    final angles = ValueNotifier(_angles(0));
    final boundary = GlobalKey();
    var time = DateTime(2026);

    await tester.pumpWidget(
      stage(
        RepaintBoundary(
          key: boundary,
          child: ColoredBox(
            color: stageColor,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 190,
                      child: ValueListenableBuilder(
                        valueListenable: angles,
                        builder: (context, a, _) => _Phone(a.roll, a.pitch),
                      ),
                    ),
                    const SizedBox(width: 36),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SensorTilt(
                          controller: controller,
                          accelerometer: sensor.stream,
                          child: SizedBox(
                            width: 164,
                            height: 230,
                            child: TiltShineCard(
                              controller: controller,
                              shine: const ShineConfig.silver(),
                              shadow: const ShadowConfig(),
                              borderRadius: BorderRadius.circular(16),
                              child: const ShowcaseFace(
                                name: 'Sensors',
                                icon: Icons.screen_rotation,
                                colors: [Color(0xFF3A3F4B), Color(0xFF15171C)],
                                accent: Color(0xFFDDE3EC),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Caption(
                          'SensorTilt',
                          subtitle: 'SensorTiltMode.orientation',
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Caption(
                  'Simulated sensor input',
                  subtitle:
                      'Recorded in a test: accelerometer readings are '
                      'generated, not from a phone',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Calibrate on the first readings, as SensorTilt does on a real phone.
    final start = _angles(0);
    for (var i = 0; i < const SensorTiltConfig().calibrationSamples; i++) {
      sensor.add(_gravity(start.roll, start.pitch, time));
      time = time.add(step);
      await tester.pump(step);
    }

    void pose(double t) {
      final a = angles.value = _angles(t);
      sensor.add(_gravity(a.roll, a.pitch, time));
      time = time.add(step);
    }

    // One loop to let the smoothing settle, so the GIF loops seamlessly.
    for (var i = 0; i < count; i++) {
      pose(i / count);
      await tester.pump(step);
    }
    final frames = await captureLoop(
      tester,
      boundary,
      count: count,
      step: step,
      pose: pose,
    );
    final size = await writeGif(
      tester,
      '$_screenshots/sensor_tilt_demo.gif',
      frames,
      fps: fps,
      dither: false,
    );
    debugPrint(
      'sensor_tilt_demo.gif ${frames.first.width}x${frames.first.height} '
      '${frames.length} frames @ $fps fps: ${size ~/ 1024} KB',
    );

    await tester.pumpWidget(const SizedBox());
    await sensor.close();
    controller.dispose();
    endStudio(tester);
  });
}

/// A phone outline turned by the simulated angles, with a readout.
class _Phone extends StatelessWidget {
  const _Phone(this.roll, this.pitch);

  final double roll;
  final double pitch;

  @override
  Widget build(BuildContext context) {
    String deg(double v) => '${v.round() < 0 ? '−' : '+'}${v.abs().round()}°';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 250,
          child: Center(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.004)
                ..rotateX(pitch * math.pi / 180)
                ..rotateY(-roll * math.pi / 180),
              child: Container(
                width: 104,
                height: 206,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2F3A),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFF59627A), width: 2),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF1D2433), Color(0xFF111620)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const Icon(
                        Icons.radio_button_unchecked,
                        size: 40,
                        color: Color(0xFF3B465C),
                      ),
                      // A ball that rolls toward the low side, like a
                      // spirit level.
                      Transform.translate(
                        offset: Offset(roll * 2.4, pitch * 2.4),
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: const BoxDecoration(
                            color: Color(0xFF8FA3C8),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Caption(
          'roll ${deg(roll)}   pitch ${deg(pitch)}',
          subtitle: 'simulated phone angle',
        ),
      ],
    );
  }
}
