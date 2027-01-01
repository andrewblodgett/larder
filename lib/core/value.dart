/// How much you liked each post, estimated from what you did with it
/// (PLAN.md §5, "one latent value per post").
///
/// Each post has an unobserved value v between 0 and 1. A rating measures it
/// almost exactly. Reading measures it roughly, through ẽ = a + w·(c, u, ℓ):
/// how far you got (c), how long you spent against how long it should take
/// (u), and how soon you picked it after you first saw it (ℓ). The weights are
/// learned from posts you both read and rated, and how far off ẽ is on posts
/// left out of the fit (σ_ẽ) says how much reading alone is worth. A post you
/// saw on Home and never opened counts as a weak 0, weaker the less likely you
/// were to have looked at its row. One you turned down there counts as a much
/// surer 0, unless you read or rate it after all.
///
/// Some of what you do says nothing about your taste, and is kept out:
///
///  * a [glance]: a misclick, or a tab passed on the way to another;
///  * scrolling faster than anyone reads ([fastestReading]), such as jumping to
///    the end: only what there was time to read counts as got through;
///  * what you have not done *yet* ([settlesAfter]): a post seen an hour ago
///    has not been passed over, nor one half read this morning abandoned;
///  * posts put aside for later, in a tab behind or saved.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'linear_algebra.dart';
import 'read_time.dart';
import 'store.dart';

/// A rating's only noise is rounding to half stars: uniform, 0.5 / 4.5 wide
/// on the 0 to 1 scale, so its variance is width² / 12.
const ratingVariance = (0.5 / 4.5) * (0.5 / 4.5) / 12;

/// Rated posts needed before reading's weights are fitted rather than taken
/// from [BehaviourModel.prior].
const minimumRatedForFit = 10;

/// Less active reading than this is a glance, which says nothing either way.
const glance = Duration(seconds: 5);

/// How many times faster than its estimate a post can still be being read
/// rather than scrolled past.
const fastestReading = 3.0;

/// How long a post must be left alone before leaving it counts against it.
const settlesAfter = Duration(days: 1);

/// The shortest a post is taken to need, when judging the time you gave it:
/// a two-line post or a comic is "read" within seconds, whatever you thought.
const _shortestReading = Duration(seconds: 30);

/// How unsure not opening a post leaves its value, if you surely looked at its
/// row: as unsure as reading does before any ratings, since people leave good
/// posts too, for want of time. It does not shrink as ratings show what your
/// reading means: they say nothing about posts you did not open.
const skipVariance = 0.125;

/// How unsure turning a post down on Home leaves its value: to within half a
/// star. That is ten times as sure as passing it over, which may have been for
/// want of time, but less sure than a rating, as you have not read it.
const turnedDownVariance = (0.5 / 4.5) * (0.5 / 4.5);

/// Stars to the 0 to 1 scale: half a star is 0, five stars is 1.
double starsToValue(double stars) => (stars - 0.5) / 4.5;

/// The 0 to 1 scale back to stars, rounded to the nearest half.
double valueToStars(double value) => ((value.clamp(0.0, 1.0) * 4.5 + 0.5) * 2).round() / 2;

/// What reading says about a post: completion, dwell and eagerness, each 0 to 1.
class Behaviour {
  const Behaviour(this.completion, this.dwell, this.eagerness);

  /// c: how much of it you got through, as far as you had time to.
  final double completion;

  /// u: active time over the read time estimate, capped at 1.5 and scaled to 1.
  final double dwell;

  /// ℓ = exp(−Δ/τ), Δ the time from your first seeing it on Home to your
  /// picking it (or from Larder first having it, for one never seen there).
  final double eagerness;

