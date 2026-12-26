import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/fetch.dart';
import 'package:larder/core/refresh.dart';
import 'package:larder/core/store.dart';

import 'fake_web.dart';

void main() {
  late FakeWeb web;
  late Fetcher fetcher;
  late Store store;
  final now = DateTime.utc(2026, 12, 16, 12);

  setUp(() async {
    web = await FakeWeb.start();
    fetcher = Fetcher();
    store = Store.inMemory();
  });

  tearDown(() async {
    store.close();
    fetcher.close();
    await web.close();
  });

  Future<int> subscribe(String path) async {
    final found = await discoverFeed(fetcher, '${web.origin}$path');
    return store.addBlog(
      found.feedUrl,
      found.feed,
      etag: found.etag,
      lastModified: found.lastModified,
      now: now,
    );
  }

  test('new posts arrive; an unchanged feed costs a 304', () async {
    web.etag = '"v1"';
    web.pages['/feed'] = (
      'application/rss+xml',
      rssFeed('Alice', [('a', 'One', 'Mon, 14 Dec 2026 10:00:00 GMT')]),
    );
    await subscribe('/feed');
    final refresher = Refresher(store, fetcher);

    var summary = await refresher.refreshAll(now: now);
    expect(summary.newPosts, 0);
    expect(store.postsOf(store.blogs().single.id), hasLength(1));

    web.etag = '"v2"';
    web.pages['/feed'] = (
      'application/rss+xml',
      rssFeed('Alice', [
        ('b', 'Two', 'Tue, 15 Dec 2026 10:00:00 GMT'),
        ('a', 'One', 'Mon, 14 Dec 2026 10:00:00 GMT'),
      ]),
    );
    summary = await refresher.refreshAll(now: now);
    expect(summary.newPosts, 1);
    expect(store.postsOf(store.blogs().single.id).first.title, 'Two');
    expect(store.feedStates().single.etag, '"v2"');
  });

  test('a failing blog backs off and keeps its error to itself', () async {
    web.pages['/feed'] = ('application/rss+xml', rssFeed('Alice', []));
    await subscribe('/feed');
    web.pages.remove('/feed');
    final refresher = Refresher(store, fetcher);

    final summary = await refresher.refreshAll(now: now);
    expect(summary.failed, 1);
    expect(store.blogs().single.error, contains('404'));

    // Ten minutes later it is still backing off, so it is not even asked.
    web.requests.clear();
    await refresher.refreshAll(now: now.add(const Duration(minutes: 10)));
    expect(web.requests, isEmpty);

    // Unless you ask.
    await refresher.refreshAll(now: now.add(const Duration(minutes: 10)), evenBackingOff: true);
    expect(web.requests, ['/feed']);
  });

  test('being offline is not held against the blogs', () async {
    web.pages['/feed'] = ('application/rss+xml', rssFeed('Alice', []));
    await subscribe('/feed');
    await web.close();
    // A new fetcher, with no connection left open from subscribing.
    final offline = Fetcher();
    addTearDown(offline.close);
    final refresher = Refresher(store, offline);
    final summary = await refresher.refreshAll(now: now);
    expect(summary.failed, 1);

    // The next check, back online, asks again rather than backing off.
    expect(store.feedStates().single.failures, 0);
    expect(store.feedStates().single.retryAfter, isNull);
  });

  test('a permanently moved feed is followed for good; a temporary move is not', () async {
    web.pages['/feed'] = ('application/rss+xml', rssFeed('Alice', []));
    await subscribe('/feed');
    web.pages['/new-feed'] = web.pages.remove('/feed')!;

    web.redirects['/feed'] = (302, '/new-feed');
    await Refresher(store, fetcher).refreshAll(now: now);
    expect(store.feedStates().single.feedUrl, web.url('/feed'));

    web.redirects['/feed'] = (301, '/new-feed');
    await Refresher(store, fetcher).refreshAll(now: now);
    expect(store.feedStates().single.feedUrl, web.url('/new-feed'));
  });
}
