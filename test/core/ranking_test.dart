import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/features.dart';
import 'package:larder/core/home.dart';
import 'package:larder/core/ranker.dart';
import 'package:larder/core/ranking.dart';
import 'package:larder/core/read_time.dart';
import 'package:larder/core/reasons.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/value.dart';

final _now = DateTime.utc(2026, 12, 16);

/// Four blogs of thirty posts each over two months: blog 0's you rate five
/// stars, blog 1's you read and rate three, blogs 2 and 3 you pass over. Then
/// one new post from each, today.
({List<PostHistory> history, List<PostFacts> posts, List<PostFacts> fresh}) _world() {
  final random = math.Random(7);
  final history = <PostHistory>[];
  final posts = <PostFacts>[];
  for (var i = 0; i < 120; i++) {
    final blog = i % 4;
    final seen = _now.subtract(Duration(hours: 6 + random.nextInt(24 * 60)));
    final facts = PostFacts(
      id: i,
      blogId: blog,
      title: 'Post ${String.fromCharCode(97 + i % 26)}${i ~/ 26}',
      words: 800 + random.nextInt(800),
      firstSeen: seen,
    );
    posts.add(facts);
    final opened = blog < 2;
    history.add(
      PostHistory(
        postId: i,
        blogId: blog,
        title: facts.title,
        published: seen,
        firstSeen: seen,
        words: facts.words,
        counts: ContentCounts.none,
        firstOpen: opened ? seen.add(const Duration(hours: 2)) : null,
        depth: opened ? 1 : 0,
        activeTime: opened ? Duration(minutes: facts.words ~/ 238) : Duration.zero,
        stars: switch (blog) {
          0 => 5,
          1 => 3,
          _ => null,
        },
        impressions: [(place: random.nextInt(6), at: seen.add(const Duration(hours: 1)))],
      ),
    );
  }
  final fresh = [
    for (var blog = 0; blog < 4; blog++)
      PostFacts(id: 1000 + blog, blogId: blog, title: 'New $blog', words: 1200, firstSeen: _now),
  ];
  return (history: history, posts: [...posts, ...fresh], fresh: fresh);
}

