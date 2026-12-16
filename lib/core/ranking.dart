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
    final values = latentValues(history, behaviour, examination, readTime);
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

  /// τ_home, from a short grid: the value under which the posts you opened
  /// from Home had the strongest claim when they were shown, against those
  /// you passed over (area under the curve, over the most recent showings).
  static ({Duration tau, double? score}) _chooseHomeTau(
    List<PostHistory> history,
    Map<int, PostFacts> facts,
    Prediction Function(int) predict,
  ) {
    final shown = <({int post, Duration age, bool opened})>[];
    for (final post in history) {
      if (!facts.containsKey(post.postId)) continue;
      for (final impression in post.impressions) {
        final open = post.firstOpen;
        shown.add((
          post: post.postId,
          age: impression.at.difference(post.published),
          opened: open != null && !open.isBefore(impression.at),
        ));
      }
    }
    const fallback = Duration(days: 7);
    final opened = shown.where((s) => s.opened).length;
    if (opened < 5 || shown.length - opened < 5) return (tau: fallback, score: null);
    final recent = shown.length > 3000 ? shown.sublist(shown.length - 3000) : shown;
    ({Duration tau, double? score}) best = (tau: fallback, score: null);
    for (final days in const [1, 3, 7, 14, 30, 90]) {
      final tau = Duration(days: days);
      double claimOf(({int post, Duration age, bool opened}) s) =>
          _claim(predict(s.post).mean, s.age, tau);
      final score = areaUnderCurve(
        [
          for (final s in recent)
            if (s.opened) claimOf(s),
        ],
        [
          for (final s in recent)
            if (!s.opened) claimOf(s),
        ],
      );
      if (best.score == null || score > best.score!) best = (tau: tau, score: score);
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