  static Behaviour of(PostHistory post, ReadTimeModel readTime, Duration tau) {
    final estimate = readTime.estimate(words: post.words, counts: post.counts, blogId: post.blogId);
    final expected = math.max(estimate.inMilliseconds, _shortestReading.inMilliseconds);
    final ratio = post.activeTime.inMilliseconds / expected;
    final completion = math.min(post.depth.clamp(0.0, 1.0), ratio * fastestReading);
    final from = post.showings.firstOrNull?.at ?? post.firstSeen;
    final wait = post.firstPicked!.difference(from);
    final waitInTaus = math.max(0, wait.inMinutes) / tau.inMinutes;
    return Behaviour(completion, math.min(ratio, 1.5) / 1.5, math.exp(-waitInTaus));
  }

  Vector get row => [1, completion, dwell, eagerness];
}

/// ẽ = a + w_c·c + w_u·u + w_ℓ·ℓ, and how far it is from your ratings.
class BehaviourModel {
  const BehaviourModel({
    required this.weights,
    required this.tau,
    required this.variance,
    required this.rated,
  });

  /// Before enough ratings: only completion counts, and a post read to the end
  /// was fine (3 stars), not loved; that takes your rating. Time spent and
  /// eagerness say how well a post held your attention, which is not how glad
  /// you were to have read it, so they start at nothing and count only as far
  /// as your ratings come to bear them out. The variance says reading alone
  /// places a post to within about a star and a half either way.
  static const prior = BehaviourModel(
    weights: [0, 0.55, 0, 0],
    tau: Duration(days: 3),
    variance: 0.125,
    rated: 0,
  );

  /// (a, w_c, w_u, w_ℓ).
  final List<double> weights;

  /// The eagerness time scale.
  final Duration tau;

  /// σ_ẽ²: the mean squared leave-one-out error predicting ratings, averaged
  /// with [prior]'s as if that were [minimumRatedForFit] ratings more. A few
  /// ratings, mostly of posts you liked and finished, agree with each other
  /// far better than reading in general agrees with taste.
  final double variance;

  /// How many rated posts it was fitted on (0 for the prior).
  final int rated;

  double estimate(Behaviour b) => dot(weights, b.row).clamp(0.0, 1.0);

  /// Ridge regression of ratings on reading, pulled toward the prior's
  /// weights; τ and the pull λ are picked from short grids by leave-one-out
  /// error. Too few ratings: the prior.
  static BehaviourModel fit(List<PostHistory> history, ReadTimeModel readTime) {
    final rated = [
      for (final post in history)
        if (post.stars != null && post.firstOpen != null && post.activeTime >= glance) post,
    ];
    if (rated.length < minimumRatedForFit) return prior;
    final targets = [for (final post in rated) starsToValue(post.stars!)];
    BehaviourModel? best;
    for (final days in _tauGridDays) {
      final tau = Duration(minutes: (days * 24 * 60).round());
      final rows = [for (final post in rated) Behaviour.of(post, readTime, tau).row];
      for (final lambda in _lambdaGrid) {
        final candidate = _ridge(rows, targets, lambda, tau);
        if (candidate != null && (best == null || candidate.variance < best.variance)) {
          best = candidate;
        }
      }
    }
    return best ?? prior;
  }

  static const _tauGridDays = [0.25, 1.0, 3.0, 7.0, 21.0];
  static const _lambdaGrid = [0.5, 2.0, 8.0, 32.0];

  static BehaviourModel? _ridge(
    List<Vector> rows,
    List<double> targets,
    double lambda,
    Duration tau,
  ) {
    const size = 4;
    final a = zeros(size);
    final b = List<double>.filled(size, 0);
    // Fit the departure from the prior, so λ pulls toward its weights.
    final offsets = [
      for (var i = 0; i < rows.length; i++) targets[i] - dot(prior.weights, rows[i]),
    ];
    for (var i = 0; i < rows.length; i++) {
      for (var j = 0; j < size; j++) {
        b[j] += rows[i][j] * offsets[i];
        for (var k = 0; k < size; k++) {
          a[j][k] += rows[i][j] * rows[i][k];
        }
      }
    }
    for (var j = 0; j < size; j++) {
      a[j][j] += lambda;
    }
    final Cholesky factor;
    try {
      factor = Cholesky(a);
    } on ArgumentError {
      return null;
    }
    final change = factor.solve(b);
    var squared = 0.0;
    for (var i = 0; i < rows.length; i++) {
      final residual = offsets[i] - dot(change, rows[i]);
      final leverage = factor.inverseQuadratic(rows[i]);
      final leftOut = residual / (1 - leverage);
      squared += leftOut * leftOut;
    }
    return BehaviourModel(
      weights: [for (var j = 0; j < size; j++) prior.weights[j] + change[j]],
      tau: tau,
      variance:
          (squared + minimumRatedForFit * prior.variance) / (rows.length + minimumRatedForFit),
      rated: rows.length,
    );
  }

