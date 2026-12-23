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
