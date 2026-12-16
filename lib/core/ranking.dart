/// The ranker put to use (PLAN.md §5): one fit of everything learned from
/// what you do, and what the pages ask of it. Home's blog scores, the posts
/// from Quiet blogs good enough to show anyway, and Picks.
library;

import 'dart:math' as math;

import 'features.dart';
import 'ranker.dart';
import 'read_time.dart';
import 'store.dart';
import 'value.dart';

/// A post from a Quiet blog comes through to Home if it is predicted at least
/// this many stars.
const quietBar = 4.0;

/// How many posts Picks shows, and at most how many from one blog.
const picksCount = 12, picksPerBlog = 2;

/// How far back Picks looks for unread posts.
const picksSpan = Duration(days: 30);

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
  double claim(Prediction prediction, Duration age) => _claim(prediction.mean, age, homeTau);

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

  /// Each blog's score for Home: the strongest claim among its unread
  /// [latest] posts, so a blog rises with one good new post, not by posting a
  /// lot. A blog with nothing unread scores 0.
  Map<int, double> blogScores(
    Map<int, List<Post>> latest,
    Map<int, PostFacts> facts, {
    required DateTime now,
  }) => {
    for (final MapEntry(key: blog, value: posts) in latest.entries)
      blog: posts
          .where((post) => !post.read && facts.containsKey(post.id))
          .map((post) => claim(predict(facts[post.id]!), now.difference(post.published)))
          .fold(0.0, math.max),
  };

  /// Unread posts from Quiet blogs predicted at least [quietBar] stars.
  Set<int> throughQuiet(List<Blog> blogs, Map<int, List<Post>> latest, Map<int, PostFacts> facts) {
    final bar = starsToValue(quietBar);
    return {
      for (final blog in blogs)
        if (blog.level == Level.quiet)
          for (final post in latest[blog.id] ?? const <Post>[])
            if (!post.read && facts[post.id] != null && predict(facts[post.id]!).mean >= bar)
              post.id,
    };
  }

  /// Picks: the best unread posts of [candidates] under one draw from the
  /// posterior, so posts the ranker is unsure of get their turn (Thompson
  /// sampling), at most [picksPerBlog] from a blog. Only posts drawn above
  /// an average post: with few candidates Picks is short rather than padded
  /// with posts you would pass over.
  List<int> picks(List<PostFacts> candidates, math.Random random) {
    final weights = ranker.sampleWeights(random);
    final scored = [
      for (final post in candidates)
        if (ranker.scoreWith(weights, post) case final score when score > ranker.average)
          (post: post, score: score),
    ]..sort((a, b) => b.score.compareTo(a.score));
    final perBlog = <int, int>{};
    final picked = <int>[];
    for (final (:post, score: _) in scored) {
      if (picked.length == picksCount) break;
      final count = perBlog[post.blogId] ?? 0;
      if (count == picksPerBlog) continue;
      perBlog[post.blogId] = count + 1;
      picked.add(post.id);
    }
    return picked;
  }
}
