/// Why a post is where it is, in plain words (PLAN.md §5, "Reasons").
///
/// On Home, what won it its place ([homeReason]).
///
/// On the blog page, why the ranker expects what it does of it ([note]): for a post it expects you to like (3
/// stars or more), the part of the prediction that raises it most; for one it
/// expects you not to (2 or less), the part that lowers it most. In between,
/// or when no part stands out, only the stars.
///
/// The direction follows the stars shown, not the average post: an average
/// post is low on the star scale (every post passed over counts as half a
/// star), so a 1½★ post can be above average, and "you read this blog more
/// than most" under 1½★ would read as a contradiction.
library;

import 'home.dart';
import 'ranker.dart';
import 'ranking.dart';
import 'value.dart';

/// Parts smaller than this (about an eighth of a star) are not worth a reason.
const _noticeable = 0.03;

/// The judged post a prediction leans on most, as a reason names it.
class Neighbour {
  const Neighbour({required this.title, required this.source, this.stars});

  final String title;
  final ValueSource source;

  /// Your rating, when [source] is [ValueSource.rated].
  final double? stars;
}

/// Stars as the blog page writes them: "4", "3½", "½".
String starsText(double stars) {
  final whole = stars.floor();
  final half = stars - whole >= 0.5;
  return whole == 0 ? '½' : '$whole${half ? '½' : ''}';
}

/// Stars at or above this raise a reason for liking it; at or below
/// [_lowStars], one for not.
const _highStars = 3.0, _lowStars = 2.0;

/// The note under a post the ranker has a view on: its predicted stars, and
/// when one part stands out, why.
String note(Prediction prediction, {Neighbour? closest}) {
  final stars = '≈ ${starsText(valueToStars(prediction.mean))}★';
  final why = reason(prediction, closest: closest);
  return why == null ? stars : '$stars · $why';
}

String? reason(Prediction prediction, {Neighbour? closest}) {
  final stars = valueToStars(prediction.mean);
  if (stars > _lowStars && stars < _highStars) return null;
  final up = stars >= _highStars;
  Term? strongest;
  var size = _noticeable;
  for (final MapEntry(key: term, value: part) in prediction.terms.entries) {
    final along = up ? part : -part;
    if (along > size) {
      strongest = term;
      size = along;
    }
  }
  return switch (strongest) {
    null => null,
    Term.similar when closest != null => _like(closest),
    final term when up => _likedFor(term),
    Term.similar || Term.topic => 'on topics you pass over',
    Term.blog => 'you read this blog less than most',
    Term.length => 'a length you tend to leave',
    Term.excerpt => 'only an excerpt in the feed',
    Term.series => 'one of a series',
  };
}

/// Why [term] raises what the ranker expects of a post.
String _likedFor(Term term) => switch (term) {
  Term.similar || Term.topic => 'on topics you read',
  Term.blog => 'you read this blog more than most',
  Term.length => 'a length you read',
  Term.excerpt => 'only an excerpt in the feed',
  Term.series => 'a series you read',
};

String _like(Neighbour closest) {
  final how = switch (closest.source) {
    ValueSource.rated => 'you rated ${starsText(closest.stars!)}★',
    ValueSource.read => 'you read',
    ValueSource.turnedDown => 'you turned down',
    ValueSource.skipped => 'you didn\'t open',
  };
  return 'like “${closest.title}”, which $how';
}

/// How many times over posting less often than most must raise a claim to be
/// worth a reason.
const _noticeableLift = 1.1;

/// How long a post is new.
const _newFor = Duration(days: 2);

/// Why a post is on Home, in a few words: what won it its place, and for a
/// post there by its claim, what raised the claim most over that of an average
/// post from a blog that posts as often as most of yours ([usualPostsPerWeek]).
/// Null when nothing stands out.
String? homeReason({
  required WonBy wonBy,
  required Prediction prediction,
  required Duration age,
  required double postsPerWeek,
  required double usualPostsPerWeek,
  Neighbour? closest,
}) {
  switch (wonBy) {
    case WonBy.pin:
      return 'pinned';
    case WonBy.turn:
      return 'giving this blog a turn';
    case WonBy.claim:
  }
  final taste = _strongestLift(prediction);
  final rarity = frequencyFactor(postsPerWeek) / frequencyFactor(usualPostsPerWeek);
  if (rarity > (taste?.lift ?? _noticeableLift)) return 'posts less than most';
  if (taste != null) return _liked(taste.term, closest);
  return age < _newFor ? "because it's new" : null;
}

/// The part of [prediction] that raises it most, and what it multiplies it
/// by, if that is worth a reason.
({Term term, double lift})? _strongestLift(Prediction prediction) {
  // As low as a claim takes a value to be (Ranking.homeCandidates).
  double value(double predicted) => predicted.clamp(lowestClaimedValue, 1.0);
  ({Term term, double lift})? strongest;
  for (final MapEntry(key: term, value: part) in prediction.terms.entries) {
    // Having the whole post in the feed is no reason anyone would give.
    if (term == Term.excerpt || part < _noticeable) continue;
    final lift = value(prediction.mean) / value(prediction.mean - part);
    if (lift > (strongest?.lift ?? 1)) strongest = (term: term, lift: lift);
  }
  return strongest;
}

String _liked(Term term, Neighbour? closest) => switch ((term, closest)) {
  (Term.similar, Neighbour(source: ValueSource.read)) => 'like a post you read',
  (Term.similar, Neighbour(source: ValueSource.rated, :final stars?)) when stars >= _highStars =>
    'like a post you rated ${starsText(stars)}★',
  _ => _likedFor(term),
};
