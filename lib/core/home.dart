/// The order of blogs on Home.
///
/// A blog's place comes from its score: for now (before the ranker, PLAN.md §5
/// "Cold start") the date of its newest post, so a blog rises by posting, not by
/// posting a lot. Pinned blogs come first and Quiet ones are left off.
///
/// The order is taken at a moment and then held (PLAN.md §1, guard 2): a blog
/// that posts while you are looking at Home does not jump up under the
/// pointer. Only its newest posts change. Blogs followed since the order was
/// taken go first, since you just asked for them.
library;

import 'store.dart';

class HomeOrder {
  HomeOrder._(this._ids, this.takenAt);

  /// The order of [blogs] by score, as of [now].
  factory HomeOrder.take(List<Blog> blogs, {DateTime? now}) {
    final scored = [...blogs]..sort(_byScore);
    return HomeOrder._([for (final blog in scored) blog.id], now ?? DateTime.now());
  }

  final List<int> _ids;
  final DateTime takenAt;

  /// [blogs] as Home shows them: pinned, then the rest, Quiet left off; within
  /// each, new blogs by score, then the others in the held order.
  List<Blog> arrange(List<Blog> blogs) {
    final place = {for (var i = 0; i < _ids.length; i++) _ids[i]: i};
    int compare(Blog a, Blog b) {
      final pinned = _pinnedFirst(a, b);
      if (pinned != 0) return pinned;
      final (pa, pb) = (place[a.id], place[b.id]);
      if (pa == null && pb == null) return _byScore(a, b);
      if (pa == null) return -1;
      if (pb == null) return 1;
      return pa.compareTo(pb);
    }

    return blogs.where((blog) => blog.level != Level.quiet).toList()..sort(compare);
  }

  bool olderThan(Duration age, {DateTime? now}) =>
      (now ?? DateTime.now()).difference(takenAt) > age;
}

int _pinnedFirst(Blog a, Blog b) =>
    (b.level == Level.pinned ? 1 : 0) - (a.level == Level.pinned ? 1 : 0);

/// Newest post first; blogs with no posts last, alphabetically.
int _byScore(Blog a, Blog b) {
  final (la, lb) = (a.lastPost, b.lastPost);
  if (la == null && lb == null) return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  if (la == null) return 1;
  if (lb == null) return -1;
  return lb.compareTo(la);
}
