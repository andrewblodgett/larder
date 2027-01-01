/// What the ranker knows about a post before you have read it (PLAN.md §5):
/// what it is about, from its embeddings reduced by PCA; how much it is like
/// posts you have already judged; its length; whether the feed carries only
/// an excerpt; and whether its title is one of a series.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'linear_algebra.dart';

/// Body and title components kept at most. 384 numbers are too many for a
/// few hundred judged posts; PCA is fitted on every post, judged or not.
const bodyComponents = 64, titleComponents = 16;

/// Components whose variance is under this share of the first carry noise,
/// not topics, and are dropped.
const _componentFloor = 0.01;

/// Embedded posts needed before PCA is worth fitting.
const minimumForPca = 50;

/// The feed has fewer words than this: an excerpt, often a paywall's.
const excerptWords = 150;

/// What the ranker needs to know about one post.
class PostFacts {
  const PostFacts({
    required this.id,
    required this.blogId,
    required this.title,
    required this.words,
    required this.firstSeen,
    this.titleVector,
    this.bodyVector,
  });

  final int id;
  final int blogId;
  final String title;
  final int words;
  final DateTime firstSeen;
  final Float32List? titleVector;
  final Float32List? bodyVector;
}

/// Principal components of a set of vectors: the directions they vary along
/// most, each scaled so a post's score along it has variance 1.
class Pca {
  const Pca(this.mean, this.components, this.deviations);

  final Float32List mean;

  /// Unit directions, most variance first.
  final List<Float32List> components;

  /// The standard deviation along each.
  final List<double> deviations;

  int get size => components.length;

  /// Fitted on [vectors]; null if there are too few. With more than [sample],
  /// only the first [sample] are used: the top directions are clear long
  /// before, and the cost grows with the count.
  static Pca? fit(List<Float32List> vectors, {required int keep, int sample = 3000}) {
    if (vectors.length < minimumForPca) return null;
    if (vectors.length > sample) vectors = vectors.sublist(0, sample);
    final width = vectors.first.length;
    final mean = Float32List(width);
    for (final v in vectors) {
      for (var i = 0; i < width; i++) {
        mean[i] += v[i];
      }
    }
    for (var i = 0; i < width; i++) {
      mean[i] /= vectors.length;
    }
    // Accumulated in one flat array (upper triangle), which the VM runs far
    // faster than a list of rows.
    final sums = Float64List(width * width);
    final centred = Float64List(width);
    for (final v in vectors) {
      for (var i = 0; i < width; i++) {
        centred[i] = v[i] - mean[i];
      }
      for (var i = 0; i < width; i++) {
        final ci = centred[i];
        final base = i * width;
        for (var j = i; j < width; j++) {
          sums[base + j] += ci * centred[j];
        }
      }
    }
    final covariance = zeros(width);
    for (var i = 0; i < width; i++) {
      for (var j = i; j < width; j++) {
        final value = sums[i * width + j] / (vectors.length - 1);
        covariance[i][j] = value;
        covariance[j][i] = value;
      }
    }
    final eigen = symmetricEigen(covariance);
    final top = eigen.values.first;
    final components = <Float32List>[];
    final deviations = <double>[];
    for (var k = 0; k < math.min(keep, width); k++) {
      if (top <= 0 || eigen.values[k] < _componentFloor * top) break;
      components.add(Float32List.fromList(eigen.vectors[k]));
      deviations.add(math.sqrt(eigen.values[k]));
    }
    return Pca(mean, components, deviations);
  }

  /// [v]'s scores along the components, each with variance about 1.
  List<double> whitened(Float32List v) {
    final scores = this.scores(v);
    for (var k = 0; k < size; k++) {
      scores[k] /= deviations[k];
    }
    return scores;
  }

  /// [v]'s scores along the components, unscaled.
  Float64List scores(Float32List v) =>
      Float64List.fromList([for (final component in components) _centredDot(component, v)]);

  double _centredDot(Float32List component, Float32List v) {
    var sum = 0.0;
    for (var i = 0; i < component.length; i++) {
      sum += component[i] * (v[i] - mean[i]);
    }
    return sum;
  }
}

