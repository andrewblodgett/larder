import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/features.dart';
import 'package:larder/core/ranker.dart';
import 'package:larder/core/ranking.dart';
import 'package:larder/core/read_time.dart';
import 'package:larder/core/reasons.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/value.dart';

final _now = DateTime.utc(2026, 12, 16);

Blog _blog(int id, {Level level = Level.normal}) => Blog(
  id: id,
  feedUrl: Uri.parse('https://$id.example/feed'),
  title: 'Blog $id',
  siteUrl: null,
  level: level,
  lastFetch: null,
  lastPost: _now,
  error: null,
  followed: DateTime.utc(2026),
);

Post _post(PostFacts facts, {bool read = false, DateTime? published}) => Post(
  id: facts.id,
  blogId: facts.blogId,
  blogTitle: 'Blog ${facts.blogId}',
  title: facts.title,
  url: null,
  published: published ?? facts.firstSeen,
  wordCount: facts.words,
  read: read,
);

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

  test('blogs you like score higher; a blog with nothing unread scores 0', () {
    final latest = {
      for (final p in world.fresh) p.blogId: [_post(p)],
    };
    final scores = ranking.blogScores(latest, facts, now: _now);
    expect(scores[0], greaterThan(scores[1]!));
    expect(scores[1], greaterThan(scores[2]!));
    expect(scores[1], greaterThan(scores[3]!));
    final allRead = {
      0: [_post(world.fresh[0], read: true)],
    };
    expect(ranking.blogScores(allRead, facts, now: _now)[0], 0);
  });

  test('a claim fades with age', () {
    final prediction = ranking.predictions[world.fresh[0].id]!;
    expect(
      ranking.claim(prediction, const Duration(days: 30)),
      lessThan(ranking.claim(prediction, Duration.zero)),
    );
  });

  test('a Quiet blog comes through only with a post over the bar', () {
    final latest = {
      for (final p in world.fresh) p.blogId: [_post(p)],
    };
    final blogs = [_blog(0, level: Level.quiet), _blog(2, level: Level.quiet), _blog(1)];
    final through = ranking.throughQuiet(blogs, latest, facts);
    expect(through, {world.fresh[0].id});
  });

  test('picks: above average only, at most two a blog, at most a dozen', () {
    final candidates = [
      for (var i = 0; i < 40; i++)
        PostFacts(
          id: 2000 + i,
          blogId: i % 4,
          title: 'Candidate $i',
          words: 500 + i * 50,
          firstSeen: _now,
        ),
    ];
    final picks = ranking.picks(candidates, math.Random(1));
    // Blogs 2 and 3 you pass over: their posts are below an average post.
    // Blogs 0 and 1 give two each.
    expect(picks, hasLength(4));
    final blogs = [for (final id in picks) (id - 2000) % 4];
    expect(blogs.toSet(), {0, 1});
    expect(blogs.where((b) => b == 0), hasLength(picksPerBlog));
    final many = [
      for (var i = 0; i < 200; i++)
        PostFacts(id: 3000 + i, blogId: 10 + i, title: 'Other $i', words: 900, firstSeen: _now),
    ];
    expect(ranking.picks(many, math.Random(1)).length, lessThanOrEqualTo(picksCount));
  });

  group('reasons', () {
    Prediction prediction(double mean, Map<Term, double> terms) =>
        Prediction(mean: mean, variance: 0.01, terms: terms, closest: null);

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
