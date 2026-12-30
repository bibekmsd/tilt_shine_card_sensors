## 1.1.0 - 2026-12-30

No breaking changes.

### New

* `SensorTiltConfig.fusion`: combines the gyroscope with the accelerometer
  in orientation mode, so that walking or shaking does not move the card.
  Uses the accelerometer alone on phones without a gyroscope.
* `deadZone`: keeps the card flat near the neutral position, and grows
  evenly from there. `jitterZone`: ignores small wobbles at any angle.
* `SensorTiltScope`, `SensorTiltSource` and `SensorTiltDriver.shared`: any
  number of cards share the sensors, the calibration and the settings.
  `SensorTiltSource.retry()` tries again for all of them after an error.
* `sampling`: `SensorSampling.adaptive` reads the sensors less often while
  the phone is still, and `lowPower` also while it moves.
* The example has a page of cards that share the sensors, and one that
  measures a phone's sensors.

### Changed

* Sensors stop while a card cannot be seen, for example because it was
  scrolled away. Set `pauseOffscreen: false` for the old behaviour.

### Fixed

* Several cards with different `samplingPeriod`s no longer change each
  other's rate: the sensor runs at the fastest one asked for.

## 1.0.0 - 2026-12-23

First stable release. Includes the unpublished 0.1.1.

### Breaking changes

* Requires `tilt_shine_card` ^1.0.0, for `TiltSource`.
* Tilt is sent with `TiltSource.sensor`, so the card's
  `TiltConfig.axis`, `invert`, reduce-motion setting and freezing apply.
  Sensor tilt for a controller without a card is dropped, so code that
  uses `SensorTiltDriver` without a card should read `driver.tilt`
  instead of `controller.tilt`.
* The neutral position is the average of the first `calibrationSamples`
  readings (default 5) instead of the first one.

### New

* `SensorTilt` updates the card on the display's frames, with time-based
  smoothing, and draws nothing while the target is still.
  `SensorTiltDriver` takes an optional `vsync` for the same.
* The card blends back to the sensor tilt over `handoffDuration` after
  touch ends, after it is unfrozen and when sensors start, instead of
  jumping.
* `noDataTimeout` (default 3 s): no readings after starting is reported
  as a `TimeoutException`, for browsers that send nothing.
* `requestMotionPermission()` for Safari on iOS, Wasm-compatible.
* `SensorTiltDriver.onError` is no longer `final`: assign a new callback
  at any time. A new `onError` on `SensorTilt` takes effect without
  restarting the sensors.

### Fixes and behaviour

* Sensors pause while `TickerMode` is off, for example in an inactive
  tab or route.
* After an error, sensors are not restarted on every app resume. The
  error is kept in `SensorTiltDriver.error` until `start()` or `enabled`
  is turned off and on.
* Motion mode follows screen rotation too.

### Docs

* Clearer package description and README, with links to the related
  packages on pub.dev.
* iOS apps need `NSMotionUsageDescription` in `Info.plist`.
* README demo recorded from simulated accelerometer readings, labelled
  as such.

## 0.1.0

* First release.
* `SensorTilt` widget and `SensorTiltDriver`: drive a `TiltShineCard` from
  the accelerometer (orientation mode) or gyroscope (motion mode).
* Smoothing, range, inversion, calibration, touch hand-off, and pausing in
  the background.
* Follows screen rotation (`autoRotate`), including tablets whose natural
  orientation is landscape.
