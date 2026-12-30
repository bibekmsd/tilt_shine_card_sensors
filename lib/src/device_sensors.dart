import 'dart:async';

import 'package:sensors_plus/sensors_plus.dart' as plus;

import 'sensor_sample.dart';

/// Readings somebody listens to, at a rate that can change. Not exported.
abstract interface class SensorFeed {
  /// Listens to [stream], whose rate is its own business.
  factory SensorFeed.of(
    Stream<SensorSample> stream, {
    required void Function(SensorSample sample) onData,
    required void Function(Object error) onError,
  }) = _StreamFeed;

  /// Asks for a reading this often.
  set period(Duration value);

  /// Stops listening.
  void cancel();
}

class _StreamFeed implements SensorFeed {
  _StreamFeed(
    Stream<SensorSample> stream, {
    required void Function(SensorSample sample) onData,
    required void Function(Object error) onError,
  }) : _subscription = stream.listen(
         onData,
         onError: (Object e) => onError(e),
         cancelOnError: true,
       );

  final StreamSubscription<SensorSample> _subscription;

  @override
  set period(Duration value) {}

  @override
  void cancel() => _subscription.cancel();
}

/// A sensor of the device, shared by everything in the app that reads it.
///
/// `sensors_plus` has one sampling rate per sensor, and the last one asked
/// for wins. This keeps track of who needs what and asks for the fastest, so
/// one card cannot slow another one down. Not exported.
class DeviceSensor {
  DeviceSensor._(this._open);

  /// The accelerometer, gravity included.
  static final DeviceSensor accelerometer = DeviceSensor._(
    (period) => plus
        .accelerometerEventStream(samplingPeriod: period)
        .map((e) => SensorSample(e.x, e.y, e.z, e.timestamp)),
  );

  /// The gyroscope.
  static final DeviceSensor gyroscope = DeviceSensor._(
    (period) => plus
        .gyroscopeEventStream(samplingPeriod: period)
        .map((e) => SensorSample(e.x, e.y, e.z, e.timestamp)),
  );

  /// Sets the sampling rate and returns the sensor's broadcast stream.
  final Stream<SensorSample> Function(Duration period) _open;

  final Map<_DeviceFeed, Duration> _needs = {};
  Duration? _period;

  /// Listens to the sensor, with a reading at least every [period].
  SensorFeed listen({
    required Duration period,
    required void Function(SensorSample sample) onData,
    required void Function(Object error) onError,
  }) {
    final feed = _DeviceFeed(this);
    _needs[feed] = period;
    feed._subscription = _open(_period = _fastest).listen(
      onData,
      onError: (Object e) {
        feed.cancel();
        onError(e);
      },
      cancelOnError: true,
    );
    return feed;
  }

  Duration get _fastest => _needs.values.reduce((a, b) => a < b ? a : b);

  void _need(_DeviceFeed feed, Duration? period) {
    if (period == null) {
      _needs.remove(feed);
    } else if (_needs.containsKey(feed)) {
      _needs[feed] = period;
    }
    if (_needs.isEmpty) {
      _period = null;
    } else if (_fastest != _period) {
      // The stream is the one that is already listened to.
      _open(_period = _fastest);
    }
  }
}

class _DeviceFeed implements SensorFeed {
  _DeviceFeed(this._sensor);

  final DeviceSensor _sensor;
  StreamSubscription<SensorSample>? _subscription;

  @override
  set period(Duration value) => _sensor._need(this, value);

  @override
  void cancel() {
    _subscription?.cancel();
    _subscription = null;
    _sensor._need(this, null);
  }
}
