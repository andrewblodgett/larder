import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/linked_sites.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/suggestions.dart';

import 'fake_web.dart';

final _now = DateTime.utc(2026, 12, 16);

SuggestedBlog _blog(
  String site, {
  double expected = 0.5,
  double postsPerWeek = 1,
  List<double> links = const [0.6],
  String? feed,
}) => SuggestedBlog(
  site: site,
  feedUrl: Uri.parse(feed ?? 'https://$site/feed'),
  siteUrl: Uri.parse('https://$site/'),
  title: site,
  expected: expected,
  postsPerWeek: postsPerWeek,
  bestPost: null,
  links: [
    for (final (i, value) in links.indexed)
      BlogLink(blogTitle: 'Blog $i', postTitle: 'Post $i', value: value),
  ],
);

void main() {
  group('the order', () {
    List<String> order(List<SuggestedBlog> found) => [
      for (final blog in bestSuggestions(found)) blog.site,
    ];

    test('weighs what the ranker expects, how many vouch for it, and how often it posts', () {
      expect(order([_blog('dull', expected: 0.3), _blog('good', expected: 0.6)]), ['good', 'dull']);
      expect(
        order([
          _blog('one'),
          _blog('two', links: [0.6, 0.6]),
        ]),
        ['two', 'one'],
      );
      expect(order([_blog('news', postsPerWeek: 300), _blog('monthly', postsPerWeek: 0.25)]), [
        'monthly',
        'news',
      ]);
    });

    test('has a few, and a blog that two sites led to once', () {
      expect(order([for (var i = 0; i < 9; i++) _blog('b$i')]), hasLength(suggestionsShown));
      final twice = [
        _blog('old.example', feed: 'https://new.example/feed'),
        _blog('new.example', expected: 0.9),
      ];
      expect(order(twice), ['new.example']);
    });
  });

  test('why: the post that links to it, and who else does', () {
    String why(int links) => whySuggested(_blog('a', links: List.filled(links, 0.6)));
    expect(why(1), 'Linked from “Post 0” on Blog 0');
    expect(why(2), 'Linked from “Post 0” on Blog 0, and by Blog 1');
    expect(why(4), 'Linked from “Post 0” on Blog 0, and by 3 other blogs you follow');
  });

  test('sites are due if new or not looked at for long enough, unless unwanted', () {
    LinkedSite linkedBy(double value) => linkedSites([
      LikedPost(
        id: 1,
        blogId: 1,
        url: null,
        html: '<a href="https://x.example/">x</a>',
        value: value,
        isLink: false,
      ),
    ], followed: const {}).values.single;
    final due = sitesDue(
      {
        'weak': linkedBy(0.5),
        'strong': linkedBy(0.9),
        'recent': linkedBy(1),
        'stale': linkedBy(0.7),
        'unwanted': linkedBy(1),
      },
      lookAgain: {
        'recent': _now.add(const Duration(days: 1)),
        'stale': _now.subtract(const Duration(days: 1)),
      },
      unwanted: {'unwanted'},
      now: _now,
    );
    expect(due, ['strong', 'stale', 'weak']);
  });

  group('a blog from its feed', () {
    ParsedPost post(DateTime? published, {String title = 'A post'}) => ParsedPost(
      guid: '$published',
      title: title,
      url: null,
      published: published,
      html: '<p>one two three</p>',
    );
    NewBlog? from(List<ParsedPost> posts) => newBlogFrom(
      Uri.parse('https://bob.example/blog/feed'),
      ParsedFeed(title: 'Bob', siteUrl: null, posts: posts),
      now: _now,
    );

    test('has its newest posts, whatever order the feed is in, and how often it posts', () {
      final blog = from([
        for (var week = 13; week >= 0; week--)
          post(_now.subtract(Duration(days: 7 * week)), title: 'Week $week'),
      ])!;
      expect(blog.newest, hasLength(postsJudged));
      expect(blog.newest.first.title, 'Week 0');
      expect(blog.newest.first.words, 3);
      expect(blog.postsPerWeek, closeTo(14 / 13, 1e-9));
      expect(blog.siteUrl, Uri.parse('https://bob.example/'));
    });

    test('one that stopped, or never started, is none', () {
      expect(from([]), isNull);
      expect(from([post(null)]), isNull);
      expect(from([post(DateTime.utc(2024))]), isNull);
    });
  });

  group('finding a blog on the web', () {
    late FakeWeb web;
    setUp(() async => web = await FakeWeb.start());
    tearDown(() => web.close());

    test('starts from the page that was linked to', () async {
      web.pages['/essay'] = (
        'text/html',
        '<link rel="alternate" type="application/rss+xml" href="/posts.xml">',
      );
      final yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
      web.pages['/posts.xml'] = (
        'application/rss+xml',
        rssFeed('Bob', [('a', 'Hello', yesterday.toIso8601String())]),
      );
      final blog = await findBlog(web.url('/essay'));
      expect(blog!.title, 'Bob');
      expect(blog.feedUrl, web.url('/posts.xml'));
      expect(blog.newest.single.title, 'Hello');
    });

    test('tells a site with no feed from one that is down', () async {
      web.pages['/'] = ('text/html', '<html></html>');
      Matcher fails({required bool unreachable}) =>
          throwsA(isA<DiscoveryError>().having((e) => e.unreachable, 'unreachable', unreachable));
      await expectLater(findBlog(web.url('/')), fails(unreachable: false));
      final address = web.url('/');
      await web.close();
      await expectLater(findBlog(address), fails(unreachable: true));
    });
  });
}
