import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/read_time.dart';
import 'package:larder/core/store.dart';

/// A reading of [words] words that took [minutes], read through.
ReadingRecord reading(
  int words,
  double minutes, {
  int blogId = 1,
  ContentCounts counts = ContentCounts.none,
  double depth = 1,
}) => ReadingRecord(
  postId: 0,
  blogId: blogId,
  words: words,
  counts: counts,
  depth: depth,
  activeTime: Duration(milliseconds: (minutes * 60000).round()),
);

/// Readings by someone who reads [wpm] words a minute, blog 2 taking
/// e^[slowBlog] times longer, each picture-count step adding [pictureEffect],
/// with log-normal noise of spread [noise].
List<ReadingRecord> simulate({
  required double wpm,
  double slowBlog = 0,
  double pictureEffect = 0,
  double noise = 0.2,
  int count = 150,
  int seed = 1,
}) {
  final random = math.Random(seed);
  double normal() {
    // Box–Muller.
    final u = 1 - random.nextDouble(), v = random.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
  }

  return [
    for (var i = 0; i < count; i++)
      () {
        final words = 300 + random.nextInt(4000);
        final blogId = 1 + i % 2;
        final pictures = random.nextInt(8);
        final logMinutes =
            math.log(words / wpm) +
            (blogId == 2 ? slowBlog : 0) +
            pictureEffect * math.log(1 + pictures) +
            noise * normal();
        return reading(
          words,
          math.exp(logMinutes),
          blogId: blogId,
          counts: ContentCounts(pictures: pictures),
        );
      }(),
  ];
}

void main() {
  test('with nothing read, 238 words a minute', () {
    final model = ReadTimeModel.fit(const []);
    expect(model.wordsPerMinute, closeTo(238, 1e-9));
    final estimate = model.estimate(words: 2380, counts: ContentCounts.none, blogId: 1);
    expect(estimate.inSeconds, closeTo(600, 1));
  });

  test('learns your speed, a slow blog and what pictures add', () {
    final model = ReadTimeModel.fit(simulate(wpm: 320, slowBlog: 0.4, pictureEffect: 0.15));
    // Blog 1 is the reference; μ and the blog effects share a level, so the
    // speed is read off blog 1's estimate.
    final blog1 = model.estimate(words: 3200, counts: ContentCounts.none, blogId: 1);
    expect(blog1.inMilliseconds / 60000, closeTo(10, 0.8));
    expect(model.blogs[2]! - model.blogs[1]!, closeTo(0.4, 0.1));
    expect(model.beta[0], closeTo(0.15, 0.06));
    expect(model.sigma, closeTo(0.2, 0.06));
  });

  test('one slow reading moves a new blog only part of the way', () {
    final data = [
      ...simulate(wpm: 238, count: 60),
      reading(2380, 20, blogId: 9), // twice as long as expected
    ];
    final b = ReadTimeModel.fit(data).blogs[9]!;
    expect(b, greaterThan(0));
    expect(b, lessThan(math.log(2)));
  });

  test('skims, posts left open and unfinished posts are not reading times', () {
    final clean = simulate(wpm: 300, count: 80);
    final noisy = [
      ...clean,
      // The active clock already stops half a minute after you stop, so what
      // is left for this rule is the rare reading far off: 10x, 1/20.
      for (var i = 0; i < 20; i++) reading(3000, 100), // left open
      for (var i = 0; i < 20; i++) reading(3000, 0.5), // skimmed
      for (var i = 0; i < 20; i++) reading(3000, 30, depth: 0.5), // not finished
    ];
    expect(
      ReadTimeModel.fit(noisy).wordsPerMinute,
      closeTo(ReadTimeModel.fit(clean).wordsPerMinute, 1e-6),
    );
  });

  test('skimming many of the posts you finish leaves the estimates alone', () {
    for (final wpm in [180.0, 238.0, 400.0]) {
      final readings = simulate(wpm: wpm);
      final withSkims = [
        for (final (i, r) in readings.indexed)
          // Every third one, three and a half times as fast.
          i % 3 == 0 ? reading(r.words, r.activeTime.inMilliseconds / 60000 / 3.5) : r,
      ];
      Duration estimate(List<ReadingRecord> records) =>
          ReadTimeModel.fit(records).estimate(words: 2000, counts: ContentCounts.none, blogId: 1);
      final skimmed = estimate(withSkims).inSeconds / estimate(readings).inSeconds;
      expect(skimmed, closeTo(1, 0.08), reason: '$wpm words a minute');
    }
  });

  test('rows show whole minutes, at least one', () {
    final model = ReadTimeModel.prior();
    Post post(int words) => Post(
      id: 1,
      blogId: 1,
      blogTitle: 'A',
      title: 'A',
      url: null,
      published: DateTime.utc(2026),
      wordCount: words,
    );
    expect(model.minutes(post(10)), 1);
    expect(model.minutes(post(2380)), 10);
  });

  test('survives being saved', () {
    final model = ReadTimeModel.fit(simulate(wpm: 280, slowBlog: 0.2));
    final copy = ReadTimeModel.fromJson(model.toJson());
    expect(copy.wordsPerMinute, model.wordsPerMinute);
    expect(copy.blogs, model.blogs);
    expect(copy.beta, model.beta);
    expect(copy.readings, model.readings);
  });
}
