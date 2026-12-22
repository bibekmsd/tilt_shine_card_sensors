import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Asks the browser for permission to read motion sensors, where it needs
/// to.
///
/// Safari on iOS and iPadOS sends no motion readings until the page calls
/// `DeviceMotionEvent.requestPermission()` from a user gesture, over HTTPS.
/// Call this directly in a button's `onPressed`, before any `await`, then
/// start the sensors if it returns `true`:
///
/// ```dart
/// onPressed: () async {
///   if (await requestMotionPermission()) {
///     SensorTilt.maybeOf(context)?.start();
///   }
/// }
/// ```
///
/// Returns `true` if permission was granted or the browser does not ask
/// for it, and `false` if the user declined or the browser refused, for
/// example because the call did not come from a user gesture.
Future<bool> requestMotionPermission() async {
  final event = globalContext['DeviceMotionEvent'];
  if (event == null || !event.isA<JSObject>()) return true;
  final ctor = event as JSObject;
  if (!ctor.has('requestPermission')) return true;
  try {
    // Called synchronously, before the first await, so the browser still
    // sees the user gesture.
    final result = await ctor
        .callMethod<JSPromise<JSString>>('requestPermission'.toJS)
        .toDart;
    return result.toDart == 'granted';
  } catch (_) {
    return false;
  }
}
