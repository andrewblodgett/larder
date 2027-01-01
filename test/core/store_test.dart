import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/linked_sites.dart';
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

  test('a post dated in the future is dated when first seen', () {
    final tomorrow = now.add(const Duration(days: 1));
    store.addBlog(feedUrl, feed([post('a', published: tomorrow)]), now: now);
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

    test('a post is read once it has been marked read, everywhere it shows', () {
      final first = store.postsOf(alice).last;
      expect(first.read, isFalse);
      store.recordOpen(first.id, at: now);
      expect(store.post(first.id)!.read, isFalse, reason: 'opening alone is not reading');
      store
        ..recordRead(first.id, at: now)
        ..recordRead(first.id, at: now);
      expect(store.post(first.id)!.read, isTrue);
      expect(store.unreadSince(DateTime(2000)), isNot(contains(first.id)));
      expect(store.postsOf(alice).where((p) => p.read).map((p) => p.id), [first.id]);
      expect(store.latestPosts()[alice]!.any((p) => p.read), isFalse); // it is not in the 3
    });

    test('a post you turn down is not read, but no longer up for Home', () {
      final post = store.postsOf(alice).last;
      expect(store.isTurnedDown(post.id), isFalse);
      store.recordTurnedDown(post.id, at: now);
      expect(store.isTurnedDown(post.id), isTrue);
      expect(store.post(post.id)!.read, isFalse);
      expect(store.unreadSince(DateTime(2000)), isNot(contains(post.id)));
      expect(store.histories(ids: [post.id]).single.turnedDown, isTrue);
    });

    test('your name for a blog is kept when its feed renames itself, until you clear it', () {
      store.rename(bob, '  Bob, on gardens ');
      store.refreshed(bob, at: now, title: 'Bob’s New Title');
      expect(store.blog(bob)!.title, 'Bob, on gardens');
      expect(store.blog(bob)!.feedTitle, 'Bob’s New Title');
      expect(store.postsOf(bob).first.blogTitle, 'Bob, on gardens');
      store.rename(bob, ' ');
      expect(store.blog(bob)!.title, 'Bob’s New Title');
      expect(store.blog(bob)!.feedTitle, isNull);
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

    test('the newest adopted fit is the one in use', () {
      expect(store.adoptedFit('read time'), isNull);
      store.saveFit('read time', '{"v":1}');
      store.saveFit('read time', '{"v":2}');
      store.saveFit('read time', '{"v":3}', adopted: false);
      expect(store.adoptedFit('read time'), '{"v":2}');
    });

    test('old fits go, but only those of the same model', () {
      store.saveFit('ranker', '{"v":0}');
      for (var i = 0; i <= Store.fitsKept; i++) {
        store.saveFit('read time', '{"v":$i}');
      }
      expect(store.adoptedFit('read time'), '{"v":${Store.fitsKept}}');
      expect(store.adoptedFit('ranker'), '{"v":0}');
    });
  });

  test('how often blogs post: a news site, a monthly blog, and one just begun', () {
    ParsedPost at(int i, Duration age) => ParsedPost(
      guid: '$i',
      title: 'Post $i',
      url: null,
      published: now.subtract(age),
      html: '<p>Hello.</p>',
    );
    int blog(String name, List<ParsedPost> posts) =>
        store.addBlog(Uri.parse('https://$name.example/feed'), feed(posts), now: now);
    final news = blog('news', [for (var i = 0; i < 100; i++) at(i, Duration(minutes: 48 * i))]);
    final monthly = blog('monthly', [
      for (var i = 0; i < 5; i++) at(i, Duration(days: 30 * i + 1)),
    ]);
    final begun = blog('begun', [at(0, const Duration(hours: 1))]);
    final perWeek = store.postsPerWeek(now: now);
    expect(perWeek[news], closeTo(210, 10));
    expect(perWeek[monthly], closeTo(0.29, 0.02));
    expect(perWeek[begun], 7);
  });

  test("Home's order is kept, less posts whose blog has gone", () {
    final kept = store.addBlog(feedUrl, feed([post('a'), post('b')]));
    final gone = store.addBlog(Uri.parse('https://gone.example/feed'), feed([post('c')]));
    final [a, b] = store.postsOf(kept).map((post) => post.id).toList();
    final c = store.postsOf(gone).single.id;
    expect(store.homeDrawnAt(), isNull);
    store.saveHomeOrder([b, c, a], reasons: {b: 'pinned', c: 'posts less than most'}, at: now);
    expect(store.homeOrder(), [b, c, a]);
    expect(store.homeDrawnAt()!.isAtSameMomentAs(now), isTrue);
    store.removeBlog(gone);
    expect(store.homeOrder(), [b, a]);
    expect(store.homeReasons(), {b: 'pinned'});
    store.saveHomeOrder([c, a]);
    expect(store.homeOrder(), [a]);
  });

  group('embeddings', () {
    Float32List vector(List<double> values) => Float32List.fromList(values);

    test('posts wait to be embedded, newest first, until embedded by that model', () {
      store.addBlog(
        feedUrl,
        feed([
          post('old', published: now.subtract(const Duration(days: 2))),
          post('new', published: now.subtract(const Duration(days: 1))),
        ]),
        now: now,
      );
      final waiting = store.unembeddedPosts('m1');
      expect([for (final p in waiting) p.title], hasLength(2));
      final newest = waiting.first.id;
      expect(newest, allPosts().first.id);
      store.saveEmbedding(newest, 'm1', title: vector([1, 0]), body: vector([0, 1]));
      expect(store.unembeddedPosts('m1').map((p) => p.id), isNot(contains(newest)));
      // A different model starts afresh.
      expect(store.unembeddedPosts('m2'), hasLength(2));
      final stored = store.embeddings('m1')[newest]!;
      expect(stored.title, [1, 0]);
      expect(stored.body, [0, 1]);
      expect(store.embeddings('m2'), isEmpty);
    });

    test('a failed post is not tried again, and has no vectors', () {
      store.addBlog(feedUrl, feed([post('a')]), now: now);
      final id = allPosts().single.id;
      store.saveEmbedding(id, 'm1');
      expect(store.unembeddedPosts('m1'), isEmpty);
      expect(store.embeddings('m1'), isEmpty);
    });

    test('a post is embedded again only when its text changes', () {
      final blog = store.addBlog(feedUrl, feed([post('a', html: '<p>one</p>')]), now: now);
      final id = allPosts().single.id;
      store.saveEmbedding(id, 'm1', title: vector([1]), body: vector([1]));
      store.savePosts(blog, [post('a', html: '<p>one</p>')], now: now);
      expect(store.unembeddedPosts('m1'), isEmpty);
      store.savePosts(blog, [post('a', html: '<p>one, edited</p>')], now: now);
      expect(store.unembeddedPosts('m1').single.id, id);
    });
  });

  test('histories gather each post\'s opens, reading, rating and impressions', () {
    store.addBlog(feedUrl, feed([post('a'), post('b'), post('c')]), now: now);
    final [a, b, _] = allPosts();
    store
      ..recordImpression(a.id, 0, at: now)
      ..recordImpression(a.id, 3, at: now.add(const Duration(hours: 1)))
      ..recordOpen(a.id, at: now.add(const Duration(hours: 2)))
      ..recordOpen(a.id, at: now.add(const Duration(hours: 5)))
      ..recordDepth(a.id, 0.4)
      ..recordDepth(a.id, 0.9)
      ..recordDwell(a.id, const Duration(seconds: 30))
      ..recordDwell(a.id, const Duration(seconds: 45))
      ..setRating(a.id, 4.5)
      ..recordImpression(b.id, 1, at: now);
    final byId = {for (final h in store.histories()) h.postId: h};
    expect(byId.keys, unorderedEquals([a.id, b.id]));
    final ha = byId[a.id]!;
    expect(ha.firstOpen, now.add(const Duration(hours: 2)));
    expect(ha.depth, 0.9);
    expect(ha.activeTime, const Duration(seconds: 75));
    expect(ha.stars, 4.5);
    expect([for (final i in ha.impressions) i.place], [0, 3]);
    final hb = byId[b.id]!;
    expect(hb.firstOpen, isNull);
    expect(hb.stars, isNull);
    expect(hb.activeTime, Duration.zero);

    final onlyB = store.histories(ids: [b.id]).single;
    expect(onlyB.postId, b.id);
    expect(onlyB.impressions, hb.impressions);
    expect(store.histories(ids: const []), isEmpty);
  });

  test('histories say what was put aside: in a tab behind, or saved', () {
    store.addBlog(feedUrl, feed([post('a'), post('b')]), now: now);
    final [a, b] = allPosts();
    final later = now.add(const Duration(minutes: 1));
    store
      ..recordImpression(a.id, 0, at: now)
      ..recordQueued(a.id, at: later)
      ..recordImpression(b.id, 1, at: now)
      ..setSaved(b.id, true);
    final byId = {for (final h in store.histories()) h.postId: h};
    expect(byId[a.id]!.firstQueued, later);
    expect(byId[a.id]!.firstPicked, later);
    expect(byId[a.id]!.saved, isFalse);
    expect(byId[b.id]!.firstPicked, isNull);
    expect(byId[b.id]!.saved, isTrue);
  });

  group('search', () {
    List<String> titles(String typed) => [for (final r in store.searchText(typed)) r.post.title];

    test('finds posts by stems and unfinished words, titles first', () {
      store.addBlog(
        feedUrl,
        feed([
          post('a', title: 'Gardening', html: '<p>On reading feeds slowly.</p>'),
          post('b', title: 'Feeds', html: '<p>Nothing else here.</p>'),
          post('c', title: 'Cooking', html: '<p>Bread, mostly.</p>'),
        ]),
        now: now,
      );
      expect(titles('read'), ['Gardening'], reason: 'porter stemming: read finds reading');
      expect(titles('fee'), ['Feeds', 'Gardening'], reason: 'a title match ranks first');
      expect(titles('feeds slow'), ['Gardening'], reason: 'every word must appear');
      expect(titles('bread'), ['Cooking']);
      expect(titles('   '), isEmpty);
    });

    test('what you type is never read as query syntax', () {
      store.addBlog(feedUrl, feed([post('a', html: '<p>NEAR the end: "quotes" AND more</p>')]));
      for (final typed in ['"', 'NEAR(', 'title:', 'AND', 'quotes"', '*', '-x']) {
        expect(() => store.searchText(typed), returnsNormally, reason: typed);
      }
      expect(store.searchText('end: "quotes'), hasLength(1));
    });

    test('the snippet marks the matching words', () {
      store.addBlog(feedUrl, feed([post('a', html: '<p>The   quick\n brown fox.</p>')]));
      final found = store.searchText('brown').single;
      expect(found.snippet, 'The quick brown fox.');
      expect([for (final (s, e) in found.spans) found.snippet.substring(s, e)], ['brown']);
    });

    test('the index follows changed and removed posts', () {
      final id = store.addBlog(feedUrl, feed([post('a', html: '<p>Old words.</p>')]), now: now);
      store.savePosts(id, [post('a', html: '<p>New words.</p>')], now: now);
      expect(store.searchText('old'), isEmpty);
      expect(store.searchText('new'), hasLength(1));
      store.removeBlog(id);
      expect(store.searchText('new'), isEmpty);
    });
  });

  group('whole articles', () {
    test('a fetched article replaces the excerpt, and refreshing keeps it', () {
      final excerpt = '<p>The start…</p>';
      final id = store.addBlog(
        feedUrl,
        feed([post('a', html: excerpt, published: now)]),
        now: now,
      );
      final postId = allPosts().single.id;
      store.saveEmbedding(postId, 'm1', title: Float32List(4), body: Float32List(4));
      expect(store.unlookedPosts(since: now.subtract(const Duration(days: 1))), hasLength(1));

      store.saveArticle(
        postId,
        ArticleState.whole,
        html: '<p>The start, and the whole middle.</p>',
      );
      expect(store.postHtml(postId), contains('whole middle'));
      expect(store.searchText('middle'), hasLength(1));
      expect(store.unembeddedPosts('m1'), hasLength(1), reason: 'the new text is embedded again');
      expect(store.unlookedPosts(since: now.subtract(const Duration(days: 1))), isEmpty);

      store.savePosts(id, [post('a', html: excerpt, published: now)], now: now);
      expect(store.postHtml(postId), contains('whole middle'));
      expect(store.articleState(postId), ArticleState.whole);
    });

    test('a paywalled post is marked as one', () {
      store.addBlog(feedUrl, feed([post('a')]), now: now);
      store.saveArticle(allPosts().single.id, ArticleState.paywalled);
      expect(allPosts().single.paywalled, isTrue);
    });

    test('a post whose feed text changes is looked at again', () {
      final id = store.addBlog(feedUrl, feed([post('a', html: '<p>One</p>')]), now: now);
      final postId = allPosts().single.id;
      store.saveArticle(postId, ArticleState.feed);
      store.savePosts(id, [post('a', html: '<p>One</p>')], now: now);
      expect(store.articleState(postId), ArticleState.feed, reason: 'same text');
      store.savePosts(id, [post('a', html: '<p>One, and two</p>')], now: now);
      expect(store.articleState(postId), isNull);
    });
  });

  group('Continue', () {
    test('saving and unsaving, the most recently saved first', () {
      store.addBlog(feedUrl, feed([post('a'), post('b')]), now: now);
      final [a, b] = allPosts();
      store
        ..setSaved(a.id, true, at: now)
        ..setSaved(b.id, true, at: now.add(const Duration(minutes: 1)))
        ..setSaved(a.id, true, at: now.add(const Duration(minutes: 2))); // already saved
      expect(store.isSaved(a.id), isTrue);
      expect([for (final p in store.savedPosts()) p.id], [b.id, a.id]);
      store.setSaved(b.id, false);
      expect([for (final p in store.savedPosts()) p.id], [a.id]);
    });

    test('started: read partway, recently, not saved; newest first', () {
      store.addBlog(feedUrl, feed([for (final g in 'abcdef'.split('')) post(g)]), now: now);
      final [a, b, c, d, e, f] = allPosts();
      void read(Post p, {double? depth, int seconds = 0, DateTime? at}) {
        final when = at ?? now;
        store.recordOpen(p.id, at: when);
        if (depth != null) store.recordDepth(p.id, depth, at: when);
        if (seconds > 0) store.recordDwell(p.id, Duration(seconds: seconds), at: when);
      }

      read(a, depth: 0.5, at: now.add(const Duration(hours: 1)));
      read(b, depth: 0.95); // finished
      read(c, depth: 0.02); // opened and left at once
      read(d, depth: 0.02, seconds: 120); // a long read of the opening
      read(e, depth: 0.4, at: now.subtract(const Duration(days: 90))); // long ago
      read(f, depth: 0.5);
      store.setSaved(f.id, true); // listed with the saved ones instead
      final started = store.startedPosts(
        since: now.subtract(const Duration(days: 60)),
        through: 0.9,
      );
      expect([for (final s in started) s.post.id], [a.id, d.id]);
      expect(started.first.depth, 0.5);
    });
  });

  group('blogs to suggest', () {
    late int alice;
    late int linking;

    setUp(() {
      alice = store.addBlog(feedUrl, feed([post('a', title: 'Essay')]), now: now);
      linking = store.postsOf(alice).single.id;
      store
        ..saveSiteLinks(
          linkedSites([
            LikedPost(
              id: linking,
              blogId: alice,
              url: null,
              html: '<a href="https://bob.example/">Bob</a> <a href="https://bobs-old.example/">B</a>',
              value: 0.8,
              isLink: false,
            ),
          ], followed: const {}),
        )
        ..saveSite('unlinked.example', SiteOutcome.found, at: now, found: suggested('unlinked'))
        ..saveSite('bob.example', SiteOutcome.found, at: now, found: suggested('bob'));
    });

    List<String> sites() => [for (final blog in store.foundBlogs()) blog.site];

    test('are those found that a post you liked links to, with the post', () {
      final blog = store.foundBlogs().single;
      expect(blog.site, 'bob.example');
      expect(blog.expected, 0.7);
      expect(blog.links.single.postTitle, 'Essay');
      expect(blog.links.single.value, 0.8);
    });

    test('leave out a blog once you follow it, or the one that linked to it is gone', () {
      final bob = store.addBlog(
        Uri.parse('https://bob.example/other-feed'),
        ParsedFeed(title: 'Bob', siteUrl: null, posts: const []),
        now: now,
      );
      expect(sites(), isEmpty);
      store.removeBlog(bob);
      expect(sites(), ['bob.example']);
      store.removeBlog(alice);
      expect(sites(), isEmpty);
    });

    test('leave out a blog you do not want, whichever site led to it', () {
      store
        ..saveSite('bobs-old.example', SiteOutcome.found, at: now, found: suggested('bob'))
        ..neverSuggest('bob.example', Uri.parse('https://bob.example/feed'));
      expect(sites(), isEmpty);
      expect(store.unwantedSites(), {'bob.example', 'bobs-old.example'});
    });

    test('have their topic only from the model in use, as do your answers', () {
      final bob = SuggestedBlog(
        site: 'bob.example',
        feedUrl: Uri.parse('https://bob.example/feed'),
        siteUrl: Uri.parse('https://bob.example/'),
        title: 'Bob',
        expected: 0.7,
        postsPerWeek: 2,
        topic: Float32List.fromList([1, 0.5]),
      );
      store.saveSite('bob.example', SiteOutcome.found, at: now, found: bob, model: 'small');
      expect(store.foundBlogs(model: 'large').single.topic, isNull);
      final found = store.foundBlogs(model: 'small').single;
      expect(found.topic, [1, 0.5]);

      store.saveAnswer(found, subscribed: true, at: now, model: 'small');
      final answer = store.suggestionAnswers(model: 'small').single;
      expect(answer.subscribed, isTrue);
      expect(answer.blog.topic, [1, 0.5]);
      expect(answer.blog.support, 0.8);
      expect(answer.blog.postsPerWeek, 2);
      expect(store.suggestionAnswers(model: 'large').single.blog.topic, isNull);

      store.takeBackSubscribing(bob.feedUrl);
      expect(store.suggestionAnswers().single.subscribed, isFalse);
    });

    test('how long a look at a site holds depends on what came of it', () {
      store.saveSite('bob.example', SiteOutcome.unreachable, at: now);
      expect(sites(), isEmpty);
      expect(store.sitesLookedAt()['bob.example'], now.add(const Duration(days: 7)));
      expect(store.sitesLookedAtSince(now), 2);
      expect(store.sitesLookedAtSince(now.add(const Duration(seconds: 1))), 0);
    });
  });

  test('a version 1 file is upgraded, its posts left to be counted', () {
    final folder = Directory.systemTemp.createTempSync('larder_store');
    final path = '${folder.path}/larder.db';
    // A version 1 file: today's, without what version 2 added.
    final v2 = Store.open(path)..addBlog(feedUrl, feed([post('a')]), now: now);
    v2.recordOpen(v2.postsOf(v2.blogs().single.id).single.id, at: now);
    v2.close();
    final raw = sqlite3.open(path)
      ..execute('DROP TABLE post_text')
      ..execute('DROP TRIGGER post_text_insert')
      ..execute('DROP TRIGGER post_text_update')
      ..execute('DROP TRIGGER post_text_delete')
      ..execute('DROP TABLE saved')
      ..execute('DROP TABLE home_order')
      ..execute('DROP TABLE site_links')
      ..execute('DROP TABLE linked_sites')
      ..execute('DROP TABLE unwanted_sites')
      ..execute('DROP TABLE suggestion_answers')
      ..execute('DROP INDEX events_by_kind')
      ..execute('ALTER TABLE posts DROP COLUMN counted')
      ..execute('ALTER TABLE posts DROP COLUMN embedded_with')
      ..execute('ALTER TABLE posts DROP COLUMN article')
      ..execute('ALTER TABLE feeds DROP COLUMN name')
      ..execute('ALTER TABLE feeds DROP COLUMN fetch_links')
      ..execute("DELETE FROM events WHERE kind = 'read'")
      ..userVersion = 1;
    raw.close();

    final upgraded = Store.open(path);
    expect(upgraded.uncountedPosts(), hasLength(1));
    expect(upgraded.unembeddedPosts('m1'), hasLength(1));
    expect(upgraded.savedPosts(), isEmpty);
    expect(upgraded.searchText('post'), hasLength(1), reason: 'the index is filled from the posts');
    expect(
      upgraded.postsOf(upgraded.blogs().single.id).single.read,
      isTrue,
      reason: 'a post opened before version 6 was read',
    );
    upgraded.close();
    final check = sqlite3.open(path);
    expect(check.userVersion, schemaVersion);
    check.close();
    folder.deleteSync(recursive: true);
  });

  test('an upgrade that fails partway leaves the file as it was, to try again', () {
    final folder = Directory.systemTemp.createTempSync('larder_store');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/larder.db';
    Store.open(path).close();
    // A version 4 file whose upgrade to 5 will fail at its last statement
    // (the column it adds is already there), after making the search index.
    final raw = sqlite3.open(path)
      ..execute('DROP TABLE post_text')
      ..execute('DROP TRIGGER post_text_insert')
      ..execute('DROP TRIGGER post_text_update')
      ..execute('DROP TRIGGER post_text_delete')
      ..userVersion = 4;
    raw.close();

    expect(() => Store.open(path), throwsA(isA<SqliteException>()));
    final check = sqlite3.open(path);
    expect(check.userVersion, 4);
    expect(
      check.select("SELECT name FROM sqlite_master WHERE name = 'post_text'"),
      isEmpty,
      reason: 'the half-done upgrade was undone',
    );
    check.close();
  });
}

SuggestedBlog suggested(String name) => SuggestedBlog(
  site: '$name.example',
  feedUrl: Uri.parse('https://$name.example/feed'),
  siteUrl: Uri.parse('https://$name.example/'),
  title: name,
  expected: 0.7,
  postsPerWeek: 1,
);