  Map<String, Object?> toJson() => {
    'weights': weights,
    'tauMinutes': tau.inMinutes,
    'variance': variance,
    'rated': rated,
  };

  factory BehaviourModel.fromJson(Map<String, Object?> json) => BehaviourModel(
    weights: [for (final w in json['weights'] as List) (w as num).toDouble()],
    tau: Duration(minutes: json['tauMinutes'] as int),
    variance: (json['variance'] as num).toDouble(),
    rated: json['rated'] as int,
  );

  @override
  String toString() => jsonEncode(toJson());
}

/// How likely you were to look at a row on Home, by its place: the
/// click-through rate at that place relative to the top row's, pooled over
/// every visit (a position-bias model: what is lower down is opened less
/// because it is looked at less). A post shown on five visits and picked on the
/// fifth was picked once, not five times. Places are pooled into widening bands, and
/// each band's rate is pulled toward the overall rate when it has few rows.
class Examination {
  const Examination(this._byBand);

  /// Equal at every place: what it is before any impressions.
  static const even = Examination([1, 1, 1, 1, 1, 1, 1, 1]);

  /// The first place of each band.
  static const _bandStarts = [0, 1, 2, 3, 5, 8, 13, 21];

  /// Impressions' worth of pull toward the overall rate.
  static const _pull = 10.0;

  final List<double> _byBand;

  double at(int place) {
    var band = 0;
    while (band + 1 < _bandStarts.length && place >= _bandStarts[band + 1]) {
      band++;
    }
    return _byBand[band];
  }

  /// The chance you looked at a row at least once, shown in each of [places].
  double chanceLooked(Iterable<int> places) =>
      1 - places.fold(1.0, (missed, place) => missed * (1 - at(place)));

  static Examination fit(List<PostHistory> history) {
    final shown = List<double>.filled(_bandStarts.length, 0);
    final opened = List<double>.filled(_bandStarts.length, 0);
    for (final post in history) {
      for (final showing in post.showings) {
        final band = _bandStarts.lastIndexWhere((start) => showing.place >= start);
        shown[band]++;
        if (showing.picked) opened[band]++;
      }
    }
    final allShown = shown.fold(0.0, (a, b) => a + b);
    final allOpened = opened.fold(0.0, (a, b) => a + b);
    if (allShown == 0 || allOpened == 0) return even;
    final overall = allOpened / allShown;
    final rates = [
      for (var b = 0; b < shown.length; b++) (opened[b] + _pull * overall) / (shown[b] + _pull),
    ];
    // Relative to the top, at most 1, and never rising further down.
    final relative = <double>[];
    for (final rate in rates) {
      final r = math.min(1.0, rate / rates.first);
      relative.add(relative.isEmpty ? r : math.min(r, relative.last));
    }
    return Examination(relative);
  }

  List<double> toJson() => _byBand;
}

/// One post's estimated value, with its variance.
class LatentValue {
  const LatentValue({
    required this.postId,
    required this.blogId,
    required this.value,
    required this.variance,
    required this.source,
  });

  final int postId;
  final int blogId;
  final double value;
  final double variance;

  /// What the estimate rests on, for reasons.
  final ValueSource source;
}

enum ValueSource {
  rated,
  read,
  turnedDown,
  skipped;

  /// Whether you gave the post more than a look at its title.
  bool get isPicked => this == rated || this == read;
}

