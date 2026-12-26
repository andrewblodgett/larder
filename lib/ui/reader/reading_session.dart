/// One stretch of reading a post, from opening it to leaving it: how long you
/// actively read and how far you got (PLAN.md §5, "Signals").
///
/// It saves what it has measured every [ReadingSession.saveEvery] and when it
/// ends, as events: pieces of active time, and the depth whenever it has
/// grown. Saving as it goes means a crash loses seconds, not the session.
library;

import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding;

import '../../core/active_time.dart';
import '../../core/store.dart';

class ReadingSession {
  /// Starts now. [attended] says you opened the post yourself (see
  /// [ActiveClock]).
  ReadingSession(this.store, this.postId, {bool attended = true, DateTime Function()? clock})
    : _now = clock ?? DateTime.now {
    final state = WidgetsBinding.instance.lifecycleState;
    _active = ActiveClock(
      now: _now(),
      focused: state == null || state == AppLifecycleState.resumed,
      attended: attended,
    );
    // On the Linux desktop "resumed" means the window has focus; "inactive",
    // that another window has it.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => _active.setFocused(state == AppLifecycleState.resumed, _now()),
    );
    _timer = Timer.periodic(saveEvery, (_) => onTick?.call());
  }

  static const saveEvery = Duration(seconds: 15);

  /// Depth changes smaller than this are not worth an event of their own.
  static const _depthStep = 0.05;

  final Store store;
  final int postId;
  final DateTime Function() _now;

  late final ActiveClock _active;
  late final AppLifecycleListener _lifecycle;
  late final Timer _timer;

  /// Called every [saveEvery], so the page can measure the depth (by then its
  /// pictures have mostly loaded) before the save.
  void Function()? onTick;

  double _depth = 0;
  double _savedDepth = 0;

  /// You did something: scrolled, pointed, pressed a key.
  void touch() => _active.touch(_now());

  /// All the active reading so far in this session.
  Duration get activeSoFar => _active.total(_now());

  /// How far through the post the bottom of the window is, 0 to 1. Only the
  /// farthest counts.
  void reached(double depth) {
    if (depth > _depth) _depth = depth.clamp(0.0, 1.0);
  }

  /// Saves what was measured since the last save. Small growth in depth
  /// waits for the next save, except at the [last] one.
  void save({bool last = false}) {
    final now = _now();
    final active = _active.take(now);
    if (active > Duration.zero) store.recordDwell(postId, active, at: now);
    final grown = _depth - _savedDepth;
    if (grown > 0 && (grown >= _depthStep || _depth == 1 || last)) {
      store.recordDepth(postId, _depth, at: now);
      _savedDepth = _depth;
    }
  }

  /// Leaving the post: the last save.
  void end() {
    _timer.cancel();
    _lifecycle.dispose();
    save(last: true);
  }
}
