/// How much you will like a post you have not read yet (PLAN.md §5): Bayesian
/// linear regression of each judged post's value (lib/core/value.dart) on
/// what is known about it beforehand (lib/core/features.dart),
///
///     v ≈ μ + b_blog + wᵀφ(post),
///
/// with a prior N(0, σ_b²) on each blog's intercept, so a new blog starts at
/// the overall mean, and N(0, 1/α) on each feature weight. Each judged post
/// counts with weight 1 / (σ² + Var(v̂)): σ² for how far any post falls from
/// what its features predict, Var(v̂) for how unsure its value is.
///
/// σ², σ_b² and α are chosen from short grids by the marginal likelihood (the
/// evidence), as the read time model's are, so there is nothing to tune by
/// hand. The posterior gives every prediction a variance, which Home's order
/// uses to explore.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'features.dart';
import 'linear_algebra.dart';
import 'value.dart';

/// Posts with a value, and of those opened, before the ranker is used. Until
/// then Home is newest first.
const minimumValues = 50, minimumOpened = 10;

/// The most recent stretch of posts held out to check a fit before using it.
const heldOutSpan = Duration(days: 14);

/// Held-out ratings, and held-out posts opened and skipped, needed before the
/// two fits are compared on them: fewer would pick between them by chance, and
/// flip the choice from day to day.
const minimumHeldOut = 10;

/// The parts of a prediction, for saying why (the blog page's reasons).
enum Term { blog, topic, similar, length, excerpt, series }

class Prediction {
  const Prediction({
    required this.mean,
    required this.variance,
    required this.terms,
    required this.closest,
  });

  /// The predicted value, 0 to 1 (unclamped: it can stray a little outside).
  final double mean;

  /// How unsure the ranker is of [mean].
  final double variance;

  /// How much each part adds to [mean], relative to an average post.
  final Map<Term, double> terms;

  /// The judged post most like this one, if any is similar.
  final int? closest;
}

class Ranker {
  Ranker._(
    this._features,
    this._weights,
    this._precision, {
    required this.hyperparameters,
    required this.trainedOn,
    required this.semantic,
  });

  final _Features _features;
  final Vector _weights;
  final Cholesky _precision;
  final Map<String, double> hyperparameters;

  /// How many judged posts it was fitted on.
  final int trainedOn;

  /// Whether it uses what posts are about (their embeddings, and how like
  /// posts you judged they are), rather than only each blog's intercept,
  /// length, excerpt and series: the simpler model it must beat on held-out
  /// data.
  final bool semantic;

  /// What it expects of an average post from an average blog: with every
  /// feature centred, the intercept.
  double get average => _weights[0];

  /// Whether there is enough to fit on.
  static bool enoughData(List<LatentValue> values) =>
      values.length >= minimumValues &&
      values.where((v) => v.source != ValueSource.skipped).length >= minimumOpened;

  /// Fits on [values], about the posts in [posts] (every post, judged or not:
  /// PCA and series titles are learned from all of them). Checks the fit on
  /// the posts first seen in the last [heldOutSpan] before [now] against the
  /// model without content features, and keeps the better. Null with too little data.
  static ({Ranker ranker, Map<String, Object?> report})? fit(
    List<LatentValue> values,
    List<PostFacts> posts, {
    required DateTime now,
  }) {
    final facts = {for (final post in posts) post.id: post};
    final usable = [
      for (final value in values)
        if (facts.containsKey(value.postId)) value,
    ];
    if (!enoughData(usable)) return null;
    final shared = _Shared.of(posts);
    final cut = now.subtract(heldOutSpan);
    final training = [
      for (final v in usable)
        if (facts[v.postId]!.firstSeen.isBefore(cut)) v,
    ];
    final heldOut = [
      for (final v in usable)
        if (!facts[v.postId]!.firstSeen.isBefore(cut)) v,
    ];

    final report = <String, Object?>{'values': usable.length, 'heldOut': heldOut.length};
    var semantic = shared.hasVectors;
    if (semantic && enoughData(training)) {
      final full = _fit(training, facts, shared, semantic: true);
      final simple = _fit(training, facts, shared, semantic: false);
      final fullScore = _HeldOutScore.of(full, heldOut, facts);
      final simpleScore = _HeldOutScore.of(simple, heldOut, facts);
      report['full'] = fullScore.toJson();
      report['withoutContent'] = simpleScore.toJson();
      // With nothing to compare on, the evidence has already guarded against
      // fitting noise; with something, the simpler model wins ties.
      if (fullScore.combined != null && simpleScore.combined != null) {
        semantic = fullScore.combined! > simpleScore.combined!;
      }
    }
    final ranker = _fit(usable, facts, shared, semantic: semantic);
    report['semantic'] = semantic;
    report['hyperparameters'] = ranker.hyperparameters;
    return (ranker: ranker, report: report);
  }

