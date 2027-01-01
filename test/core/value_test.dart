import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/read_time.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/value.dart';

final _seen = DateTime.utc(2026, 11, 1);
final _readTime = ReadTimeModel.prior();

/// A post of [words] words, opened [wait] after it arrived (or never), read
/// to [depth] for [minutes] minutes.
PostHistory history({
  int id = 1,
  int words = 1000,
  Duration? wait,
  double depth = 0,
  double minutes = 0,
  double? stars,
  List<int> shownAt = const [],
  Duration? queuedAfter,
  Duration? lastReadAfter,
  bool saved = false,
  bool turnedDown = false,
}) => PostHistory(
  postId: id,
  blogId: 1,
  title: 'Post $id',
  published: _seen,
  firstSeen: _seen,
  words: words,
  counts: ContentCounts.none,
  firstOpen: wait == null ? null : _seen.add(wait),
  depth: depth,
  activeTime: Duration(milliseconds: (minutes * 60000).round()),
  stars: stars,
  impressions: [for (final place in shownAt) (place: place, at: _seen)],
  firstQueued: queuedAfter == null ? null : _seen.add(queuedAfter),
  lastReading: lastReadAfter == null ? null : _seen.add(lastReadAfter),
  saved: saved,
  turnedDown: turnedDown,
);

/// The values [posts] have [later] after they were first seen.
List<LatentValue> valuesOf(List<PostHistory> posts, {Duration later = const Duration(days: 30)}) =>
    latentValues(posts, BehaviourModel.prior, Examination.even, _readTime, now: _seen.add(later));

/// Minutes the prior read time model expects for [words] words.
double expectedMinutes(int words) =>
    _readTime.estimate(words: words, counts: ContentCounts.none, blogId: 1).inMilliseconds / 60000;

