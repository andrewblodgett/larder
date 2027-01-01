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
/// The last places go to blogs not on the list yet that the ranker is unsure
/// of ([homeTriesOneIn]), so it can learn whether you like them.
///
/// Home is one short list a day (Lists.homeLength), so that you can finish it:
/// nothing takes the place of a post you read until the next day ([homeDay]),
/// unless you ask. Nor does a post that arrives while you are looking at Home
/// push the rest down under the pointer (PLAN.md §1, guard 2).
library;

import 'store.dart';

/// At most this many posts in a row from one blog.
const homeRun = 2;

/// One place on Home in this many tries a blog the ranker is unsure of.
const homeTriesOneIn = 6;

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
    this.drawnClaim,
    this.passesQuietBar = false,
  });

  final int id;
  final int blogId;

  /// Higher goes first.
  final double claim;

  /// The claim it would have if your taste were one drawn at random from what
  /// the ranker thinks possible: the less sure the ranker is of a post, the
  /// more luck can raise it. Null without a ranker.
  final double? drawnClaim;

  /// Whether the post is good enough to show from a Quiet blog.
  final bool passesQuietBar;
}

/// The ids of Home's posts in order, at most [length] of [candidates], given
/// each blog's level by id. Pinned blogs get the first places, but no more than
/// half of them while other blogs have posts to fill the rest. The last places
/// are tries (see [_tries]).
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
  final tryPlaces = length ~/ homeTriesOneIn;
  final best = _spread(inTurn, length - tryPlaces);
  final tries = _tries(shown, {for (final post in best) post.blogId}).take(tryPlaces);
  // The rest, for when there is too little to try.
  final order = {...best, ...tries, ...inTurn};
  return [for (final post in _spread(order, length)) post.id];
}

/// A post from each blog not among [blogsOnHome], the one with the highest
/// drawn claim, highest first. One each, as a draw that favors a blog favors
/// all its posts: a prolific blog you never read would fill every place.
Iterable<HomeCandidate> _tries(List<HomeCandidate> posts, Set<int> blogsOnHome) {
  final drawn = [
    for (final post in posts)
      if (post.drawnClaim != null && !blogsOnHome.contains(post.blogId)) post,
  ]..sort((a, b) => b.drawnClaim!.compareTo(a.drawnClaim!));
  final tried = <int>{};
  return drawn.where((post) => tried.add(post.blogId)).toList();
}

/// The first [length] of [posts], in turn, with no more than [homeRun] in a
/// row from one blog: where the next would make the run too long, the next
/// post from another blog goes first (even between a Pinned blog's posts).
List<HomeCandidate> _spread(Iterable<HomeCandidate> posts, int length) {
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