void main() {
  final world = _world();
  final ranking = Ranking.fit(
    history: world.history,
    posts: world.posts,
    readTime: ReadTimeModel.prior(),
    candidates: [for (final p in world.fresh) p.id],
    now: _now,
  )!;
  final facts = {for (final p in world.posts) p.id: p};

  test('fitted, with the fresh posts predicted already', () {
    for (final p in world.fresh) {
      expect(ranking.predictions, contains(p.id));
    }
  });

  test('Home: posts from blogs you like claim more, and a claim fades with age', () {
    final fresh = [for (final p in world.fresh) facts[p.id]!];
    HomeCandidate candidate(int blog, {Duration age = Duration.zero}) {
      final post = fresh.firstWhere((p) => p.blogId == blog);
      // The mean of many draws: one draw is noisy by design.
      return ranking
          .homeCandidates([post], {post.id: age}, const {}, const {}, math.Random(0), now: _now)
          .single;
    }

    expect(candidate(0).claim, greaterThan(candidate(1).claim));
    expect(candidate(1).claim, greaterThan(candidate(2).claim));
    expect(candidate(0, age: const Duration(days: 30)).claim, lessThan(candidate(0).claim));
    // Only blog 0's post is good enough to come through from a Quiet blog.
    expect(candidate(0).passesQuietBar, isTrue);
    expect(candidate(2).passesQuietBar, isFalse);
  });

  test('Home: luck moves the drawn claim of a post, never its claim', () {
    final post = world.fresh.first;
    final draws = [
      for (var seed = 0; seed < 20; seed++)
        ranking
            .homeCandidates([post], const {}, const {}, const {}, math.Random(seed), now: _now)
            .single,
    ];
    expect({for (final draw in draws) draw.claim}, {ranking.predict(post).mean});
    expect({for (final draw in draws) draw.drawnClaim}, hasLength(greaterThan(1)));
  });

  test('Home: the more often a blog posts, the less each of its posts claims', () {
    final post = world.fresh.first;
    double claim(double postsPerWeek) => ranking
        .homeCandidates(
          [post],
          const {},
          const {},
          {post.blogId: postsPerWeek},
          math.Random(0),
          now: _now,
        )
        .single
        .claim;
    expect(claim(7) / claim(0), closeTo(0.59, 0.01));
    expect(claim(350) / claim(0), closeTo(0.23, 0.01));
  });

  test('Home: a post loses some of its claim each day you pass it over', () {
    final post = world.fresh.first;
    double claim({required int daysShown}) {
      final firstShown = _now.subtract(const Duration(days: 20));
      final history = PostHistory(
        postId: post.id,
        blogId: post.blogId,
        title: post.title,
        published: firstShown,
        firstSeen: firstShown,
        words: post.words,
        counts: ContentCounts.none,
        firstOpen: null,
        depth: 0,
        activeTime: Duration.zero,
        stars: null,
        impressions: [
          for (var day = 0; day < daysShown; day++)
            (place: 0, at: firstShown.add(Duration(days: day))),
        ],
      );
      return ranking
          .homeCandidates([post], const {}, {post.id: history}, const {}, math.Random(0), now: _now)
          .single
          .claim;
    }

    final fresh = claim(daysShown: 0);
    expect(claim(daysShown: 1), closeTo(fresh * keptPerDayPassedOver, 1e-9));
    expect(claim(daysShown: 3), closeTo(fresh * math.pow(keptPerDayPassedOver, 3), 1e-9));
  });

  group('reasons', () {
    Prediction prediction(double mean, Map<Term, double> terms) =>
        Prediction(mean: mean, variance: 0.01, postVariance: 0.01, terms: terms, closest: null);

    test('stars, then the part that moved it most their way', () {
      expect(starsText(3.5), '3½');
      expect(starsText(4), '4');
      expect(starsText(0.5), '½');
      final down = prediction(0.2, {Term.blog: -0.05, Term.series: -0.2, Term.topic: 0.1});
      expect(note(down), '≈ 1½★ · one of a series');
      final up = prediction(0.8, {Term.blog: 0.25, Term.series: -0.2});
      expect(note(up), '≈ 4★ · you read this blog more than most');
    });

    test('low stars never get a reason for liking it, nor high ones for not', () {
      expect(note(prediction(0.2, {Term.blog: 0.2})), '≈ 1½★');
      expect(note(prediction(0.8, {Term.series: -0.2})), '≈ 4★');
    });

    test('in between, or nothing standing out: only the stars', () {
      expect(note(prediction(0.45, {Term.blog: 0.3})), '≈ 2½★'); // 2.53 stars
      expect(note(prediction(0.8, {Term.blog: 0.01})), '≈ 4★');
    });

    group('on Home', () {
      String? why(
        Map<Term, double> terms, {
        WonBy wonBy = WonBy.claim,
        double postsPerWeek = 7,
        Duration age = const Duration(days: 5),
        Neighbour? closest,
      }) => homeReason(
        wonBy: wonBy,
        prediction: prediction(0.4, terms),
        age: age,
        postsPerWeek: postsPerWeek,
        usualPostsPerWeek: 7,
        closest: closest,
      );

      test('a pin or a turn, whatever the ranker expects', () {
        expect(why({Term.blog: 0.2}, wonBy: WonBy.pin), 'pinned');
        expect(why({Term.blog: 0.2}, wonBy: WonBy.turn), 'giving this blog a turn');
      });

      test('what raised the claim most: a part of the prediction, or posting less', () {
        const monthly = 0.25;
        expect(why({Term.topic: 0.2, Term.blog: 0.1}), 'on topics you read');
        // 0.4 is 1.1 times what it would be without the blog's part; posting
        // monthly, against daily, is worth 1.6 times.
        expect(why({Term.blog: 0.04}, postsPerWeek: monthly), 'posts less than most');
        expect(why({Term.blog: 0.3}, postsPerWeek: monthly), 'you read this blog more than most');
      });

      test('like a post you read or rated well, but never like one you passed over', () {
        Neighbour neighbour(ValueSource source, [double? stars]) =>
            Neighbour(title: 'Links', source: source, stars: stars);
        String? like(Neighbour closest) => why({Term.similar: 0.2}, closest: closest);
        expect(like(neighbour(ValueSource.read)), 'like a post you read');
        expect(like(neighbour(ValueSource.rated, 4.5)), 'like a post you rated 4½★');
        expect(like(neighbour(ValueSource.rated, 1)), 'on topics you read');
        expect(like(neighbour(ValueSource.skipped)), 'on topics you read');
      });

      test('nothing raised it: that it is new, if it is', () {
        expect(why({Term.blog: -0.2}, age: const Duration(hours: 3)), "because it's new");
        expect(why({Term.blog: -0.2}), isNull);
      });
    });

    test('a similar post is named, with what you did with it', () {
      expect(
        reason(
          prediction(0.85, {Term.similar: 0.3}),
          closest: const Neighbour(title: 'The liver', source: ValueSource.rated, stars: 4.5),
        ),
        'like “The liver”, which you rated 4½★',
      );
      expect(
        reason(
          prediction(0.1, {Term.similar: -0.3}),
          closest: const Neighbour(title: 'Links for October', source: ValueSource.skipped),
        ),
        'like “Links for October”, which you didn\'t open',
      );
    });
  });
}
