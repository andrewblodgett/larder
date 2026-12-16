/// Why the ranker expects what it does of a post, in plain words, for the
/// blog page (PLAN.md §5, "Reasons"): for a post it expects you to like (3
/// stars or more), the part of the prediction that raises it most; for one it
/// expects you not to (2 or less), the part that lowers it most. In between,
/// or when no part stands out, only the stars.
///
/// The direction follows the stars shown, not the average post: an average
/// post is low on the star scale (every post passed over counts as half a
/// star), so a 1½★ post can be above average, and "you read this blog more
/// than most" under 1½★ would read as a contradiction.
library;

import 'ranker.dart';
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
    Term.similar || Term.topic => up ? 'on topics you read' : 'on topics you pass over',
    Term.blog => up ? 'you read this blog more than most' : 'you read this blog less than most',
    Term.length => up ? 'a length you read' : 'a length you tend to leave',
    Term.excerpt => 'only an excerpt in the feed',
    Term.series => up ? 'a series you read' : 'one of a series',
  };
}

String _like(Neighbour closest) {
  final how = switch (closest.source) {
    ValueSource.rated => 'you rated ${starsText(closest.stars!)}★',
    ValueSource.read => 'you read',
    ValueSource.skipped => 'you didn\'t open',
  };
  return 'like “${closest.title}”, which $how';
}
