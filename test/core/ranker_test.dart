import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/features.dart';
import 'package:larder/core/ranker.dart';
import 'package:larder/core/value.dart';

final _now = DateTime.utc(2026, 12, 16);

Float32List _unit(List<double> v) {
  final length = math.sqrt(v.fold(0.0, (s, x) => s + x * x));
  return Float32List.fromList([for (final x in v) x / length]);
}

/// A made-up world: blogs with their own quality, posts about one of four
/// topics (one of which you like), and some series posts you like less.
class World {
  World({int seed = 1, this.width = 32, this.withVectors = true}) : random = math.Random(seed) {
    for (var t = 0; t < 4; t++) {
      topics.add([for (var i = 0; i < width; i++) random.nextDouble() * 2 - 1]);
    }
    for (var b = 0; b < 8; b++) {
      blogQuality.add((random.nextDouble() - 0.5) * 0.3);
    }
  }

  final math.Random random;
  final int width;
  final bool withVectors;
  final topics = <List<double>>[];
  final blogQuality = <double>[];
  final posts = <PostFacts>[];
  final truth = <int, double>{};

  PostFacts add({required int daysAgo}) {
    final id = posts.length;
    final blog = random.nextInt(8);
    final topic = random.nextInt(4);
    final series = random.nextDouble() < 0.15;
    final vector = _unit([
      for (var i = 0; i < width; i++) topics[topic][i] + (random.nextDouble() - 0.5) * 0.6,
    ]);
    final post = PostFacts(
      id: id,
      blogId: blog,
      title: series ? 'Open thread ${id + 1}' : _letters(id),
      words: 400 + random.nextInt(3000),
      firstSeen: _now.subtract(Duration(days: daysAgo)),
      bodyVector: withVectors ? vector : null,
      titleVector: withVectors ? vector : null,
    );
    posts.add(post);
    truth[id] = 0.4 + blogQuality[blog] + (topic == 0 ? 0.3 : 0) - (series ? 0.2 : 0);
    return post;
  }

  /// Judged posts: values near the truth, a few rated (nearly exact).
  List<LatentValue> judge(int count) => [
    for (var i = 0; i < count; i++)
      () {
        final post = add(daysAgo: random.nextInt(90));
        final rated = random.nextDouble() < 0.3;
        final noise = rated ? 0.03 : 0.15;
        return LatentValue(
          postId: post.id,
          blogId: post.blogId,
          value: truth[post.id]! + (random.nextDouble() - 0.5) * 2 * noise,
          variance: rated ? ratingVariance : 0.06,
          source: rated ? ValueSource.rated : ValueSource.read,
        );
      }(),
  ];
}

/// A title of its own for each id ("ba", "bb", …): no two share a key.
String _letters(int id) {
  final out = StringBuffer();
  var n = id + 26;
  while (n > 0) {
    out.writeCharCode(97 + n % 26);
    n ~/= 26;
  }
  return out.toString();
}

double _correlation(List<double> a, List<double> b) {
  final n = a.length;
  final ma = a.reduce((x, y) => x + y) / n, mb = b.reduce((x, y) => x + y) / n;
  var cov = 0.0, va = 0.0, vb = 0.0;
  for (var i = 0; i < n; i++) {
    cov += (a[i] - ma) * (b[i] - mb);
    va += (a[i] - ma) * (a[i] - ma);
    vb += (b[i] - mb) * (b[i] - mb);
  }
  return cov / math.sqrt(va * vb);
}

