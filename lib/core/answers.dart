/// What your answers to suggested blogs say about the next ones (PLAN.md §5,
/// "Suggesting blogs").
///
/// A blog's claim ([claimOf]) is taken as the odds that you subscribe to it,
/// and your answers correct those odds: it is logistic regression, with
/// log(claim) as what it believes before any answer. Each answer is a surprise
/// of some size, the gap between what you did (1 subscribed, 0 not) and the
/// chance it had given you of doing so, and moves the log-odds of every other
/// blog by
///
///     surprise · k(that blog, the one you answered).
///
/// k, how much one blog's answer says about another's ([_kinship]), has a part
/// for each thing there is to learn: how often you say yes at all, how much
/// each factor of the claim really matters to you, and which topics you want
/// more blogs on. With no answers, the order is the claims'.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'linear_algebra.dart';
import 'ranking.dart';

/// What is known of a suggested blog before you answer.
class BlogSigns {
  const BlogSigns({
    required this.expected,
    required this.postsPerWeek,
    required this.support,
    this.topic,
  });

  /// What the ranker expects you to think of its best posts, 0 to 1.
  final double expected;
  final double postsPerWeek;

  /// How much your blogs vouch for it: how much you liked the posts that link
  /// to it, one from each blog, added up.
  final double support;

  /// What it is about: the mean of its newest posts' vectors, if they have any.
  final Float32List? topic;
}

/// What you said to a suggested blog.
typedef Answer = ({BlogSigns blog, bool subscribed});

/// How strongly to suggest [blog], before any answers: what the ranker expects
/// of its posts, less for posting often as on Home, times how far to trust that
/// it is any good. The trust is 1 − ½^support: half with one link from a post
/// you loved, three quarters with two, and so on toward 1.
double claimOf(BlogSigns blog) => _factors(blog).reduce((a, b) => a * b);

List<double> _factors(BlogSigns blog) => [
  // Never 0, as on Home, so that the rest still decides.
  math.max(lowestClaimedValue, blog.expected),
  frequencyFactor(blog.postsPerWeek),
  1 - math.pow(0.5, blog.support).toDouble(),
];

/// How far the answers may move things, as prior variances of log-odds: how
/// often you say yes; the power each factor of the claim is raised to (1, give
/// or take ½); and your wish for more on a topic. These are choices. With them,
/// turning down a typical blog takes about a third off the odds of one just
/// like it.
const _yesVariance = 1.0, _powerVariance = 0.25, _topicVariance = 2.25;

/// How many of your newest answers are learned from.
const answersUsed = 100;

class AnswerModel {
  AnswerModel._(this._answered, this._surprises, this._topicScores);

  /// Before any answers.
  static final none = AnswerModel._(const [], const [], (_) => null);

  /// Learns from [answers]. [topicScores] reduces a blog's topic to the numbers
  /// topics are compared by, or gives null if it cannot ([Ranker.topicScores]).
  factory AnswerModel.fit(
    List<Answer> answers, {
    required List<double>? Function(Float32List topic) topicScores,
  }) {
    if (answers.isEmpty) return none;
    final blogs = [for (final answer in answers) _Kin.of(answer.blog, topicScores)];
    return AnswerModel._(
      blogs,
      _surprisesOf(
        said: [for (final answer in answers) answer.subscribed ? 1 : 0],
        prior: [for (final answer in answers) math.log(claimOf(answer.blog))],
        kinship: [
          for (final a in blogs) [for (final b in blogs) _kinship(a, b)],
        ],
      ),
      topicScores,
    );
  }

  final List<_Kin> _answered;
  final Vector _surprises;
  final List<double>? Function(Float32List topic) _topicScores;

  /// The odds that you subscribe to [blog]: its claim, corrected by your
  /// answers.
  double oddsOf(BlogSigns blog) {
    final kin = _Kin.of(blog, _topicScores);
    final correction = dot(_surprises, [for (final answered in _answered) _kinship(kin, answered)]);
    return claimOf(blog) * math.exp(correction);
  }
}

/// A blog as [_kinship] compares it: the logs of its claim's factors, and its
/// topic as a unit vector.
class _Kin {
  const _Kin(this.logFactors, this.topic);

  factory _Kin.of(BlogSigns blog, List<double>? Function(Float32List) topicScores) {
    final scores = blog.topic == null ? null : topicScores(blog.topic!);
    final length = scores == null ? 0.0 : math.sqrt(dot(scores, scores));
    return _Kin([
      for (final factor in _factors(blog)) math.log(factor),
    ], length == 0 ? null : [for (final score in scores!) score / length]);
  }

  final Vector logFactors;
  final Vector? topic;
}

/// How much what you say to one of two blogs tells of the other: the prior
/// covariance of their log-odds.
double _kinship(_Kin a, _Kin b) {
  final sameTopic = a.topic == null || b.topic == null ? 0.0 : dot(a.topic!, b.topic!);
  return _yesVariance +
      _powerVariance * dot(a.logFactors, b.logFactors) +
      _topicVariance * sameTopic;
}

/// The most likely surprises a, which satisfy a = said − chance(prior + K a)
/// with K the [kinship]: each answer's surprise once all the others are taken
/// into account. Found by Newton's method (Rasmussen and Williams, Gaussian
/// Processes for Machine Learning, algorithm 3.1).
Vector _surprisesOf({required Vector said, required Vector prior, required Matrix kinship}) {
  final n = said.length;
  var surprises = List.filled(n, 0.0);
  for (var step = 0; step < _mostSteps; step++) {
    final moved = [for (final row in kinship) dot(row, surprises)];
    final chances = [for (var i = 0; i < n; i++) _chance(prior[i] + moved[i])];
    final weights = [for (final p in chances) math.sqrt(p * (1 - p))];
    final system = Cholesky([
      for (var i = 0; i < n; i++)
        [for (var j = 0; j < n; j++) (i == j ? 1 : 0) + weights[i] * kinship[i][j] * weights[j]],
    ]);
    final target = [
      for (var i = 0; i < n; i++) weights[i] * weights[i] * moved[i] + said[i] - chances[i],
    ];
    final solved = system.solve([for (var i = 0; i < n; i++) weights[i] * dot(kinship[i], target)]);
    final next = [for (var i = 0; i < n; i++) target[i] - weights[i] * solved[i]];
    final change = [for (var i = 0; i < n; i++) (next[i] - surprises[i]).abs()].reduce(math.max);
    surprises = next;
    if (change < 1e-6) break;
  }
  return surprises;
}

/// Newton's method needs about five.
const _mostSteps = 20;

double _chance(double logOdds) => 1 / (1 + math.exp(-logOdds));
