/// Time spent actively reading (PLAN.md §5, "Dwell"): it runs only while the
/// window has focus and you have done something (scrolled, moved the mouse,
/// pressed a key) in the last [ActiveClock.idleAfter]. A post left open over
/// lunch stops counting half a minute after you walked away.
library;

class ActiveClock {
  /// Starts at [now]. [attended] says you are there: you just opened what is
  /// being timed. If not (a tab put back as Larder starts), time counts from
  /// your first input.
  ActiveClock({required DateTime now, this._focused = true, bool attended = true})
    : _lastInput = attended ? now : now.subtract(idleAfter),
      _countedTo = now;

  /// How long after your last input time stops counting.
  static const idleAfter = Duration(seconds: 30);

  bool _focused;
  DateTime _lastInput;

  /// Time before this has been looked at and, if active, counted.
  DateTime _countedTo;

  Duration _total = Duration.zero;
  Duration _taken = Duration.zero;

  /// All active time so far.
  Duration total(DateTime now) {
    _advance(now);
    return _total;
  }

  /// You did something.
  void touch(DateTime now) {
    _advance(now);
    if (now.isAfter(_lastInput)) _lastInput = now;
  }

  /// The window gained or lost focus. Gaining it does not count as input: a
  /// window brought forward by accident is not being read.
  void setFocused(bool focused, DateTime now) {
    _advance(now);
    _focused = focused;
  }

  /// The active time since the last call (or since the clock started), for
  /// saving in pieces.
  Duration take(DateTime now) {
    _advance(now);
    final piece = _total - _taken;
    _taken = _total;
    return piece;
  }

  void _advance(DateTime now) {
    if (!now.isAfter(_countedTo)) return;
    if (_focused) {
      final idleFrom = _lastInput.add(idleAfter);
      final end = now.isBefore(idleFrom) ? now : idleFrom;
      if (end.isAfter(_countedTo)) _total += end.difference(_countedTo);
    }
    _countedTo = now;
  }
}
