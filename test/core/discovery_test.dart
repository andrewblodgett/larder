import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/fetch.dart';

import 'fake_web.dart';

void main() {
  late FakeWeb web;
  late Fetcher fetcher;
  final feed = rssFeed('Alice', [('a', 'Hello', 'Mon, 14 Dec 2026 10:00:00 GMT')]);

  setUp(() async {
    web = await FakeWeb.start();
    fetcher = Fetcher();
  });

  tearDown(() async {
    fetcher.close();
    await web.close();
  });

  test('the address of a feed is its own feed', () async {
    web.pages['/feed.xml'] = ('application/rss+xml', feed);
    final found = await discoverFeed(fetcher, '${web.origin}/feed.xml');
    expect(found.feedUrl, web.url('/feed.xml'));
    expect(found.feed.title, 'Alice');
  });

  test('a post page links to its feed', () async {
    web.pages['/2026/hello'] = (
      'text/html',
      '<html><head>'
          '<link rel="alternate" type="application/rss+xml" title="Comments" href="/comments.xml">'
          '<link rel="alternate" type="application/rss+xml" href="/posts.xml">'
          '</head></html>',
    );
    web.pages['/posts.xml'] = ('application/rss+xml', feed);
    final found = await discoverFeed(fetcher, '${web.origin}/2026/hello');
    expect(found.feedUrl, web.url('/posts.xml'));
    expect(web.requests, isNot(contains('/comments.xml')));
  });

  test("a page without links falls back to the home page's", () async {
    web.pages['/p/some-post'] = ('text/html', '<html><head></head></html>');
    web.pages['/'] = (
      'text/html',
      '<link rel="alternate" type="application/atom+xml" href="atom.xml">',
    );
    web.pages['/atom.xml'] = (
      'application/atom+xml',
      '<feed xmlns="http://www.w3.org/2005/Atom"><title>Bob</title></feed>',
    );
    final found = await discoverFeed(fetcher, '${web.origin}/p/some-post');
    expect(found.feed.title, 'Bob');
  });

  test('then the paths platforms use, like Substack’s /feed', () async {
    web.pages['/'] = ('text/html', '<html></html>');
    web.pages['/feed'] = ('application/xml', feed);
    final found = await discoverFeed(fetcher, '${web.origin}/');
    expect(found.feedUrl, web.url('/feed'));
  });

  test('says so when there is no feed', () async {
    web.pages['/'] = ('text/html', '<html></html>');
    expect(
      discoverFeed(fetcher, '${web.origin}/'),
      throwsA(isA<DiscoveryError>().having((e) => e.message, 'message', contains('no feed'))),
    );
  });

  group('typed addresses', () {
    test('a bare domain gets https and a path', () {
      expect(normalizeAddress(' dynomight.net '), Uri.parse('https://dynomight.net/'));
      expect(normalizeAddress('feed://example.com/rss'), Uri.parse('https://example.com/rss'));
    });

    test('nonsense is refused with a reason', () {
      expect(() => normalizeAddress('dyn'), throwsA(isA<DiscoveryError>()));
      expect(() => normalizeAddress(''), throwsA(isA<DiscoveryError>()));
      expect(() => normalizeAddress('ftp://example.com/feed'), throwsA(isA<DiscoveryError>()));
    });
  });
}