  static Ranker _fit(
    List<LatentValue> values,
    Map<int, PostFacts> facts,
    _Shared shared, {
    required bool semantic,
  }) {
    final (features, rows) = _Features.fit(values, facts, shared, semantic: semantic);
    return _Evidence(rows, values, features).best(semantic: semantic);
  }

  /// What the ranker expects of [post].
  Prediction predict(PostFacts post) {
    final (:row, :closest) = _features.build(post);
    final terms = _features.terms(row, _weights);
    var variance = _precision.inverseQuadratic(row);
    // A blog newer than the fit: its intercept is still the prior's.
    if (!_features.knowsBlog(post.blogId)) variance += hyperparameters['blogVariance']!;
    return Prediction(mean: dot(_weights, row), variance: variance, terms: terms, closest: closest);
  }

  /// One draw of the weights from the posterior, to score posts with for one
  /// take of Home's order (Thompson sampling).
  Vector sampleWeights(math.Random random) {
    final noise = [for (var i = 0; i < _weights.length; i++) _standardNormal(random)];
    final offset = _precision.solveUpper(noise);
    return [for (var i = 0; i < _weights.length; i++) _weights[i] + offset[i]];
  }

  /// [post]'s value under [weights] from [sampleWeights].
  double scoreWith(Vector weights, PostFacts post) => dot(weights, _features.row(post));

  String describe() => jsonEncode({
    'semantic': semantic,
    'trainedOn': trainedOn,
    'hyperparameters': hyperparameters,
  });
}

double _standardNormal(math.Random random) {
  // Box–Muller: 1 − u keeps the logarithm away from 0.
  final u = 1 - random.nextDouble();
  final v = random.nextDouble();
  return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
}

/// What every fit shares: learned from all posts, not from your judgments.
class _Shared {
  _Shared(this.body, this.title, this.series, this.blogs);

  factory _Shared.of(List<PostFacts> posts) {
    // Newest first, so PCA's sample is of what you are reading now.
    final newest = [...posts]..sort((a, b) => b.firstSeen.compareTo(a.firstSeen));
    final bodies = [
      for (final p in newest)
        if (p.bodyVector != null) p.bodyVector!,
    ];
    final titles = [
      for (final p in newest)
        if (p.titleVector != null) p.titleVector!,
    ];
    return _Shared(
      Pca.fit(bodies, keep: bodyComponents),
      Pca.fit(titles, keep: titleComponents),
      seriesOf([for (final p in posts) (blogId: p.blogId, title: p.title)]),
      {for (final p in posts) p.blogId},
    );
  }

  final Pca? body;
  final Pca? title;
  final Map<int, Set<String>> series;
  final Set<int> blogs;

  /// Body scores by post id, worked out once and shared by every fit.
  final _bodyScores = <int, Float64List?>{};

