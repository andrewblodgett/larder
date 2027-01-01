/// How long a post will take you to read, learned from how fast you read
/// (PLAN.md §6).
///
/// For posts you read through, with t your active reading time,
///
///     log t − log words = μ + βᵀψ + b_blog + ε,    ε ~ N(0, σ²)
///
///  * μ = −log(your words per minute). Its prior is centred on 238 wpm, so the
///    first estimates are sensible and move toward yours as you read.
///  * ψ = log(1 + count) of pictures, tables, equations and code blocks: they
///    change how long a post takes beyond its words.
///  * b_blog: some blogs are slower going. Each starts at 0 and moves only as
///    far as its own evidence pushes it (shrinkage).
///
/// It is Bayesian linear regression with Gaussian priors, so everything is in
/// closed form. The three hyperparameters (σ and the prior spreads τ_ψ of β
/// and τ_b of the b's) are those that make your data most likely: the
/// marginal likelihood (evidence) is computed on a grid and the best point
/// kept, which is how the model tunes itself with no settings.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'counts.dart';
import 'linear_algebra.dart';
import 'store.dart';

/// The reading speed the prior is centred on: the average adult reading
/// English non-fiction silently (Brysbaert, 2019).
const priorWordsPerMinute = 238.0;

/// How far your speed may plausibly be from that, in log units: one standard
/// deviation is a factor of e^0.5 ≈ 1.65 (so about 145 to 390 wpm).
const _priorSpeedSpread = 0.5;

/// A post counts as read through, and its time as a reading time, from here.
const readTimeThrough = 0.9;

/// Shorter posts are too noisy to learn from (a few seconds either way is a
/// large share of their time).
const _minimumWords = 50;

/// Getting through a post in less than this share of its estimate, more than
/// twice as fast as you usually read, is skimming. Learning from skims would
/// make every estimate too short.
const _skimmedBelow = 0.5;

/// Taking more than this many times a post's estimate is leaving it open.
const _leftOpenAbove = 5.0;

class ReadTimeModel {
  const ReadTimeModel._({
    required this.mu,
    required this.beta,
    required this.blogs,
    required this.sigma,
    required this.tauFeatures,
    required this.tauBlogs,
    required this.readings,
  });

  /// Before any reading: 238 wpm, nothing else.
  factory ReadTimeModel.prior() => ReadTimeModel._(
    mu: -math.log(priorWordsPerMinute),
    beta: const [0, 0, 0, 0],
    blogs: const {},
    sigma: 0.5,
    tauFeatures: 0,
    tauBlogs: 0,
    readings: 0,
  );

  /// μ: minus the log of your reading speed in words per minute.
  final double mu;

  /// β, one per content count, in the order of [_features].
  final List<double> beta;

  /// b for each blog with readings, by blog id. Other blogs have 0.
  final Map<int, double> blogs;

  /// The hyperparameters the evidence chose.
  final double sigma, tauFeatures, tauBlogs;

  /// How many readings the model was fitted on.
  final int readings;

  double get wordsPerMinute => math.exp(-mu);

  /// The median estimate of the time [words] words take, in a post with
  /// [counts], from [blogId].
  Duration estimate({required int words, required ContentCounts counts, required int blogId}) {
    final psi = _features(counts);
    var logMinutes = math.log(math.max(words, 1)) + mu + (blogs[blogId] ?? 0);
    for (var k = 0; k < psi.length; k++) {
      logMinutes += beta[k] * psi[k];
    }
    return Duration(milliseconds: (math.exp(logMinutes) * 60000).round());
  }

  /// What a post's row shows: whole minutes, at least 1.
  int minutes(Post post) {
    final estimate = this.estimate(words: post.wordCount, counts: post.counts, blogId: post.blogId);
    return math.max(1, (estimate.inSeconds / 60).round());
  }

  /// The readings in [records] worth learning from: read through, long
  /// enough, and not wildly off what [current] expects.
  static List<ReadingRecord> usable(List<ReadingRecord> records, ReadTimeModel current) => [
    for (final record in records)
      if (record.depth >= readTimeThrough && record.words >= _minimumWords)
        if (_ratio(record, current) case final ratio
            when ratio >= _skimmedBelow && ratio <= _leftOpenAbove)
          record,
  ];

  static double _ratio(ReadingRecord record, ReadTimeModel model) {
    final expected = model.estimate(
      words: record.words,
      counts: record.counts,
      blogId: record.blogId,
    );
    return record.activeTime.inMilliseconds / math.max(1, expected.inMilliseconds);
  }

  /// Fits the model to your readings. Which of them are skims or posts left
  /// open is judged first against the average reader, then against each new
  /// fit in turn, until the readings used stop changing. Not against the model
  /// in use: one that learned from skims would take them for your usual speed.
  static ReadTimeModel fit(List<ReadingRecord> records) {
    var model = ReadTimeModel.prior();
    var used = <ReadingRecord>{};
    for (var round = 0; round < 5; round++) {
      final data = usable(records, model);
      if (data.isEmpty) return ReadTimeModel.prior();
      if (round > 0 && data.length == used.length && used.containsAll(data)) break;
      used = data.toSet();
      model = _fitTo(data);
    }
    return model;
  }