void main() {
  group('features', () {
    test('series keys drop numbers, dates and punctuation', () {
      expect(seriesKey('Open Thread 312'), 'open thread');
      expect(seriesKey('Open Thread #313'), 'open thread');
      expect(seriesKey('Links for November 2026'), 'links for');
      expect(seriesKey('2026'), '');
    });

    test('a series is a key three posts of one blog share', () {
      final series = seriesOf([
        (blogId: 1, title: 'Open Thread 1'),
        (blogId: 1, title: 'Open Thread 2'),
        (blogId: 1, title: 'Open Thread 3'),
        (blogId: 1, title: 'Links for May'),
        (blogId: 1, title: 'Links for June'),
        (blogId: 2, title: 'Links for July'),
      ]);
      expect(series[1], {'open thread'});
      expect(series[2], isEmpty);
    });

    test('PCA finds the direction of most variance, whitened', () {
      final random = math.Random(4);
      final vectors = [
        for (var i = 0; i < 200; i++)
          Float32List.fromList([
            (random.nextDouble() - 0.5) * 10,
            (random.nextDouble() - 0.5) * 1,
            (random.nextDouble() - 0.5) * 0.001,
          ]),
      ];
      final pca = Pca.fit(vectors, keep: 3)!;
      // The third direction carries under 1% of the first's variance.
      expect(pca.size, 2);
      expect(pca.components.first[0].abs(), closeTo(1, 1e-3));
      final scores = [for (final v in vectors) pca.whitened(v)[0]];
      final variance = scores.map((x) => x * x).reduce((a, b) => a + b) / (scores.length - 1);
      expect(variance, closeTo(1, 0.05));
      expect(Pca.fit(vectors.sublist(0, minimumForPca - 1), keep: 3), isNull);
    });

    test('neighbours: the most similar judged posts, leaving one out', () {
      final neighbours = Neighbours.of({
        1: (vector: [1.0, 0.0], value: 0.9, variance: 0.001),
        2: (vector: [0.9, 0.1], value: 0.7, variance: 0.06),
        3: (vector: [-1.0, 0.0], value: 0.1, variance: 0.001),
      });
      final near = neighbours.near(Float64List.fromList([1, 0.05]))!;
      expect(near.closest, 1);
      expect(near.value, inInclusiveRange(0.7, 0.9));
      expect(neighbours.near(Float64List.fromList([1, 0]), except: 1)!.closest, 2);
      // Nothing points the same way as [0, -1] except nothing: no neighbour.
      expect(neighbours.near(Float64List.fromList([0, -1])), isNull);
    });
  });

  group('ranker', () {
    test('needs enough to go on', () {
      final world = World();
      final values = world.judge(minimumValues - 1);
      expect(Ranker.fit(values, world.posts, now: _now), isNull);
    });

    test('learns blogs, topics and series, and keeps content when it helps', () {
      final world = World();
      final values = world.judge(400);
      final fitted = Ranker.fit(values, world.posts, now: _now)!;
      expect(fitted.ranker.semantic, isTrue, reason: '${fitted.report}');
      final fresh = [for (var i = 0; i < 200; i++) world.add(daysAgo: 0)];
      final predicted = [for (final p in fresh) fitted.ranker.predict(p).mean];
      final truth = [for (final p in fresh) world.truth[p.id]!];
      expect(_correlation(predicted, truth), greaterThan(0.85));
      final series = fresh.firstWhere((p) => p.title.startsWith('Open'));
      expect(fitted.ranker.predict(series).terms[Term.series], lessThan(0));
    });

    test('without embeddings, ranks by blog, length and series', () {
      final world = World(withVectors: false);
      final values = world.judge(400);
      final fitted = Ranker.fit(values, world.posts, now: _now)!;
      expect(fitted.ranker.semantic, isFalse);
      final fresh = [for (var i = 0; i < 200; i++) world.add(daysAgo: 0)];
      final predicted = [for (final p in fresh) fitted.ranker.predict(p).mean];
      final truth = [for (final p in fresh) world.truth[p.id]!];
      // Topics are invisible now, so less is explained, but blogs still are.
      expect(_correlation(predicted, truth), greaterThan(0.4));
    });

    test('is less sure of a blog it has little on, and its draws scatter', () {
      final world = World();
      final values = world.judge(300);
      final ranker = Ranker.fit(values, world.posts, now: _now)!.ranker;
      final post = world.add(daysAgo: 0);
      final unknownBlog = PostFacts(
        id: -1,
        blogId: 99,
        title: post.title,
        words: post.words,
        firstSeen: post.firstSeen,
        bodyVector: post.bodyVector,
        titleVector: post.titleVector,
      );
      final known = ranker.predict(post);
      final unknown = ranker.predict(unknownBlog);
      expect(unknown.variance, greaterThan(known.variance));

      final random = math.Random(9);
      final draws = [
        for (var i = 0; i < 2000; i++) ranker.scoreWith(ranker.sampleWeights(random), post),
      ];
      final mean = draws.reduce((a, b) => a + b) / draws.length;
      final variance =
          draws.map((d) => (d - mean) * (d - mean)).reduce((a, b) => a + b) / draws.length;
      expect(mean, closeTo(known.mean, 4 * math.sqrt(known.variance / 2000) + 1e-3));
      expect(variance, closeTo(known.variance, known.variance * 0.15));
    });
  });

  test('rank correlation and area under the curve', () {
    expect(spearman([1, 2, 3, 4], [10, 20, 30, 40]), closeTo(1, 1e-12));
    expect(spearman([1, 2, 3, 4], [4, 3, 2, 1]), closeTo(-1, 1e-12));
    expect(spearman([1, 1, 2], [1, 1, 2]), closeTo(1, 1e-12));
    expect(areaUnderCurve([3, 4], [1, 2]), 1);
    expect(areaUnderCurve([1], [1]), 0.5);
  });

  test('a judged post is not its own nearest neighbour', () {
    final world = World();
    final values = world.judge(200);
    final ranker = Ranker.fit(values, world.posts, now: _now)!.ranker;
    for (final v in values.take(20)) {
      expect(ranker.predict(world.posts[v.postId]).closest, isNot(v.postId));
    }
  });
}
