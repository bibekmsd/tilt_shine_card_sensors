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
  <img src="https://raw.githubusercontent.com/bibekmsd/tilt_shine_card_sensors/main/screenshots/sensor_tilt_demo.gif" width="420" alt="A card driven by SensorTilt in orientation mode, from simulated accelerometer readings.">
</p>

<sub><b>Simulated demo:</b> recorded in a test with generated accelerometer
readings, not on a real phone. Everything after the readings is the real
<code>SensorTilt</code> pipeline (calibration, smoothing, range).</sub>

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
    calibrationSamples: 5,       // readings averaged for "flat"
    handoffDuration: Duration(milliseconds: 300),
    noDataTimeout: Duration(seconds: 3), // null waits forever
  ),
  enabled: true,
  onError: (e) => debugPrint('No motion sensors: $e'),
  child: card,
)
```

- **Card settings apply:** tilt is sent with `TiltSource.sensor`, so the
  card's `TiltConfig.axis`, `invert`, freezing and the system's reduce
  motion setting (`respectReducedMotion`) apply, as they do to touch.
- **Smooth on any screen:** readings set a target and the card moves toward
  it on the display's frames, with time-based smoothing, so it feels the
  same at 60, 90 and 120 Hz. Nothing is redrawn while the phone is still.
- **Calibration:** the way the phone is held when sensors start counts as
  "flat", averaged over the first `calibrationSamples` readings (5 by
  default, 100 ms). Call `SensorTilt.maybeOf(context)?.calibrate()` to reset
  it.
- **Touch hand-off:** while the user touches or hovers the card, sensors
  pause and touch takes over. Afterwards, and after the card is unfrozen,
  the card blends back to the sensor tilt over `handoffDuration` (300 ms)
  instead of jumping.
- **Lifecycle and visibility:** sensors stop while the app is in the
  background and while the card's route or tab is inactive (`TickerMode`
  off), and start again afterwards.
- **Screen rotation:** with `autoRotate` (on by default) the axes follow the
  screen in landscape, on phones and on tablets whose natural orientation is
  landscape, in both modes. Which way the phone is turned is read from
  gravity; motion mode reads it briefly for that.
- **Errors:** if the sensor fails, or sends nothing within `noDataTimeout`
  (3 s by default; a `TimeoutException`), `onError` is called once and the
  sensors stay off. They are not retried on every return to the app. Turn
  `enabled` off and on, or call `SensorTilt.maybeOf(context)?.start()`, to
  try again.

For full control, use `SensorTiltDriver` directly:

```dart
// Pass a TickerProvider (for example a State with
// TickerProviderStateMixin) to update on the display's frames; without
// one, the card is updated on each reading.
final driver = SensorTiltDriver(controller: controller, vsync: this)..start();
// ...
driver.dispose();
```

## Platform setup

**Android:** no permission is needed.

**iOS:** reading the accelerometer and gyroscope through Core Motion does
not show a permission prompt. But `sensors_plus`, which this package uses,
also supports the barometer, and its documentation lists
`NSMotionUsageDescription` as required. Without it, App Store Connect can
reject the build (`ITMS-90683`, missing purpose string). Add it to
`ios/Runner/Info.plist`:

```xml
<key>NSMotionUsageDescription</key>
<string>Motion data tilts the cards as you move your phone.</string>
```

See [`sensors_plus`](https://pub.dev/packages/sensors_plus) for details.

**Web:** motion sensors only work on HTTPS pages, and most desktop browsers
have none. Safari on iOS and iPadOS also sends no readings until the page
asks for permission from a user gesture. Call `requestMotionPermission()`
directly in a button's handler, before any other `await`:

```dart
ElevatedButton(
  onPressed: () async {
    if (await requestMotionPermission()) {
      SensorTilt.maybeOf(context)?.start();
    }
  },
  child: const Text('Tilt with your phone'),
)
```

It returns `true` straight away on other platforms and browsers. If the
user declines, or no readings arrive, `onError` receives a
`TimeoutException` after `noDataTimeout`. The helper uses
`dart:js_interop`, so it works in Wasm builds.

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
| [`tilt_shine_card_export`](https://pub.dev/packages/tilt_shine_card_export) | Animated GIF and APNG export, plus sharing |

## License

MIT. See [LICENSE](LICENSE). Issues:
[GitHub](https://github.com/bibekmsd/tilt_shine_card_sensors/issues).