  Float64List? bodyScoresOf(PostFacts post) => _bodyScores.putIfAbsent(
    post.id,
    () => switch ((body, post.bodyVector)) {
      (final pca?, final vector?) => pca.scores(vector),
      _ => null,
    },
  );

  bool get hasVectors => body != null || title != null;
}

/// Turns a post into its row of the design matrix:
///
///     [1, one column per blog, body PCA, title PCA, similar, log words,
///      excerpt, series]
///
/// The last four are standardized with the training rows' means and spreads,
/// so one α suits every feature (the PCA scores are whitened already).
class _Features {
  _Features({
    required this.shared,
    required this.blogColumns,
    required this.neighbours,
    required this.means,
    required this.deviations,
    required this.semantic,
  });

  /// The features for [values]' posts, and their rows.
  static (_Features, List<Vector>) fit(
    List<LatentValue> values,
    Map<int, PostFacts> facts,
    _Shared shared, {
    required bool semantic,
  }) {
    final blogs = shared.blogs.toList()..sort();
    final blogColumns = {for (var i = 0; i < blogs.length; i++) blogs[i]: 1 + i};
    final body = shared.body;
    final neighbours = !semantic || body == null
        ? null
        : Neighbours.of({
            for (final v in _newestJudged(values, facts))
              if (shared.bodyScoresOf(facts[v.postId]!) case final scores?)
                v.postId: (vector: scores, value: v.value, variance: v.variance),
          });
    final unscaled = _Features(
      shared: shared,
      blogColumns: blogColumns,
      neighbours: neighbours,
      means: const [0, 0, 0, 0],
      deviations: const [1, 1, 1, 1],
      semantic: semantic,
    );
    // Each training post's scores and neighbours, once: they are the slow part.
    final posts = [for (final v in values) facts[v.postId]!];
    final scores = [for (final post in posts) unscaled._trainingScores(post)];
    final near = [
      for (var i = 0; i < posts.length; i++) unscaled._near(scores[i], except: posts[i].id),
    ];
    // Standardize the last four on the training rows.
    final raws = [for (var i = 0; i < posts.length; i++) unscaled._raw(posts[i], near[i]?.value)];
    final means = List<double>.filled(4, 0);
    final deviations = List<double>.filled(4, 1);
    for (var k = 0; k < 4; k++) {
      final column = [
        for (final raw in raws)
          if (raw[k] != null) raw[k]!,
      ];
      if (column.isEmpty) continue;
      final mean = column.reduce((a, b) => a + b) / column.length;
      final variance =
          column.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / column.length;
      means[k] = mean;
      deviations[k] = variance > 1e-12 ? math.sqrt(variance) : 1;
    }
    final features = _Features(
      shared: shared,
      blogColumns: blogColumns,
      neighbours: neighbours,
      means: means,
      deviations: deviations,
      semantic: semantic,
    );
    return (
      features,
      [for (var i = 0; i < posts.length; i++) features._assemble(posts[i], scores[i], near[i])],
    );
  }

  /// The judged posts neighbours are drawn from: the newest [neighbourPool].
  /// Comparing every post with every other grows with the square of the
  /// count, and your taste now is better shown by what you read lately.
  static const neighbourPool = 2000;

  static Iterable<LatentValue> _newestJudged(List<LatentValue> values, Map<int, PostFacts> facts) {
    if (values.length <= neighbourPool) return values;
    return ([...values]
          ..sort((a, b) => facts[b.postId]!.firstSeen.compareTo(facts[a.postId]!.firstSeen)))
        .take(neighbourPool);
  }

  final _Shared shared;
  final Map<int, int> blogColumns;
  final Neighbours? neighbours;
  final List<double> means;
  final List<double> deviations;
  final bool semantic;

  int get _bodySize => semantic ? shared.body?.size ?? 0 : 0;
  int get _titleSize => semantic ? shared.title?.size ?? 0 : 0;
  int get _featureStart => 1 + blogColumns.length;
  int get width => _featureStart + _bodySize + _titleSize + 4;

