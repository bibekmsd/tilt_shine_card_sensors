# tilt_shine_card_sensors

[![pub package](https://img.shields.io/pub/v/tilt_shine_card_sensors.svg)](https://pub.dev/packages/tilt_shine_card_sensors)
[![pub points](https://img.shields.io/pub/points/tilt_shine_card_sensors)](https://pub.dev/packages/tilt_shine_card_sensors/score)
[![CI](https://github.com/bibekmsd/tilt_shine_card_sensors/actions/workflows/ci.yml/badge.svg)](https://github.com/bibekmsd/tilt_shine_card_sensors/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Gyroscope and accelerometer companion for
[`tilt_shine_card`](https://pub.dev/packages/tilt_shine_card). Tilt your
cards by moving the phone: a gyroscope or accelerometer driven 3D tilt with
holographic and metallic shine, like a real card in your hand.

<p align="center">
  <img src="https://raw.githubusercontent.com/bibekmsd/tilt_shine_card_sensors/main/screenshots/phone_tilt.webp" width="300" alt="A card tilting as the phone moves (orientation mode).">
</p>

This is a separate package so the core stays dependency-free: only apps that
want motion control pull in `sensors_plus`.

## Install

```sh
flutter pub add tilt_shine_card tilt_shine_card_sensors
```

## Usage

```dart
import 'package:tilt_shine_card/tilt_shine_card.dart';
import 'package:tilt_shine_card_sensors/tilt_shine_card_sensors.dart';

final controller = TiltShineController();

SensorTilt(
  controller: controller,
  child: TiltShineCard(
    controller: controller,
    shine: const ShineConfig.holographic(),
    child: MyCard(),
  ),
)
```

Give `SensorTilt` and the card the **same controller**.

## Modes

| Mode | Sensor | Feel |
| --- | --- | --- |
| `SensorTiltMode.orientation` (default) | Accelerometer | The card follows how you hold the phone, like looking through a window. Stable, no drift. |
| `SensorTiltMode.motion` | Gyroscope | The card swings when the phone moves and springs back to flat when it stops. |

## Configuration

```dart
SensorTilt(
  controller: controller,
  config: const SensorTiltConfig(
    mode: SensorTiltMode.orientation,
    range: 25,                  // degrees of phone rotation for full tilt
    smoothing: 0.2,             // 0..1, lower = smoother but laggier
    motionDecay: 3,             // motion mode: how fast it settles
    invertX: false,
    invertY: false,
    pauseWhileInteracting: true, // touch wins over sensors
  ),
  enabled: true,
  onError: (e) => debugPrint('No motion sensors: $e'),
  child: card,
)
```

- **Calibration:** the way the phone is held when sensors start counts as
  "flat". Call `SensorTilt.maybeOf(context)?.calibrate()` to reset it.
- **Touch hand-off:** while the user touches or hovers the card, sensors pause
  and the touch tilt takes over.
- **Lifecycle:** sensors stop while the app is in the background.
- **Screen rotation:** with `autoRotate` (on by default) the axes follow the
  screen in landscape, on phones and on tablets whose natural orientation is
  landscape. Which way the phone is turned is read from gravity in
  orientation mode; motion mode uses the device's natural axes.
- **Unsupported platforms** (desktop, most browsers) report through `onError`
  and leave the card alone.

For full control, use `SensorTiltDriver` directly:

```dart
final driver = SensorTiltDriver(controller: controller)..start();
// ...
driver.dispose();
```

## Platform setup

Accelerometer and gyroscope need no permissions on Android or iOS. See
[`sensors_plus`](https://pub.dev/packages/sensors_plus) for details.

## Example

```sh
cd example
flutter run   # on a real phone; simulators have no motion sensors
```

Tested with simulated sensor readings; please report how it feels on your
devices.

## Related packages

| Package | What it does |
| --- | --- |
| [`tilt_shine_card`](https://pub.dev/packages/tilt_shine_card) | The core: 3D tilt, shine, parallax, spin and PNG capture |
| [`tilt_shine_card_sensors`](https://pub.dev/packages/tilt_shine_card_sensors) | Tilt cards with the gyroscope and accelerometer |
| [`tilt_shine_card_export`](https://pub.dev/packages/tilt_shine_card_export) | Animated GIF and APNG export, plus sharing |

## License

MIT. See [LICENSE](LICENSE). Issues:
[GitHub](https://github.com/bibekmsd/tilt_shine_card_sensors/issues).
