/// How much you liked each post, estimated from what you did with it
/// (PLAN.md §5, "one latent value per post").
///
/// Each post has an unobserved value v between 0 and 1. A rating measures it
/// almost exactly. Reading measures it roughly, through ẽ = a + w·(c, u, ℓ):
/// how far you got (c), how long you spent against how long it should take
/// (u), and how soon you opened it after it arrived (ℓ). The weights are
/// learned from posts you both read and rated, and how far off ẽ is on posts
/// left out of the fit (σ_ẽ) says how much reading alone is worth. A post you
/// saw on Home and never opened counts as a weak 0, weaker the less likely you
/// were to have looked at its row.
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

/// Stars to the 0 to 1 scale: half a star is 0, five stars is 1.
double starsToValue(double stars) => (stars - 0.5) / 4.5;

/// The 0 to 1 scale back to stars, rounded to the nearest half.
double valueToStars(double value) => ((value.clamp(0.0, 1.0) * 4.5 + 0.5) * 2).round() / 2;

/// What reading says about a post: completion, dwell and eagerness, each 0 to 1.
class Behaviour {
  const Behaviour(this.completion, this.dwell, this.eagerness);

  /// c: the farthest you got through it.
  final double completion;

  /// u: active time over the read time estimate, capped at 1.5 and scaled to 1.
  final double dwell;

  /// ℓ = exp(−Δ/τ), Δ the time from Larder first seeing it to your opening it.
  final double eagerness;

  static Behaviour of(PostHistory post, ReadTimeModel readTime, Duration tau) {
    final expected = readTime.estimate(words: post.words, counts: post.counts, blogId: post.blogId);
    final ratio = expected.inMilliseconds <= 0
        ? 0.0
        : post.activeTime.inMilliseconds / expected.inMilliseconds;
    final wait = post.firstOpen!.difference(post.firstSeen);
    final waitInTaus = math.max(0, wait.inMinutes) / tau.inMinutes;
    return Behaviour(post.depth.clamp(0.0, 1.0), math.min(ratio, 1.5) / 1.5, math.exp(-waitInTaus));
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

  /// Before enough ratings: completion counts most, then time spent, then
  /// eagerness. σ_ẽ = 0.25 says reading alone places a post to within about a
  /// star either way.
  static const prior = BehaviourModel(
    weights: [0, 0.45, 0.35, 0.20],
    tau: Duration(days: 3),
    variance: 0.25 * 0.25,
    rated: 0,
  );

  /// (a, w_c, w_u, w_ℓ).
  final List<double> weights;

  /// The eagerness time scale.
  final Duration tau;

  /// σ_ẽ²: the mean squared leave-one-out error predicting ratings.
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
        if (post.stars != null && post.firstOpen != null) post,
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
      variance: squared / rows.length,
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
/// because it is looked at less). Places are pooled into widening bands, and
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

  static Examination fit(List<PostHistory> history) {
    final shown = List<double>.filled(_bandStarts.length, 0);
    final opened = List<double>.filled(_bandStarts.length, 0);
    for (final post in history) {
      for (final impression in post.impressions) {
        final band = _bandStarts.lastIndexWhere((start) => impression.place >= start);
        shown[band]++;
        final open = post.firstOpen;
        if (open != null && !open.isBefore(impression.at)) opened[band]++;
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

enum ValueSource { rated, read, skipped }

/// v̂ and Var(v̂) for every post there is evidence about: the inverse-variance
/// weighted average of a rating and of what reading says; for a post seen and
/// never opened, 0 with variance σ_ẽ² over the chance you looked at it.
List<LatentValue> latentValues(
  List<PostHistory> history,
  BehaviourModel behaviour,
  Examination examination,
  ReadTimeModel readTime,
) {
  final values = <LatentValue>[];
  for (final post in history) {
    final stars = post.stars;
    if (post.firstOpen != null) {
      final reading = behaviour.estimate(Behaviour.of(post, readTime, behaviour.tau));
      if (stars == null) {
        values.add(_value(post, reading, behaviour.variance, ValueSource.read));
      } else {
        final precision = 1 / ratingVariance + 1 / behaviour.variance;
        final mean =
            (starsToValue(stars) / ratingVariance + reading / behaviour.variance) / precision;
        values.add(_value(post, mean, 1 / precision, ValueSource.rated));
      }
    } else if (stars != null) {
      values.add(_value(post, starsToValue(stars), ratingVariance, ValueSource.rated));
    } else if (post.impressions.isNotEmpty) {
      // The chance you looked at least once, over every time it was shown.
      var missed = 1.0;
      for (final impression in post.impressions) {
        missed *= 1 - examination.at(impression.place);
      }
      final looked = 1 - missed;
      if (looked > 0) {
        values.add(_value(post, 0, behaviour.variance / looked, ValueSource.skipped));
      }
    }
  }
  return values;
}

LatentValue _value(PostHistory post, double value, double variance, ValueSource source) =>
    LatentValue(
      postId: post.postId,
      blogId: post.blogId,
      value: value,
      variance: variance,
      source: source,
    );
