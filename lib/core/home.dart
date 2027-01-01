/// The order of posts on Home: one list of unread posts, the one you are most
/// likely to want first.
///
/// A post's place comes from its claim: what the ranker expects of it, faded
/// by its age and by each day you passed it over, and lower the more often its
/// blog posts (lib/core/ranking.dart), or
/// before the ranker has enough to go on (PLAN.md §5, "Cold start") simply how
/// new it is. Posts from Pinned blogs come first. Quiet blogs are left off,
/// except for a post the ranker is sure you will like. No more than [homeRun]
/// posts in a row come from one blog, and each place a blog has makes its next
/// harder to get ([keptPerPlaceTaken]), so one prolific blog cannot fill the
/// screen.
///
/// The last places go to blogs not on the list yet that the ranker is unsure
/// of ([homeTriesOneIn]), so it can learn whether you like them.
///
/// Home is one short list a day (Lists.homeLength), so that you can finish it:
/// nothing takes the place of a post you read until the next day ([homeDay]),
/// unless you ask. A post you turn down gives its place to the next best
/// ([replacementFor]). Nor does a post that arrives while you are looking at Home
/// push the rest down under the pointer (PLAN.md §1, guard 2).
library;

import 'dart:math' as math;

import 'store.dart';

/// At most this many posts in a row from one blog.
const homeRun = 2;

/// How much of their claims a blog's other posts keep for each place on Home
/// the blog has already, so that one blog cannot take most of a day's list.
const keptPerPlaceTaken = 0.7;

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

/// When the day that [time] is in started on Home.
DateTime homeDayStart(DateTime time) => homeDay(time).copyWith(hour: homeDayStartsAt);

/// What won a post its place on Home: its blog's pin, its claim, or its blog's
/// turn to be tried (see [homeTriesOneIn]).
enum WonBy { pin, claim, turn }

/// A place on Home: the post that has it, by id, and what won it.
typedef HomePlace = ({int id, WonBy wonBy});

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

/// Home's posts in order, at most [length] of [candidates], given
/// each blog's level by id. Each place goes to the best claim left, after each
/// blog's claims shrink to [keptPerPlace] for each place it has already.
/// Pinned blogs get the first places, but no more than half of them while other
/// blogs have posts to fill the rest. The last places are tries (see [_tries]).
List<HomePlace> arrangeHome(
  List<HomeCandidate> candidates,
  Map<int, Level> levels, {
  required int length,
  double keptPerPlace = keptPerPlaceTaken,
}) {
  final shown = _allowed(candidates, levels);
  final home = _HomeList(shown, levels, pinnedPlaces: length ~/ 2, keptPerPlace: keptPerPlace);
  final tryPlaces = length ~/ homeTriesOneIn;
  home.fillTo(length - tryPlaces);
  for (final post in _tries(shown, home.blogs).take(tryPlaces)) {
    home.add(post, WonBy.turn);
  }
  // For when there is too little to try.
  home.fillTo(length);
  return home.places;
}

/// The [candidates] but for Quiet blogs' posts, unless good enough.
List<HomeCandidate> _allowed(List<HomeCandidate> candidates, Map<int, Level> levels) => [
  for (final post in candidates)
    if (levels[post.blogId] != Level.quiet || post.passesQuietBar) post,
];

/// Which of [candidates], none of them on Home yet, takes over [place] there:
/// the best claim, as [arrangeHome] weighs it, given the blogs Home's posts are
/// from, in order ([blogsByPlace]). Null if there is none.
HomeCandidate? replacementFor(
  int place,
  List<int> blogsByPlace,
  List<HomeCandidate> candidates,
  Map<int, Level> levels, {
  double keptPerPlace = keptPerPlaceTaken,
}) {
  final taken = <int, int>{};
  for (final (at, blog) in blogsByPlace.indexed) {
    if (at != place) taken[blog] = (taken[blog] ?? 0) + 1;
  }
  double claim(HomeCandidate post) => post.claim * math.pow(keptPerPlace, taken[post.blogId] ?? 0);
  final allowed = _allowed(candidates, levels)..sort((a, b) => claim(b).compareTo(claim(a)));
  return allowed
          .where((post) => _runAt(place, [...blogsByPlace]..[place] = post.blogId) <= homeRun)
          .firstOrNull ??
      allowed.firstOrNull;
}

