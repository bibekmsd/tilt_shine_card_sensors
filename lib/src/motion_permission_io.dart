/// Asks the browser for permission to read motion sensors, where it needs
/// to. See the web version for details.
///
/// Outside the web, accelerometer and gyroscope readings need no
/// permission, so this returns `true` straight away.
Future<bool> requestMotionPermission() async => true;
