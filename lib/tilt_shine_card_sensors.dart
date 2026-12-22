/// Gyroscope and accelerometer support for tilt_shine_card.
library;

export 'src/motion_permission.dart' show requestMotionPermission;
export 'src/sensor_tilt.dart' show SensorTilt;
export 'src/sensor_tilt_config.dart' show SensorTiltConfig, SensorTiltMode;
export 'src/sensor_tilt_driver.dart' show SensorSample, SensorTiltDriver;