  /// The columns that hold blog intercepts, and those that hold features.
  bool isBlogColumn(int column) => column >= 1 && column < _featureStart;
  bool isFeatureColumn(int column) => column >= _featureStart;

  bool knowsBlog(int blogId) => blogColumns.containsKey(blogId);

  Vector row(PostFacts post) => build(post).row;

  /// [post]'s row, and the judged post most like it. A post you have judged
  /// already (one you passed over on Home, say) is left out of its own
  /// neighbours: it would be the most similar, and say nothing new.
  ({Vector row, int? closest}) build(PostFacts post) {
    final scores = _bodyScores(post);
    final near = _near(scores, except: post.id);
    return (row: _assemble(post, scores, near), closest: near?.closest);
  }

  Float64List? _bodyScores(PostFacts post) => switch ((shared.body, post.bodyVector)) {
    (final pca?, final vector?) => pca.scores(vector),
    _ => null,
  };

  /// Training posts' scores are cached; a post being predicted is not (the
  /// cache would grow with every post ever shown).
  Float64List? _trainingScores(PostFacts post) => shared.bodyScoresOf(post);

  /// The judged posts most like one with [bodyScores], leaving out [except]
  /// (itself, when it is a training post).
  ({double value, int closest, double similarity})? _near(Float64List? bodyScores, {int? except}) =>
      neighbours == null || bodyScores == null
      ? null
      : neighbours!.near(bodyScores, except: except);

  Vector _assemble(
    PostFacts post,
    Float64List? bodyScores,
    ({double value, int closest, double similarity})? near,
  ) {
    final row = Float64List(width);
    row[0] = 1;
    final blog = blogColumns[post.blogId];
    if (blog != null) row[blog] = 1;
    var at = _featureStart;
    if (_bodySize > 0 && bodyScores != null) {
      for (var k = 0; k < _bodySize; k++) {
        row[at + k] = bodyScores[k] / shared.body!.deviations[k];
      }
    }
    at += _bodySize;
    if (_titleSize > 0 && post.titleVector != null) {
      row.setRange(at, at + _titleSize, shared.title!.whitened(post.titleVector!));
    }
    at += _titleSize;
    final raw = _raw(post, near?.value);
    for (var k = 0; k < 4; k++) {
      // A missing value (no similar post) sits at the mean: 0 once scaled.
      row[at + k] = raw[k] == null ? 0 : (raw[k]! - means[k]) / deviations[k];
    }
    return row;
  }

  /// similar, log words, excerpt, series, before scaling.
  List<double?> _raw(PostFacts post, double? similar) => [
    similar,
    math.log(1 + post.words),
    post.words < excerptWords ? 1 : 0,
    shared.series[post.blogId]?.contains(seriesKey(post.title)) ?? false ? 1 : 0,
  ];

  Map<Term, double> terms(Vector row, Vector weights) {
    double sum(int from, int to) {
      var total = 0.0;
      for (var i = from; i < to; i++) {
        total += row[i] * weights[i];
      }
      return total;
    }

    final topicStart = _featureStart;
    final last = topicStart + _bodySize + _titleSize;
    return {
      Term.blog: sum(1, _featureStart),
      Term.topic: sum(topicStart, last),
      Term.similar: sum(last, last + 1),
      Term.length: sum(last + 1, last + 2),
      Term.excerpt: sum(last + 2, last + 3),
      Term.series: sum(last + 3, last + 4),
    };
  }
}

/// The posterior for each hyperparameter setting on the grid, and the one with
/// the most evidence.
class _Evidence {
  _Evidence(this.rows, this.values, this.features);

  final List<Vector> rows;
  final List<LatentValue> values;
  final _Features features;

  static const _noiseGrid = [0.0025, 0.005, 0.01, 0.02, 0.04, 0.08, 0.16];
  static const _blogVarianceGrid = [0.001, 0.004, 0.016, 0.064, 0.256];
  static const _alphaGrid = [1.0, 4.0, 16.0, 64.0, 256.0, 1024.0, 4096.0];

