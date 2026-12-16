// Times a ranker fit at the scale of years of use, to check it suits running
// on another isolate at startup and after reading (PLAN.md §5):
//
//     dart compile exe tool/benchmark_ranker.dart -o build/benchmark_ranker
//     build/benchmark_ranker
//
// 10,000 posts from 100 blogs, embedded at gte-small's width (384), of which
// 3,000 have a value. Random numbers: speed does not depend on them.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:larder/core/features.dart';
import 'package:larder/core/ranker.dart';
import 'package:larder/core/value.dart';

const posts = 10000, judged = 3000, blogs = 100, width = 384;

void main() {
  final random = Random(1);
  final now = DateTime.utc(2026, 12, 16);
  Float32List vector() {
    final v = Float32List(width);
    for (var i = 0; i < width; i++) {
      v[i] = random.nextDouble() - 0.5 + (i < 20 ? random.nextDouble() * 2 : 0);
    }
    return v;
  }

  final facts = [
    for (var id = 0; id < posts; id++)
      PostFacts(
        id: id,
        blogId: random.nextInt(blogs),
        title: 'Post $id',
        words: 300 + random.nextInt(4000),
        firstSeen: now.subtract(Duration(hours: random.nextInt(24 * 700))),
        titleVector: vector(),
        bodyVector: vector(),
      ),
  ];
  final values = [
    for (var id = 0; id < judged; id++)
      LatentValue(
        postId: id,
        blogId: facts[id].blogId,
        value: random.nextDouble(),
        variance: 0.06,
        source: id.isEven ? ValueSource.read : ValueSource.skipped,
      ),
  ];
  final watch = Stopwatch()..start();
  final fitted = Ranker.fit(values, facts, now: now)!;
  stdout.writeln('fit: ${watch.elapsedMilliseconds} ms (${fitted.report['hyperparameters']})');
  watch
    ..reset()
    ..start();
  for (final post in facts.take(1000)) {
    fitted.ranker.predict(post);
  }
  stdout.writeln('1000 predictions: ${watch.elapsedMilliseconds} ms');
}
