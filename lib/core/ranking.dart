/// The ranker put to use (PLAN.md §5): one fit of everything learned from
/// what you do, and what the pages ask of it: Home's order, with the posts
/// from Quiet blogs good enough to show anyway, and the blog pages' notes.
library;

import 'dart:math' as math;

import 'features.dart';
import 'home.dart';
import 'ranker.dart';
import 'read_time.dart';
import 'store.dart';
import 'value.dart';

/// A post from a Quiet blog comes through to Home if it is predicted at least
/// this many stars.
const quietBar = 4.0;

class Ranking {
  Ranking(this.ranker, this.homeTau, this.report, this.predictions);

  final Ranker ranker;

  /// How fast a post's claim on Home's order fades with age.
  final Duration homeTau;

  /// How the fit went, for the fits table.
  final Map<String, Object?> report;

  /// Predictions made so far, by post id.
  final Map<int, Prediction> predictions;

  /// Fits everything on [history] about [posts] (every post), and predicts
  /// [candidates] (ids of posts pages are about to ask about). Null until
  /// there is enough data.
  static Ranking? fit({
    required List<PostHistory> history,
    required List<PostFacts> posts,
    required ReadTimeModel readTime,
    required Iterable<int> candidates,
    required DateTime now,
  }) {
    final behaviour = BehaviourModel.fit(history, readTime);
    final examination = Examination.fit(history);
    final values = latentValues(history, behaviour, examination, readTime, now: now);
    final fitted = Ranker.fit(values, posts, now: now);
    if (fitted == null) return null;
    final facts = {for (final post in posts) post.id: post};
    final predictions = <int, Prediction>{};
    Prediction predict(int id) =>
        predictions.putIfAbsent(id, () => fitted.ranker.predict(facts[id]!));

    final homeTau = _chooseHomeTau(history, facts, predict);
    for (final id in candidates) {
      if (facts.containsKey(id)) predict(id);
    }
    return Ranking(fitted.ranker, homeTau.tau, {
      ...fitted.report,
      'behaviour': behaviour.toJson(),
      'examination': examination.toJson(),
      'homeTauDays': homeTau.tau.inHours / 24,
      'homeTauScore': homeTau.score,
    }, predictions);
  }

  Prediction predict(PostFacts post) =>
      predictions.putIfAbsent(post.id, () => ranker.predict(post));

  /// A post's claim on Home's order: its predicted value, fading with age.
  static double _claim(double value, Duration age, Duration tau) =>
      value.clamp(0.01, 1.0) * math.exp(-math.max(0, age.inMinutes) / tau.inMinutes);

  /// τ_home before enough showings say otherwise.
  static const _usualHomeTau = Duration(days: 7);

  /// Showings needed of posts you picked, and of posts you did not, before
  /// τ_home is chosen from them.
  static const _minimumShowings = 20;

  /// How much better than the usual τ_home another must do to be used: less
  /// is within what chance does to a few dozen showings.
  static const _clearlyBetter = 0.02;

  /// The most recent showings τ_home is chosen from.
  static const _recentShowings = 3000;

  /// τ_home, from a short grid: the value under which the posts you picked
  /// from Home had the strongest claim when they were shown, against those
  /// you passed over (area under the curve, over the most recent showings).
  static ({Duration tau, double? score}) _chooseHomeTau(
    List<PostHistory> history,
    Map<int, PostFacts> facts,
    Prediction Function(int) predict,
  ) {
    final shown = [
      for (final post in history)
        if (facts.containsKey(post.postId))
          for (final showing in post.showings)
            (
              post: post.postId,
              at: showing.at,
              age: showing.at.difference(post.published),
              picked: showing.picked,
            ),
    ]..sort((a, b) => b.at.compareTo(a.at));
    final recent = shown.take(_recentShowings);
    final picked = [
      for (final s in recent)
        if (s.picked) (value: predict(s.post).mean, age: s.age),
    ];
    final passed = [
      for (final s in recent)
        if (!s.picked) (value: predict(s.post).mean, age: s.age),
    ];
    if (picked.length < _minimumShowings || passed.length < _minimumShowings) {
      return (tau: _usualHomeTau, score: null);
    }
    double scoreOf(Duration tau) => areaUnderCurve(
      [for (final s in picked) _claim(s.value, s.age, tau)],
      [for (final s in passed) _claim(s.value, s.age, tau)],
    );
    final usual = scoreOf(_usualHomeTau);
    var best = (tau: _usualHomeTau, score: usual);
    for (final days in const [1, 3, 14, 30, 90]) {
      final tau = Duration(days: days);
      final score = scoreOf(tau);
      if (score > usual + _clearlyBetter && score > best.score) best = (tau: tau, score: score);
    }
    return best;
  }

  /// Home's candidates: each of [posts] (unread) with its claim under one
  /// draw from the posterior, so posts the ranker is unsure of get their
  /// turn rather than the same ones leading every time (Thompson sampling),
  /// faded by its age in [ages]. A post can come through from a Quiet blog
  /// if its expected value, not the draw, reaches [quietBar].
  List<HomeCandidate> homeCandidates(
    List<PostFacts> posts,
    Map<int, Duration> ages,
    math.Random random,
  ) {
    final weights = ranker.sampleWeights(random);
    final bar = starsToValue(quietBar);
    return [
      for (final post in posts)
        HomeCandidate(
          id: post.id,
          blogId: post.blogId,
          claim: _claim(ranker.scoreWith(weights, post), ages[post.id] ?? Duration.zero, homeTau),
          passesQuietBar: predict(post).mean >= bar,
        ),
    ];
  }
}