  /// The overall mean's prior precision: so weak it barely matters.
  static const _interceptPrecision = 1e-2;

  /// The setting with the most evidence, found by coordinate ascent over the
  /// grids: each hyperparameter in turn moved to its best value with the
  /// others held, until none moves. The evidence is smooth and single-peaked
  /// in each, so this finds the grid's best in a fraction of the evaluations.
  Ranker best({required bool semantic}) {
    final grids = [_noiseGrid, _blogVarianceGrid, _alphaGrid];
    var at = [3, 1, 3];
    final seen = <String, _Posterior?>{};
    _Posterior? evaluate(List<int> point) => seen.putIfAbsent(
      point.join(','),
      () => _posterior(_noiseGrid[point[0]], _blogVarianceGrid[point[1]], _alphaGrid[point[2]]),
    );

    var best = evaluate(at);
    for (var changed = true; changed;) {
      changed = false;
      for (var axis = 0; axis < grids.length; axis++) {
        for (var i = 0; i < grids[axis].length; i++) {
          final point = [...at]..[axis] = i;
          final candidate = evaluate(point);
          if (candidate != null &&
              (best == null || candidate.logEvidence > best.logEvidence + 1e-9)) {
            best = candidate;
            at = point;
            changed = true;
          }
        }
      }
    }
    final chosen = best!;
    return Ranker._(
      features,
      chosen.mean,
      chosen.factor,
      hyperparameters: chosen.hyperparameters,
      trainedOn: rows.length,
      semantic: semantic,
    );
  }

  /// XᵀWX, XᵀWy, yᵀWy and Σ log w for each noise: the priors only add to the
  /// diagonal, so these are worked out once per noise.
  final _statistics = <double, ({Matrix a, Vector b, double yWy, double logW})>{};

  ({Matrix a, Vector b, double yWy, double logW}) _statisticsFor(double noise) =>
      _statistics.putIfAbsent(noise, () {
        final width = features.width;
        final a = zeros(width);
        final b = Float64List(width);
        var yWy = 0.0, logW = 0.0;
        for (var i = 0; i < rows.length; i++) {
          final w = 1 / (noise + values[i].variance);
          final row = rows[i];
          final y = values[i].value;
          logW += math.log(w);
          yWy += w * y * y;
          for (var j = 0; j < width; j++) {
            final xj = row[j];
            if (xj == 0) continue;
            b[j] += w * xj * y;
            final aj = a[j];
            for (var k = j; k < width; k++) {
              aj[k] += w * xj * row[k];
            }
          }
        }
        for (var j = 0; j < width; j++) {
          for (var k = j + 1; k < width; k++) {
            a[k][j] = a[j][k];
          }
        }
        return (a: a, b: b, yWy: yWy, logW: logW);
      });

  /// The posterior and its log evidence for one setting; null if the
  /// precision is not positive definite (it always should be).
  _Posterior? _posterior(double noise, double blogVariance, double alpha) {
    final (:a, :b, :yWy, :logW) = _statisticsFor(noise);
    final width = features.width;
    final lambda = [for (final row in a) Float64List.fromList(row)];
    var logPrior = 0.0;
    for (var j = 0; j < width; j++) {
      final precision = j == 0
          ? _interceptPrecision
          : features.isBlogColumn(j)
          ? 1 / blogVariance
          : alpha;
      lambda[j][j] += precision;
      logPrior += math.log(precision);
    }
    final Cholesky factor;
    try {
      factor = Cholesky(lambda);
    } on ArgumentError {
      return null;
    }
    final mean = factor.solve(b);
    return _Posterior(
      logEvidence:
          0.5 * logW -
          0.5 * rows.length * math.log(2 * math.pi) +
          0.5 * logPrior -
          0.5 * factor.logDeterminant -
          0.5 * (yWy - dot(mean, b)),
      mean: mean,
      factor: factor,
      hyperparameters: {'noise': noise, 'blogVariance': blogVariance, 'alpha': alpha},
    );
  }
}