void main() {
  test('stars and the 0 to 1 scale', () {
    expect(starsToValue(0.5), 0);
    expect(starsToValue(5), 1);
    expect(valueToStars(starsToValue(3.5)), 3.5);
    expect(valueToStars(0.52), 3); // 2.84 stars
    expect(valueToStars(-1), 0.5);
  });

  test('behaviour: completion, dwell capped at 1.5 times the estimate, eagerness', () {
    final t = expectedMinutes(1000);
    final b = Behaviour.of(
      history(wait: const Duration(days: 3), depth: 0.8, minutes: t * 3),
      _readTime,
      const Duration(days: 3),
    );
    expect(b.completion, 0.8);
    expect(b.dwell, 1);
    expect(b.eagerness, closeTo(math.exp(-1), 1e-9));
    final half = Behaviour.of(
      history(wait: Duration.zero, minutes: t * 0.75),
      _readTime,
      const Duration(days: 3),
    );
    expect(half.dwell, closeTo(0.5, 1e-3));
    expect(half.eagerness, 1);
  });

  test('too few ratings: the prior', () {
    final few = [
      for (var i = 0; i < minimumRatedForFit - 1; i++)
        history(id: i, wait: Duration.zero, depth: 1, stars: 4),
    ];
    expect(BehaviourModel.fit(few, _readTime), same(BehaviourModel.prior));
  });

  test('before any ratings, finishing a post says it was fine, not that you loved it', () {
    final t = expectedMinutes(1000);
    double stars({required double depth, required double minutes, Duration wait = Duration.zero}) =>
        valueToStars(valuesOf([history(wait: wait, depth: depth, minutes: minutes)]).single.value);

    expect(stars(depth: 1, minutes: t), 3);
    expect(stars(depth: 0.5, minutes: t / 2), 1.5);
    expect(stars(depth: 0.2, minutes: t / 5), 1);
    // Neither lingering over it nor opening it at once makes it a favorite.
    expect(stars(depth: 1, minutes: t * 3), 3);
    expect(stars(depth: 1, minutes: t, wait: const Duration(days: 6)), 3);
  });

  test('recovers how reading predicts ratings, and the time scale', () {
    final random = math.Random(5);
    final t = expectedMinutes(1000);
    final posts = <PostHistory>[];
    for (var i = 0; i < 300; i++) {
      final depth = random.nextDouble();
      // Never less time than getting that far takes.
      final dwellRatio = 0.35 + random.nextDouble() * 1.15;
      final waitDays = random.nextDouble() * 4;
      final value =
          0.1 +
          0.6 * depth +
          0.2 * (dwellRatio / 1.5) +
          0.1 * math.exp(-waitDays / 1) +
          (random.nextDouble() - 0.5) * 0.1;
      posts.add(
        history(
          id: i,
          wait: Duration(minutes: (waitDays * 1440).round()),
          depth: depth,
          minutes: dwellRatio * t,
          // Real ratings are half stars.
          stars: valueToStars(value),
        ),
      );
    }
    final model = BehaviourModel.fit(posts, _readTime);
    expect(model.tau, const Duration(days: 1));
    expect(model.weights[1], closeTo(0.6, 0.05));
    expect(model.weights[2], closeTo(0.2, 0.05));
    expect(model.weights[3], closeTo(0.1, 0.05));
    // Noise of 0.1 wide uniform (variance 0.1²/12) plus rounding, with the
    // prior's variance mixed in as if from ten more ratings.
    const noise = 0.1 * 0.1 / 12 + ratingVariance;
    final pooled =
        (300 * noise + minimumRatedForFit * BehaviourModel.prior.variance) /
        (300 + minimumRatedForFit);
    expect(model.variance, closeTo(pooled, 0.0015));
    expect(BehaviourModel.fromJson(model.toJson()).weights, model.weights);
  });

  test('examination falls with the row, relative to the top, never rising', () {
    final random = math.Random(2);
    final posts = <PostHistory>[];
    var id = 0;
    for (var visit = 0; visit < 200; visit++) {
      for (var place = 0; place < 15; place++) {
        final opened = random.nextDouble() < 0.4 / (1 + place);
        posts.add(history(id: id++, wait: opened ? Duration.zero : null, shownAt: [place]));
      }
    }
    final examination = Examination.fit(posts);
    expect(examination.at(0), 1);
    expect(examination.at(1), closeTo(0.5, 0.15));
    expect(examination.at(14), lessThan(0.2));
    for (var place = 1; place < 30; place++) {
      expect(examination.at(place), lessThanOrEqualTo(examination.at(place - 1)));
    }
    expect(Examination.fit(const []).at(10), 1);
  });

  test('latent values: ratings dominate, skips are weak zeros', () {
    final values = latentValues(
      [
        history(id: 1, wait: Duration.zero, depth: 1, minutes: 5, stars: 5),
        history(id: 2, wait: Duration.zero, depth: 0.5, minutes: 2),
        history(id: 3, shownAt: [0]),
        history(id: 4, shownAt: [25]),
        history(id: 5, stars: 2),
      ],
      BehaviourModel.prior,
      const Examination([1, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.1]),
      _readTime,
      now: _seen.add(const Duration(days: 30)),
    );
    final byId = {for (final v in values) v.postId: v};
    expect(byId[1]!.value, closeTo(1, 0.02));
    expect(byId[1]!.variance, lessThan(ratingVariance));
    expect(byId[1]!.source, ValueSource.rated);
    expect(byId[2]!.variance, BehaviourModel.prior.variance);
    expect(byId[2]!.source, ValueSource.read);
    expect(byId[3]!.value, 0);
    expect(byId[3]!.variance, skipVariance);
    expect(byId[4]!.variance, closeTo(skipVariance / 0.1, 1e-12));
    expect(byId[5]!.value, starsToValue(2));
  });

  group('what says nothing about your taste', () {
    test('jumping to the end is not reading to the end', () {
      final t = expectedMinutes(2000);
      Behaviour read(double minutes) => Behaviour.of(
        history(words: 2000, wait: Duration.zero, depth: 1, minutes: minutes),
        _readTime,
        const Duration(days: 3),
      );
      expect(read(t * 0.02).completion, closeTo(0.06, 1e-3));
      expect(read(t * 0.5).completion, 1, reason: 'a fast reader still finished it');
    });

    test('a two-line post does not count as loved for taking seconds', () {
      final brief = Behaviour.of(
        history(words: 10, wait: Duration.zero, depth: 1, minutes: 6 / 60),
        _readTime,
        const Duration(days: 3),
      );
      expect(brief.dwell, lessThan(0.2));
    });

    test('a misclick is not evidence, though a rating with it is', () {
      expect(
        valuesOf([
          history(wait: Duration.zero, minutes: 3 / 60, shownAt: [0]),
        ]),
        isEmpty,
      );
      final rated = valuesOf([history(wait: Duration.zero, minutes: 3 / 60, stars: 5)]).single;
      expect(rated.value, 1);
    });

    test('a post turned down counts at once, ten times as surely as one passed over', () {
      final turnedDown = history(shownAt: [0], turnedDown: true);
      final value = valuesOf([turnedDown], later: Duration.zero).single;
      expect(value.value, 0);
      expect(value.variance, closeTo(skipVariance / 10, 0.001));
      expect(value.source, ValueSource.turnedDown);
      final readAfterAll = history(
        wait: Duration.zero,
        minutes: expectedMinutes(1000),
        depth: 1,
        turnedDown: true,
      );
      expect(valuesOf([readAfterAll]).single.source, ValueSource.read);
    });

    test('a post counts as passed over only after a day', () {
      final seen = history(shownAt: [0]);
      expect(valuesOf([seen], later: const Duration(hours: 3)), isEmpty);
      expect(valuesOf([seen], later: const Duration(days: 2)).single.source, ValueSource.skipped);
    });

    test('a half-read post counts only once left alone for a day', () {
      final started = history(
        wait: Duration.zero,
        depth: 0.4,
        minutes: 2,
        lastReadAfter: const Duration(days: 5),
      );
      expect(valuesOf([started], later: const Duration(days: 5, hours: 3)), isEmpty);
      expect(valuesOf([started], later: const Duration(days: 7)).single.source, ValueSource.read);
      final finished = history(wait: Duration.zero, depth: 1, minutes: 4);
      expect(valuesOf([finished], later: const Duration(hours: 1)), hasLength(1));
    });

    test('a post put aside, in a tab behind or saved, was not passed over', () {
      expect(
        valuesOf([
          history(shownAt: [0], queuedAfter: Duration.zero),
        ]),
        isEmpty,
      );
      expect(
        valuesOf([
          history(shownAt: [0], saved: true),
        ]),
        isEmpty,
      );
      expect(
        valuesOf([history(wait: Duration.zero, depth: 0.4, minutes: 2, saved: true)]),
        isEmpty,
      );
    });
  });

  group('days passed over', () {
    DateTime at({int day = 0, int hour = 0}) => _seen.add(Duration(days: day, hours: hour));

    PostHistory shown(
      List<DateTime> times, {
      int place = 0,
      DateTime? firstOpen,
      DateTime? firstQueued,
      bool saved = false,
    }) => PostHistory(
      postId: 1,
      blogId: 1,
      title: '',
      published: _seen,
      firstSeen: _seen,
      words: 1000,
      counts: ContentCounts.none,
      firstOpen: firstOpen,
      firstQueued: firstQueued,
      saved: saved,
      depth: 0,
      activeTime: Duration.zero,
      stars: null,
      impressions: [for (final time in times) (place: place, at: time)],
    );

    double passedOver(
      PostHistory post, {
      Examination examination = Examination.even,
      int day = 9,
    }) => daysPassedOver(post, examination, at(day: day));

    test('each day counts once, however often you came back to Home', () {
      expect(passedOver(shown([])), 0);
      expect(passedOver(shown([at(), at(hour: 2), at(hour: 5)])), 1);
      expect(passedOver(shown([at(), at(day: 1), at(day: 2), at(day: 2, hour: 3)])), 3);
    });

    test('a showing counts only once it is a day old', () {
      final post = shown([at(), at(day: 1, hour: 1)]);
      expect(passedOver(post, day: 0), 0);
      expect(passedOver(post, day: 1), 1);
      expect(passedOver(post, day: 2), 1);
      expect(passedOver(post, day: 3), 2);
    });

    test('a row you seldom look at counts for less', () {
      const examination = Examination([1, 1, 1, 1, 1, 1, 1, 0.5]);
      expect(passedOver(shown([at()], place: 30), examination: examination), 0.5);
      // Shown twice in a day: the chance you looked either time.
      expect(passedOver(shown([at(), at(hour: 2)], place: 30), examination: examination), 0.75);
    });

    test('a post you picked or saved was not passed over, though until then it was', () {
      final times = [at(), at(day: 1)];
      expect(passedOver(shown(times, saved: true)), 0);
      expect(passedOver(shown(times, firstQueued: at(day: 4))), 0);
      final opened = shown(times, firstOpen: at(day: 4));
      expect(passedOver(opened), 0);
      expect(passedOver(opened, day: 3), 2);
    });
  });

  test('eagerness counts from seeing the post to picking it, not to getting round to it', () {
    final b = Behaviour.of(
      history(wait: const Duration(days: 6), queuedAfter: Duration.zero, minutes: 3, shownAt: [0]),
      _readTime,
      const Duration(days: 3),
    );
    expect(b.eagerness, 1);
  });

  test('a post shown on several visits was picked from the last of them only', () {
    DateTime day(int n) => _seen.add(Duration(days: n));
    final post = PostHistory(
      postId: 1,
      blogId: 1,
      title: '',
      published: _seen,
      firstSeen: _seen,
      words: 1000,
      counts: ContentCounts.none,
      firstOpen: day(2).add(const Duration(minutes: 1)),
      depth: 0,
      activeTime: Duration.zero,
      stars: null,
      impressions: [for (var n = 0; n < 4; n++) (place: n, at: day(n))],
    );
    expect(
      [for (final s in post.showings) (s.place, s.picked)],
      [(0, false), (1, false), (2, true)],
    );
  });
}