  static ReadTimeModel _fitTo(List<ReadingRecord> data) {
    // Columns: μ, the four β, then one b per blog.
    final blogIds = {for (final r in data) r.blogId}.toList()..sort();
    final blogColumn = {for (var j = 0; j < blogIds.length; j++) blogIds[j]: 5 + j};
    final p = 5 + blogIds.length;
    final priorMean = List<double>.filled(p, 0)..[0] = -math.log(priorWordsPerMinute);

    // XᵀX, Xᵀr and rᵀr, with r = y − X·(prior mean): all the evidence needs
    // from the data, whatever the hyperparameters.
    final xtx = zeros(p);
    final xtr = List<double>.filled(p, 0);
    var rtr = 0.0;
    for (final record in data) {
      final x = List<double>.filled(p, 0)
        ..[0] = 1
        ..setRange(1, 5, _features(record.counts))
        ..[blogColumn[record.blogId]!] = 1;
      final minutes = record.activeTime.inMilliseconds / 60000;
      final y = math.log(minutes) - math.log(record.words);
      final r = y - dot(x, priorMean);
      for (var i = 0; i < p; i++) {
        if (x[i] == 0) continue;
        xtr[i] += x[i] * r;
        for (var j = 0; j < p; j++) {
          xtx[i][j] += x[i] * x[j];
        }
      }
      rtr += r * r;
    }

    _Candidate? best;
    for (final sigma in _grid(0.15, 1.35, 8)) {
      for (final tauFeatures in _grid(0.03, 1.8, 7)) {
        for (final tauBlogs in _grid(0.03, 1.8, 7)) {
          final priorVariance = [
            _priorSpeedSpread * _priorSpeedSpread,
            for (var k = 0; k < 4; k++) tauFeatures * tauFeatures,
            for (final _ in blogIds) tauBlogs * tauBlogs,
          ];
          final candidate = _Candidate.of(data.length, xtx, xtr, rtr, sigma, priorVariance, (
            tauFeatures: tauFeatures,
            tauBlogs: tauBlogs,
          ));
          if (best == null || candidate.logEvidence > best.logEvidence) best = candidate;
        }
      }
    }
    final mean = [for (var i = 0; i < p; i++) priorMean[i] + best!.shift[i]];
    return ReadTimeModel._(
      mu: mean[0],
      beta: mean.sublist(1, 5),
      blogs: {for (final id in blogIds) id: mean[blogColumn[id]!]},
      sigma: best!.sigma,
      tauFeatures: best.taus.tauFeatures,
      tauBlogs: best.taus.tauBlogs,
      readings: data.length,
    );
  }

  String toJson() => jsonEncode({
    'mu': mu,
    'beta': beta,
    'blogs': {for (final MapEntry(:key, :value) in blogs.entries) '$key': value},
    'sigma': sigma,
    'tauFeatures': tauFeatures,
    'tauBlogs': tauBlogs,
    'readings': readings,
  });

  factory ReadTimeModel.fromJson(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    double number(Object? value) => (value as num).toDouble();
    return ReadTimeModel._(
      mu: number(json['mu']),
      beta: [for (final b in json['beta'] as List) number(b)],
      blogs: {
        for (final MapEntry(:key, :value) in (json['blogs'] as Map<String, dynamic>).entries)
          int.parse(key): number(value),
      },
      sigma: number(json['sigma']),
      tauFeatures: number(json['tauFeatures']),
      tauBlogs: number(json['tauBlogs']),
      readings: json['readings'] as int,
    );
  }
}

/// ψ: log(1 + count) of pictures, tables, equations and code blocks.
List<double> _features(ContentCounts c) => [
  for (final count in [c.pictures, c.tables, c.equations, c.code]) math.log(1 + count),
];

/// [count] values from [start], each [factor] times the last.
Iterable<double> _grid(double start, double factor, int count) sync* {
  for (var k = 0; k < count; k++) {
    yield start * math.pow(factor, k);
  }
}

/// One point of the hyperparameter grid: its log evidence, and where the
/// posterior mean sits relative to the prior mean.
class _Candidate {
  _Candidate(this.logEvidence, this.shift, this.sigma, this.taus);

  /// With prior θ ~ N(m₀, S₀) and y = Xθ + ε, ε ~ N(0, σ²I), and r = y − Xm₀:
  ///
  ///     A = S₀⁻¹ + XᵀX/σ²     (the posterior precision)
  ///     c = Xᵀr/σ²
  ///     posterior mean = m₀ + A⁻¹c
  ///     log p(y) = −n/2·log(2πσ²) − ½·log|S₀| − ½·log|A| − ½·(rᵀr/σ² − cᵀA⁻¹c)
  factory _Candidate.of(
    int n,
    Matrix xtx,
    Vector xtr,
    double rtr,
    double sigma,
    Vector priorVariance,
    ({double tauFeatures, double tauBlogs}) taus,
  ) {
    final p = priorVariance.length;
    final s2 = sigma * sigma;
    final a = [
      for (var i = 0; i < p; i++)
        [for (var j = 0; j < p; j++) xtx[i][j] / s2 + (i == j ? 1 / priorVariance[i] : 0)],
    ];
    final c = [for (final v in xtr) v / s2];
    final factor = Cholesky(a);
    final shift = factor.solve(c);
    final logPriorDeterminant = priorVariance.fold(0.0, (sum, v) => sum + math.log(v));
    final logEvidence =
        -n / 2 * math.log(2 * math.pi * s2) -
        logPriorDeterminant / 2 -
        factor.logDeterminant / 2 -
        (rtr / s2 - dot(c, shift)) / 2;
    return _Candidate(logEvidence, shift, sigma, taus);
  }

  final double logEvidence;
  final Vector shift;
  final double sigma;
  final ({double tauFeatures, double tauBlogs}) taus;
}
