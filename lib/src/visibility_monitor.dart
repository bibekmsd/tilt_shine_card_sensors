import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Tells whether render objects can be seen. Not exported.
///
/// Looks after frames, as nothing can appear or disappear without one, but
/// causes none, and at most every 100 ms.
class VisibilityMonitor {
  VisibilityMonitor._();

  /// The monitor of the app.
  static final VisibilityMonitor instance = VisibilityMonitor._();

  final Set<void Function()> _checks = {};
  bool _waitingForFrame = false;
  bool _missedFrame = false;
  Timer? _pause;

  /// Calls [check] whenever visibility may have changed.
  void add(void Function() check) {
    _checks.add(check);
    _waitForFrame();
  }

  /// Stops calling [check].
  void remove(void Function() check) {
    _checks.remove(check);
    if (_checks.isEmpty) {
      _pause?.cancel();
      _pause = null;
    }
  }

  void _waitForFrame() {
    if (_waitingForFrame || _checks.isEmpty) return;
    _waitingForFrame = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _waitingForFrame = false;
      _waitForFrame();
      if (_pause != null) {
        _missedFrame = true;
      } else {
        _run();
      }
    });
  }

  void _run() {
    if (_checks.isEmpty) return;
    _missedFrame = false;
    _pause = Timer(const Duration(milliseconds: 100), () {
      _pause = null;
      if (_missedFrame) _run();
    });
    for (final check in _checks.toList()) {
      if (_checks.contains(check)) check();
    }
  }

  /// Whether any part of [object] is inside the screen and what clips it,
  /// and nothing above it hides it. What covers it is not considered.
  static bool canBeSeen(RenderObject object) {
    if (!object.attached) return false;
    var rect = object.paintBounds;
    // Something without a size cannot tell where the card is.
    if (rect.isEmpty) return true;
    RenderObject child = object;
    for (
      var parent = child.parent;
      parent != null;
      child = parent, parent = parent.parent
    ) {
      if (!parent.paintsChild(child)) return false;
      if (parent is RenderView) {
        return rect.overlaps(Offset.zero & parent.size);
      }
      final transform = Matrix4.identity();
      parent.applyPaintTransform(child, transform);
      rect = MatrixUtils.transformRect(transform, rect);
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        if (!rect.overlaps(clip)) return false;
        rect = rect.intersect(clip);
      }
    }
    return true;
  }
}
