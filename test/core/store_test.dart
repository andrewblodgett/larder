import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/refresh.dart';
import 'package:larder/core/store.dart';
import 'package:sqlite3/sqlite3.dart';

ParsedPost post(String guid, {String title = 'A post', DateTime? published, String html = ''}) =>
    ParsedPost(
      guid: guid,
      title: title,
      url: Uri.parse('https://example.com/$guid'),
      published: published,
      html: html,
    );

ParsedFeed feed(List<ParsedPost> posts) =>
    ParsedFeed(title: 'Alice', siteUrl: Uri.parse('https://example.com/'), posts: posts);

void main() {
  late Store store;
  final feedUrl = Uri.parse('https://example.com/feed');
  final now = DateTime.utc(2026, 12, 16, 12);

  setUp(() => store = Store.inMemory());
  tearDown(() => store.close());

  /// Every post of the only blog.
  List<Post> allPosts() => store.postsOf(store.blogs().single.id);

  test('adding a blog saves its posts, once', () {
    final id = store.addBlog(
      feedUrl,
      feed([post('a', published: now.subtract(const Duration(days: 1)))]),
      now: now,
    );
    expect(store.addBlog(feedUrl, feed([]), now: now), id);
    expect(store.blogs().single.title, 'Alice');
    expect(allPosts().single.blogTitle, 'Alice');
  });

  test('saving again updates a post in place and counts only new ones', () {
    final id = store.addBlog(feedUrl, feed([post('a', title: 'Teh post')]), now: now);
    final firstId = allPosts().single.id;
    final added = store.savePosts(id, [post('a', title: 'The post'), post('b')], now: now);
    expect(added, 1);
    final a = allPosts().firstWhere((p) => p.id == firstId);
    expect(a.title, 'The post');
  });

  test('a post without a date is dated when first seen, and stays there', () {
    final id = store.addBlog(feedUrl, feed([post('a')]), now: now);
    store.savePosts(id, [post('a')], now: now.add(const Duration(days: 3)));
    expect(allPosts().single.published, now);
  });

  test('a blog\'s posts are newest first, with words counted', () {
    store.addBlog(
      feedUrl,
      feed([
        post('old', published: DateTime.utc(2026, 1, 1), html: '<p>one two three</p>'),
        post('new', published: DateTime.utc(2026, 12, 1)),
      ]),
      now: now,
    );
    final posts = allPosts();
    expect(posts.map((p) => p.title), ['A post', 'A post']);
    expect(posts.first.published, DateTime.utc(2026, 12, 1));
    expect(posts.last.wordCount, 3);
  });

  test('the last post date stands in for an unread count', () {
    store.addBlog(feedUrl, feed([post('a', published: DateTime.utc(2026, 12, 10))]), now: now);
    expect(store.blogs().single.lastPost, DateTime.utc(2026, 12, 10));
  });

  test('a failure is remembered until the next success', () {
    final id = store.addBlog(feedUrl, feed([]), now: now);
    store.failed(id, error: 'timed out', retryAfter: now.add(backoff(1)));
    expect(store.blogs().single.error, 'timed out');
    expect(store.feedStates().single.failures, 1);
    store.refreshed(id, at: now, etag: '"v2"');
    expect(store.blogs().single.error, isNull);
    expect(store.feedStates().single.etag, '"v2"');
  });

  test('backoff doubles from half an hour, up to a day', () {
    expect(backoff(1), const Duration(minutes: 30));
    expect(backoff(2), const Duration(hours: 1));
    expect(backoff(4), const Duration(hours: 4));
    expect(backoff(20), const Duration(hours: 24));
  });

  group('milestone 3', () {
    late int alice, bob;
    setUp(() {
      alice = store.addBlog(
        feedUrl,
        feed([
          for (var day = 1; day <= 4; day++)
            post('a$day', title: 'Alice $day', published: DateTime.utc(2026, 12, day)),
        ]),
        now: now,
      );
      bob = store.addBlog(
        Uri.parse('https://bob.example/feed'),
        ParsedFeed(
          title: 'Bob',
          siteUrl: null,
          posts: [post('b1', title: 'Bob 1', published: DateTime.utc(2026, 12, 10))],
        ),
        now: now,
      );
    });

    test('each blog\'s newest few posts, newest first', () {
      final latest = store.latestPosts(perBlog: 3);
      expect(latest[alice]!.map((p) => p.title), ['Alice 4', 'Alice 3', 'Alice 2']);
      expect(latest[bob]!.map((p) => p.title), ['Bob 1']);
    });

    test('a blog with no posts is not in the latest posts', () {
      final empty = store.addBlog(
        Uri.parse('https://empty.example/feed'),
        ParsedFeed(title: 'Empty', siteUrl: null, posts: const []),
        now: now,
      );
      expect(store.latestPosts().containsKey(empty), isFalse);
    });

    test('a post is read once opened, everywhere it shows', () {
      final first = store.postsOf(alice).last;
      expect(first.read, isFalse);
      store.recordOpen(first.id, at: now);
      expect(store.post(first.id)!.read, isTrue);
      expect(store.postsOf(alice).where((p) => p.read).map((p) => p.id), [first.id]);
      expect(store.latestPosts()[alice]!.any((p) => p.read), isFalse); // it is not in the 3
    });

    test('levels are kept', () {
      expect(store.blog(bob)!.level, Level.normal);
      store.setLevel(bob, Level.quiet);
      expect(store.blog(bob)!.level, Level.quiet);
    });

    test('unsubscribing takes the posts and what you did with them along', () {
      store.recordOpen(store.postsOf(alice).first.id, at: now);
      store.removeBlog(alice);
      expect(store.blog(alice), isNull);
      expect(store.latestPosts().keys, [bob]);
    });
  });

  group('milestone 4', () {
    late int blog;
    late int postId;
    setUp(() {
      blog = store.addBlog(feedUrl, feed([post('a', published: now)]), now: now);
      postId = allPosts().single.id;
    });

    test('content counts come with a refresh, or are taken later', () {
      expect(store.uncountedPosts().map((p) => p.id), [postId]); // added without counting
      store.saveCounts({postId: const ContentCounts(pictures: 2, equations: 5)});
      expect(store.uncountedPosts(), isEmpty);
      expect(allPosts().single.counts, const ContentCounts(pictures: 2, equations: 5));

      const counted = ContentCounts(tables: 1, code: 3);
      store.savePosts(blog, [post('b')], counts: {'b': counted}, now: now);
      expect(allPosts().firstWhere((p) => p.id != postId).counts, counted);
      expect(store.uncountedPosts(), isEmpty);
    });

    test('reading time and depth add up across sessions', () {
      store.recordDepth(postId, 0.4, at: now);
      store.recordDwell(postId, const Duration(seconds: 90), at: now);
      store.recordDepth(postId, 0.95, at: now);
      store.recordDwell(postId, const Duration(seconds: 30), at: now);
      final record = store.readingRecords().single;
      expect(record.depth, 0.95);
      expect(record.activeTime, const Duration(seconds: 120));
      expect(record.blogId, blog);
    });

    test('a post only opened, never read for any time, is not a reading record', () {
      store.recordOpen(postId, at: now);
      store.recordDepth(postId, 1, at: now);
      expect(store.readingRecords(), isEmpty);
    });

    test('a rating can be changed and taken away, and every change is kept', () {
      expect(store.rating(postId), isNull);
      store.setRating(postId, 3.5, at: now);
      store.setRating(postId, 4, at: now);
      expect(store.rating(postId), 4);
      store.setRating(postId, null, at: now);
      expect(store.rating(postId), isNull);
    });

    test('only half stars from 0.5 to 5 are ratings', () {
      expect(() => store.setRating(postId, 3.3, at: now), throwsA(isA<SqliteException>()));
      expect(() => store.setRating(postId, 0, at: now), throwsA(isA<SqliteException>()));
    });

    test('how much of each blog you open', () {
      store.savePosts(blog, [post('old', published: DateTime.utc(2020))], now: now);
      store.recordOpen(postId, at: now);
      expect(store.readingByBlog(now.subtract(const Duration(days: 90)))[blog], (
        published: 1,
        opened: 1,
      ));
    });

    test('the newest adopted fit is the one in use', () {
      expect(store.adoptedFit('read time'), isNull);
      store.saveFit('read time', '{"v":1}');
      store.saveFit('read time', '{"v":2}');
      store.saveFit('read time', '{"v":3}', adopted: false);
      expect(store.adoptedFit('read time'), '{"v":2}');
    });
  });

  test('a version 1 file is upgraded, its posts left to be counted', () {
    final folder = Directory.systemTemp.createTempSync('larder_store');
    final path = '${folder.path}/larder.db';
    // A version 1 file: today's, without what version 2 added.
    final v2 = Store.open(path)..addBlog(feedUrl, feed([post('a')]), now: now);
    v2.close();
    final raw = sqlite3.open(path)
      ..execute('DROP INDEX events_by_kind')
      ..execute('ALTER TABLE posts DROP COLUMN counted')
      ..userVersion = 1;
    raw.close();

    final upgraded = Store.open(path);
    expect(upgraded.uncountedPosts(), hasLength(1));
    upgraded.close();
    final check = sqlite3.open(path);
    expect(check.userVersion, schemaVersion);
    check.close();
    folder.deleteSync(recursive: true);
  });
}
