/// The order of posts on Home: one list of unread posts, the one you are most
/// likely to want first.
///
/// A post's place comes from its claim: what the ranker expects of it, faded
/// by its age and by each day you passed it over (lib/core/ranking.dart), or
/// before the ranker has enough to go on (PLAN.md §5, "Cold start") simply how
/// new it is. Posts from Pinned blogs come first. Quiet blogs are left off,
/// except for a post the ranker is sure you will like. No more than [homeRun]
/// posts in a row come from one blog, so one prolific blog cannot fill the
/// screen.
///
/// Home is one short list a day (Lists.homeLength), so that you can finish it:
/// nothing takes the place of a post you read until the next day ([homeDay]),
/// unless you ask. Nor does a post that arrives while you are looking at Home
/// push the rest down under the pointer (PLAN.md §1, guard 2).
library;

import 'store.dart';

/// At most this many posts in a row from one blog.
const homeRun = 2;

/// The hour a new day starts on Home: late enough that reading past midnight
/// does not bring a new list.
const homeDayStartsAt = 4;

/// The day whose list Home has at [time].
DateTime homeDay(DateTime time) {
  final local = time.toLocal();
  final yesterday = local.hour < homeDayStartsAt ? 1 : 0;
  return DateTime(local.year, local.month, local.day - yesterday);
}

/// What Home needs to know to place a post.
class HomeCandidate {
  const HomeCandidate({
    required this.id,
    required this.blogId,
    required this.claim,
    this.passesQuietBar = false,
  });

  final int id;
  final int blogId;

  /// Higher goes first.
  final double claim;

  /// Whether the post is good enough to show from a Quiet blog.
  final bool passesQuietBar;
}

/// The ids of Home's posts in order, at most [length] of [candidates], given
/// each blog's level by id. Pinned blogs get the first places, but no more than
/// half of them while other blogs have posts to fill the rest.
List<int> arrangeHome(
  List<HomeCandidate> candidates,
  Map<int, Level> levels, {
  required int length,
}) {
  final shown = [
    for (final post in candidates)
      if (levels[post.blogId] != Level.quiet || post.passesQuietBar) post,
  ];
  shown.sort((a, b) {
    final byClaim = b.claim.compareTo(a.claim);
    return byClaim != 0 ? byClaim : b.id.compareTo(a.id);
  });
  bool isPinned(HomeCandidate post) => levels[post.blogId] == Level.pinned;
  final pinned = shown.where(isPinned).toList();
  final others = shown.where((post) => !isPinned(post));
  final pinnedPlaces = length ~/ 2;
  final inTurn = [...pinned.take(pinnedPlaces), ...others, ...pinned.skip(pinnedPlaces)];
  return [for (final post in _spread(inTurn, length)) post.id];
}

/// The first [length] of [posts], in turn, with no more than [homeRun] in a
/// row from one blog: where the next would make the run too long, the next
/// post from another blog goes first (even between a Pinned blog's posts).
List<HomeCandidate> _spread(List<HomeCandidate> posts, int length) {
  final waiting = [...posts];
  final placed = <HomeCandidate>[];
  while (waiting.isNotEmpty && placed.length < length) {
    final runBlog = _runBlog(placed);
    final next = runBlog == null ? 0 : waiting.indexWhere((post) => post.blogId != runBlog);
    placed.add(waiting.removeAt(next < 0 ? 0 : next));
  }
  return placed;
}

/// The blog of the last [homeRun] posts placed, if they are all one blog's.
int? _runBlog(List<HomeCandidate> placed) {
  if (placed.length < homeRun) return null;
  final blog = placed.last.blogId;
  for (var i = placed.length - homeRun; i < placed.length; i++) {
    if (placed[i].blogId != blog) return null;
  }
  return blog;
}