class _Posterior {
  const _Posterior({
    required this.logEvidence,
    required this.mean,
    required this.factor,
    required this.hyperparameters,
  });

  final double logEvidence;
  final Vector mean;
  final Cholesky factor;
  final Map<String, double> hyperparameters;
}

/// How a fit does on posts it did not see: rank correlation with your ratings,
/// and how well it puts the posts you opened above those you skipped.
class _HeldOutScore {
  const _HeldOutScore(this.ratings, this.opened);

  factory _HeldOutScore.of(Ranker ranker, List<LatentValue> heldOut, Map<int, PostFacts> facts) {
    double predicted(LatentValue v) => ranker.predict(facts[v.postId]!).mean;
    final rated = [
      for (final v in heldOut)
        if (v.source == ValueSource.rated) v,
    ];
    final ratings = rated.length < minimumHeldOut
        ? null
        : spearman([for (final v in rated) predicted(v)], [for (final v in rated) v.value]);
    final opened = [
      for (final v in heldOut)
        if (v.source != ValueSource.skipped) predicted(v),
    ];
    final skipped = [
      for (final v in heldOut)
        if (v.source == ValueSource.skipped) predicted(v),
    ];
    final auc = opened.length < minimumHeldOut || skipped.length < minimumHeldOut
        ? null
        : areaUnderCurve(opened, skipped);
    return _HeldOutScore(ratings, auc);
  }

  /// Spearman's ρ on rated posts, or null with fewer than [minimumHeldOut].
  final double? ratings;

  /// The chance an opened post is predicted above a skipped one.
  final double? opened;

  /// Their mean, on one scale (ρ mapped from [−1, 1] to [0, 1]).
  double? get combined {
    final parts = [if (ratings != null) (ratings! + 1) / 2, ?opened];
    return parts.isEmpty ? null : parts.reduce((a, b) => a + b) / parts.length;
  }

  Map<String, Object?> toJson() => {'ratings': ratings, 'opened': opened};
}

/// Spearman's rank correlation: Pearson's on the ranks, ties sharing a rank.
double spearman(List<double> a, List<double> b) {
  final ra = _ranks(a), rb = _ranks(b);
  final n = a.length;
  final ma = ra.reduce((x, y) => x + y) / n, mb = rb.reduce((x, y) => x + y) / n;
  var cov = 0.0, va = 0.0, vb = 0.0;
  for (var i = 0; i < n; i++) {
    cov += (ra[i] - ma) * (rb[i] - mb);
    va += (ra[i] - ma) * (ra[i] - ma);
    vb += (rb[i] - mb) * (rb[i] - mb);
  }
  return va == 0 || vb == 0 ? 0 : cov / math.sqrt(va * vb);
}

List<double> _ranks(List<double> values) {
  final order = List<int>.generate(values.length, (i) => i)
    ..sort((i, j) => values[i].compareTo(values[j]));
  final ranks = List<double>.filled(values.length, 0);
  var i = 0;
  while (i < order.length) {
    var j = i;
    while (j + 1 < order.length && values[order[j + 1]] == values[order[i]]) {
      j++;
    }
    for (var k = i; k <= j; k++) {
      ranks[order[k]] = (i + j) / 2;
    }
    i = j + 1;
  }
  return ranks;
}

/// The chance a random [positives] entry is above a random [negatives] one,
/// ties counting half.
double areaUnderCurve(List<double> positives, List<double> negatives) {
  var wins = 0.0;
  for (final p in positives) {
    for (final n in negatives) {
      wins += p > n ? 1 : (p == n ? 0.5 : 0);
    }
  }
  return wins / (positives.length * negatives.length);
}
