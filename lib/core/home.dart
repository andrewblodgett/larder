/// The order of blogs on Home.
///
/// A blog's place comes from its score: the ranker's (lib/core/ranking.dart),
/// or before it has enough to go on (PLAN.md §5, "Cold start") the date of its
/// newest post. Either way a blog rises by one good post, not by posting a
/// lot. Pinned blogs come first and Quiet ones are left off, unless one has a
/// post the ranker is sure of.
///
/// The order is taken at a moment and then held (PLAN.md §1, guard 2): a blog
/// that posts while you are looking at Home does not jump up under the
/// pointer. Only its newest posts change. Blogs followed since the order was
/// taken go first, since you just asked for them.
library;

import 'store.dart';

class HomeOrder {
  HomeOrder._(this._ids, this.takenAt, this.throughQuiet);

  /// The order of [blogs] by [scores] (higher first, ties and blogs without a
  /// score newest first), or without scores newest first, as of [now].
  /// [throughQuiet] are posts from Quiet blogs to show anyway, by blog id.
  factory HomeOrder.take(
    List<Blog> blogs, {
    Map<int, double>? scores,
    Map<int, Set<int>> throughQuiet = const {},
    DateTime? now,
  }) {
    int compare(Blog a, Blog b) {
      final byScore = (scores?[b.id] ?? -1).compareTo(scores?[a.id] ?? -1);
      return byScore != 0 ? byScore : _byScore(a, b);
    }

    final scored = [...blogs]..sort(compare);
    return HomeOrder._([for (final blog in scored) blog.id], now ?? DateTime.now(), throughQuiet);
  }

  final List<int> _ids;
  final DateTime takenAt;

  /// Posts from Quiet blogs that come through to Home, by blog id: only these
  /// of such a blog are shown, and the blog takes its place in the order.
  final Map<int, Set<int>> throughQuiet;

  /// [blogs] as Home shows them: pinned, then the rest, Quiet left off unless
  /// one of its posts comes through; within each, new blogs newest first,
  /// then the others in the held order.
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

    return blogs
        .where((blog) => blog.level != Level.quiet || throughQuiet.containsKey(blog.id))
        .toList()
      ..sort(compare);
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
