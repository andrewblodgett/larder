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

/// How much of its claim on Home's order a post keeps for each day you passed
/// it over there. Once costs about as much as being two and a half days older,
/// as you may only have been short of time; after a week of it, a twelfth is
/// left. 1 would leave ignored posts where they are.
const keptPerDayPassedOver = 0.7;

/// A post the ranker expects even less of claims as if it expected this, so
/// that its age still tells it from others.
const lowestClaimedValue = 0.01;

/// How much less a post claims for its blog posting often (see
/// [frequencyFactor]). With ¼, a monthly blog's keep
/// 95%, a daily one's 59%, and those of a news site with 50 a day 23%. 0 would
/// treat every blog alike.
const frequencyPower = 0.25;

/// What the claims of a blog with [postsPerWeek] are multiplied by.
double frequencyFactor(double postsPerWeek) =>
    math.pow(1 + postsPerWeek, -frequencyPower).toDouble();

/// A post you opened counts as liked from this value: fine or better, as one
/// you read to the end is without a rating (see BehaviourModel.prior).
const _likedFrom = 0.5;

class Ranking {
  Ranking(
    this.ranker,
    this.examination,
    this.homeTau,
    this.report,
    this.predictions, {
    required this.liked,
  });

  final Ranker ranker;

  /// How much you liked each post you opened and liked, by post id.
  final Map<int, double> liked;

  /// How likely you are to look at each place on Home.
  final Examination examination;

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

    final homeTau = _chooseHomeTau(history, facts, examination, predict);
    for (final id in candidates) {
      if (facts.containsKey(id)) predict(id);
    }
    return Ranking(
      fitted.ranker,
      examination,
      homeTau.tau,
      {
        ...fitted.report,
        'behaviour': behaviour.toJson(),
        'examination': examination.toJson(),
        'homeTauDays': homeTau.tau.inHours / 24,
        'homeTauScore': homeTau.score,
      },
      predictions,
      liked: {
        for (final value in values)
          if (value.source.isPicked && value.value >= _likedFrom) value.postId: value.value,
      },
    );
  }

  Prediction predict(PostFacts post) =>
      predictions.putIfAbsent(post.id, () => ranker.predict(post));

  /// A post's claim on Home's order among its blog's: its predicted value,
  /// fading with age and with each day you passed it over.
  static double _claim(double value, Duration age, double passedOver, Duration tau) =>
      value.clamp(lowestClaimedValue, 1.0) *
      math.exp(-math.max(0, age.inMinutes) / tau.inMinutes) *
      math.pow(keptPerDayPassedOver, passedOver);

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
    Examination examination,
    Prediction Function(int) predict,
  ) {
    final shown = [
      for (final post in history)
        if (facts.containsKey(post.postId))
          for (final showing in post.showings)
            (
              post: post,
              at: showing.at,
              age: showing.at.difference(post.published),
              picked: showing.picked,
            ),
    ]..sort((a, b) => b.at.compareTo(a.at));
    final recent = [
      for (final s in shown.take(_recentShowings))
        (
          value: predict(s.post.postId).mean,
          age: s.age,
          passedOver: daysPassedOver(s.post, examination, s.at),
          picked: s.picked,
        ),
    ];
    final picked = recent.where((s) => s.picked).toList();
    final passed = recent.where((s) => !s.picked).toList();
    if (picked.length < _minimumShowings || passed.length < _minimumShowings) {
      return (tau: _usualHomeTau, score: null);
    }
    double scoreOf(Duration tau) => areaUnderCurve(
      [for (final s in picked) _claim(s.value, s.age, s.passedOver, tau)],
      [for (final s in passed) _claim(s.value, s.age, s.passedOver, tau)],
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

  /// Home's candidates: each of [posts] (unread) with its claim, its expected
  /// value faded by its age in [ages] and by the days you passed it over, as
  /// its entry in [histories] tells (none for a post never shown), and lower
  /// the more its blog posts, as [postsPerWeek] has it by blog id. Its drawn
  /// claim is the same under one draw from the posterior, so that posts the
  /// ranker is unsure of get tried (Thompson sampling). A post can come
  /// through from a Quiet blog if its expected value reaches [quietBar].
  List<HomeCandidate> homeCandidates(
    List<PostFacts> posts,
    Map<int, Duration> ages,
    Map<int, PostHistory> histories,
    Map<int, double> postsPerWeek,
    math.Random random, {
    required DateTime now,
  }) {
    final weights = ranker.sampleWeights(random);
    final bar = starsToValue(quietBar);
    double passedOver(int id) => switch (histories[id]) {
      final history? => daysPassedOver(history, examination, now),
      null => 0,
    };
    HomeCandidate candidate(PostFacts post) {
      final expected = predict(post).mean;
      final age = ages[post.id] ?? Duration.zero;
      final frequency = frequencyFactor(postsPerWeek[post.blogId] ?? 0);
      double claimOf(double value) => frequency * _claim(value, age, passedOver(post.id), homeTau);
      return HomeCandidate(
        id: post.id,
        blogId: post.blogId,
        claim: claimOf(expected),
        drawnClaim: claimOf(ranker.scoreWith(weights, post)),
        passesQuietBar: expected >= bar,
      );
    }

    return posts.map(candidate).toList();
  }
}