/// A title with its numbers, dates and punctuation taken out, lowercased:
/// "Open Thread 312" and "Open Thread #313" both become "open thread", and
/// "Links for November 2026" becomes "links for".
String seriesKey(String title) => title
    .toLowerCase()
    .replaceAll(_months, ' ')
    .replaceAll(RegExp(r'[^\p{L}]+', unicode: true), ' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

final _months = RegExp(
  r'\b(january|february|march|april|may|june|july|august|september|october|november|december|'
  r'jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b',
);

/// Title keys that at least three of one blog's posts share: its series
/// ("Open Thread", "Links for"), by blog id.
Map<int, Set<String>> seriesOf(Iterable<({int blogId, String title})> posts) {
  final counts = <int, Map<String, int>>{};
  for (final post in posts) {
    final key = seriesKey(post.title);
    if (key.isEmpty) continue;
    final byKey = counts[post.blogId] ??= {};
    byKey[key] = (byKey[key] ?? 0) + 1;
  }
  return {
    for (final MapEntry(key: blog, value: byKey) in counts.entries)
      blog: {
        for (final MapEntry(key: key, value: n) in byKey.entries)
          if (n >= 3) key,
      },
  };
}

/// Posts you have judged, to compare a new one with: "more like that
/// particular post", which a linear model of topics cannot say.
class Neighbours {
  Neighbours(this._ids, this._directions, this._values, this._weights);

  /// How many of the most similar judged posts a post is compared with.
  static const count = 10;

  /// Added to each judged post's variance when weighing it, so that a rating
  /// counts about three times as much as reading alone rather than a hundred.
  static const _varianceFloor = 0.05;

  /// [values] by post id: (vector, value, variance). The vectors are reduced
  /// body scores, made unit length here so closeness is a cosine.
  factory Neighbours.of(Map<int, ({List<double> vector, double value, double variance})> judged) {
    final ids = <int>[];
    final directions = <Float64List>[];
    final values = <double>[];
    final weights = <double>[];
    for (final MapEntry(key: id, value: post) in judged.entries) {
      final length = math.sqrt(dot(post.vector, post.vector));
      if (length == 0) continue;
      ids.add(id);
      directions.add(Float64List.fromList([for (final x in post.vector) x / length]));
      values.add(post.value);
      weights.add(1 / (post.variance + _varianceFloor));
    }
    return Neighbours(ids, directions, values, weights);
  }

  final List<int> _ids;
  final List<Float64List> _directions;
  final List<double> _values;
  final List<double> _weights;

  /// The similarity-weighted value of the [count] judged posts most like
  /// [vector], leaving out [except] (the post itself, when training), and the
  /// most similar of them. Null when none is similar at all.
  ({double value, int closest, double similarity})? near(Float64List vector, {int? except}) {
    var squared = 0.0;
    for (var k = 0; k < vector.length; k++) {
      squared += vector[k] * vector[k];
    }
    final length = math.sqrt(squared);
    if (length == 0 || _ids.isEmpty) return null;
    final best = <(double, int)>[]; // (similarity, index), most similar first
    for (var i = 0; i < _ids.length; i++) {
      if (_ids[i] == except) continue;
      final direction = _directions[i];
      var similarity = 0.0;
      for (var k = 0; k < direction.length; k++) {
        similarity += direction[k] * vector[k];
      }
      similarity /= length;
      if (similarity <= 0) continue;
      if (best.length == count && similarity <= best.last.$1) continue;
      var at = best.length;
      while (at > 0 && best[at - 1].$1 < similarity) {
        at--;
      }
      best.insert(at, (similarity, i));
      if (best.length > count) best.removeLast();
    }
    if (best.isEmpty) return null;
    var sum = 0.0, total = 0.0;
    for (final (similarity, i) in best) {
      sum += similarity * _weights[i] * _values[i];
      total += similarity * _weights[i];
    }
    return (value: sum / total, closest: _ids[best.first.$2], similarity: best.first.$1);
  }
}