/// How many places in a row around [place] have its blog.
int _runAt(int place, List<int> blogsByPlace) {
  bool isSame(int blog) => blog == blogsByPlace[place];
  return 1 +
      blogsByPlace.skip(place + 1).takeWhile(isSame).length +
      blogsByPlace.take(place).toList().reversed.takeWhile(isSame).length;
}

/// Home as it is filled, one place at a time.
class _HomeList {
  _HomeList(
    List<HomeCandidate> candidates,
    this.levels, {
    required this.pinnedPlaces,
    required this.keptPerPlace,
  }) : _waiting = {...candidates};

  final Map<int, Level> levels;

  /// How many places Pinned blogs get before the others.
  final int pinnedPlaces;
  final double keptPerPlace;

  final posts = <HomeCandidate>[];
  final places = <HomePlace>[];
  final Set<HomeCandidate> _waiting;

  /// How many places each blog has.
  final _taken = <int, int>{};

  Iterable<int> get blogs => _taken.keys;

  void add(HomeCandidate post, WonBy wonBy) {
    _waiting.remove(post);
    posts.add(post);
    places.add((id: post.id, wonBy: wonBy));
    _taken[post.blogId] = (_taken[post.blogId] ?? 0) + 1;
  }

  /// Gives places to the best posts waiting until [length] are taken, with no
  /// more than [homeRun] in a row from one blog while another has posts (even
  /// between a Pinned blog's posts).
  void fillTo(int length) {
    while (_waiting.isNotEmpty && posts.length < length) {
      final runBlog = _runBlog;
      final next = _best(_waiting.where((post) => post.blogId != runBlog)) ?? _best(_waiting)!;
      add(next, _isPinned(next) ? WonBy.pin : WonBy.claim);
    }
  }

  HomeCandidate? _best(Iterable<HomeCandidate> posts) {
    final pinnedTaken = this.posts.where(_isPinned).length;
    HomeCandidate? best;
    var bestRank = (turn: 0, claim: 0.0);
    for (final post in posts) {
      final rank = (
        turn: !_isPinned(post) ? 1 : (pinnedTaken < pinnedPlaces ? 0 : 2),
        claim: post.claim * math.pow(keptPerPlace, _taken[post.blogId] ?? 0),
      );
      final better =
          best == null ||
          rank.turn < bestRank.turn ||
          (rank.turn == bestRank.turn &&
              (rank.claim > bestRank.claim || (rank.claim == bestRank.claim && post.id > best.id)));
      if (better) {
        best = post;
        bestRank = rank;
      }
    }
    return best;
  }

  bool _isPinned(HomeCandidate post) => levels[post.blogId] == Level.pinned;

  /// The blog of the last [homeRun] posts, if they are all one blog's.
  int? get _runBlog {
    if (posts.length < homeRun) return null;
    final run = {for (final post in posts.skip(posts.length - homeRun)) post.blogId};
    return run.length == 1 ? run.single : null;
  }
}

/// A post from each blog not among [blogsOnHome], the one with the highest
/// drawn claim, highest first. One each, as a draw that favors a blog favors
/// all its posts: a prolific blog you never read would fill every place.
Iterable<HomeCandidate> _tries(List<HomeCandidate> posts, Iterable<int> blogsOnHome) {
  final tried = {...blogsOnHome};
  final drawn = [
    for (final post in posts)
      if (post.drawnClaim != null) post,
  ]..sort((a, b) => b.drawnClaim!.compareTo(a.drawnClaim!));
  return drawn.where((post) => tried.add(post.blogId)).toList();
}