/// v̂ and Var(v̂) for every post there is evidence about at [now]: the
/// inverse-variance weighted average of a rating and of what reading says; for
/// a post turned down, 0 with variance [turnedDownVariance]; for one seen and
/// never opened, 0 with variance [skipVariance] over the chance
/// you looked at it.
List<LatentValue> latentValues(
  List<PostHistory> history,
  BehaviourModel behaviour,
  Examination examination,
  ReadTimeModel readTime, {
  required DateTime now,
}) => [
  for (final post in history)
    ?_rated(post, behaviour, readTime) ??
        _read(post, behaviour, readTime, now) ??
        _turnedDown(post) ??
        _skipped(post, examination, now),
];

LatentValue? _rated(PostHistory post, BehaviourModel behaviour, ReadTimeModel readTime) {
  final stars = post.stars;
  if (stars == null) return null;
  final rating = starsToValue(stars);
  if (post.firstOpen == null || post.activeTime < glance) {
    return _value(post, rating, ratingVariance, ValueSource.rated);
  }
  final reading = behaviour.estimate(Behaviour.of(post, readTime, behaviour.tau));
  final precision = 1 / ratingVariance + 1 / behaviour.variance;
  final mean = (rating / ratingVariance + reading / behaviour.variance) / precision;
  return _value(post, mean, 1 / precision, ValueSource.rated);
}

/// What reading [post] says; null if it was never opened, only glanced at, or
/// may yet be read on.
LatentValue? _read(
  PostHistory post,
  BehaviourModel behaviour,
  ReadTimeModel readTime,
  DateTime now,
) {
  final opened = post.firstOpen;
  if (opened == null || post.activeTime < glance) return null;
  final finished = post.depth >= readTimeThrough;
  final settled = !post.saved && _hasSettled(post.lastReading ?? opened, now);
  if (!finished && !settled) return null;
  final reading = behaviour.estimate(Behaviour.of(post, readTime, behaviour.tau));
  return _value(post, reading, behaviour.variance, ValueSource.read);
}

LatentValue? _turnedDown(PostHistory post) =>
    post.turnedDown ? _value(post, 0, turnedDownVariance, ValueSource.turnedDown) : null;

/// What not opening [post] says; null if you did pick it, it was never on
/// screen, or you may yet open it.
LatentValue? _skipped(PostHistory post, Examination examination, DateTime now) {
  if (post.firstPicked != null || post.saved || post.impressions.isEmpty) return null;
  if (!_hasSettled(post.impressions.first.at, now)) return null;
  final looked = examination.chanceLooked([for (final shown in post.impressions) shown.place]);
  return looked > 0 ? _value(post, 0, skipVariance / looked, ValueSource.skipped) : null;
}

/// On how many days you had passed [post] over by [now]: for each day its row
/// was shown on Home, the chance you looked at it. Days rather than showings,
/// so checking Home every hour does not count as eight refusals by evening.
/// None for a post you had picked or that is saved, and a showing counts only
/// once it has settled ([settlesAfter]).
double daysPassedOver(PostHistory post, Examination examination, DateTime now) {
  final pickedAt = post.firstPicked;
  final picked = pickedAt != null && !pickedAt.isAfter(now);
  if (picked || post.saved) return 0;
  final placesByDay = <int, List<int>>{};
  for (final shown in post.impressions) {
    if (!_hasSettled(shown.at, now)) continue;
    final day = shown.at.difference(post.impressions.first.at).inDays;
    (placesByDay[day] ??= []).add(shown.place);
  }
  return placesByDay.values.fold(0, (days, places) => days + examination.chanceLooked(places));
}

bool _hasSettled(DateTime since, DateTime now) => now.difference(since) >= settlesAfter;

LatentValue _value(PostHistory post, double value, double variance, ValueSource source) =>
    LatentValue(
      postId: post.postId,
      blogId: post.blogId,
      value: value,
      variance: variance,
      source: source,
    );
