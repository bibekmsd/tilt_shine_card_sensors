/// One reading from a 3-axis sensor.
class SensorSample {
  /// Creates a reading.
  const SensorSample(this.x, this.y, this.z, this.timestamp);

  /// X axis: toward the right edge of the screen.
  final double x;

  /// Y axis: toward the top edge of the screen.
  final double y;

  /// Z axis: out of the screen, toward the viewer.
  final double z;

  /// When the reading was taken.
  final DateTime timestamp;
}
