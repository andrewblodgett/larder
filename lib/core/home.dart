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
/// The order is taken at a moment and then held (PLAN.md §1, guard 2): a post
/// that arrives while you are looking at Home does not push the rest down
/// under the pointer. It shows the next time the order is taken.
library;

import 'store.dart';

/// At most this many posts in a row from one blog.
const homeRun = 2;

/// At most this many posts on Home.
const homeLength = 150;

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

/// The ids of [candidates] in Home's order, given each blog's level by id.
List<int> arrangeHome(List<HomeCandidate> candidates, Map<int, Level> levels) {
  final shown = [
    for (final post in candidates)
      if (levels[post.blogId] != Level.quiet || post.passesQuietBar) post,
  ];
  bool pinned(HomeCandidate post) => levels[post.blogId] == Level.pinned;
  shown.sort((a, b) {
    if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
    final byClaim = b.claim.compareTo(a.claim);
    return byClaim != 0 ? byClaim : b.id.compareTo(a.id);
  });
  return [for (final post in _spread(shown)) post.id];
}

/// The first [homeLength] of [posts], best first, with no more than [homeRun] in a row from one blog:
/// where the next best would make the run too long, the best post from
/// another blog goes first (even between a Pinned blog's posts).
List<HomeCandidate> _spread(List<HomeCandidate> posts) {
  final waiting = [...posts];
  final placed = <HomeCandidate>[];
  while (waiting.isNotEmpty && placed.length < homeLength) {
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
