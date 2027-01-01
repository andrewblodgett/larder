import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/answers.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/fetch.dart';
import 'package:larder/core/linked_sites.dart';
import 'package:larder/core/ranker.dart';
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
      for (final blog in bestSuggestions(found, AnswerModel.none)) blog.site,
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

  group('what a blog promises', () {
    Promise promise(List<double> means, {double variance = 0}) => Promise.of([
      for (final mean in means)
        Prediction(
          mean: mean,
          variance: variance + 1,
          postVariance: variance,
          terms: const {},
          closest: null,
        ),
    ]);

    test('is its best posts: a few great ones count for more than all being fair', () {
      final uneven = promise([0.1, 0.9, 0.1, 0.8, 0.1, 0.7, 0.1, 0.1]);
      expect(uneven.expected, closeTo(0.8, 1e-9));
      expect(uneven.expected, greaterThan(promise(List.filled(8, 0.6)).expected));
      expect(promise([0.4]).expected, 0.4, reason: 'fewer than are counted');
    });

    test('is less, cautiously, where the ranker is unsure of the posts', () {
      final (sure, unsure) = (promise([0.6], variance: 0.01), promise([0.6], variance: 0.04));
      expect(unsure.expected, sure.expected);
      expect(sure.cautious, closeTo(0.5, 1e-9));
      expect(unsure.cautious, closeTo(0.4, 1e-9));
    });
  });

  group('the sites due', () {
    /// A site linked to by a blog for each of [values], from a post liked that
    /// much.
    LinkedSite linkedBy(List<double> values) => linkedSites([
      for (final (blog, value) in values.indexed)
        LikedPost(
          id: blog,
          blogId: blog,
          url: null,
          html: '<a href="https://x.example/">x</a>',
          value: value,
          isLink: false,
        ),
    ], followed: const {}).values.single;

    List<String> due(
      Map<String, LinkedSite> sites, {
      Map<String, DateTime> lookAgain = const {},
      Set<String> unwanted = const {},
    }) => sitesDue(sites, lookAgain: lookAgain, unwanted: unwanted, now: _now);

    test('are new or not looked at for long enough, and not unwanted', () {
      final sites = {
        'weak': linkedBy([0.5]),
        'strong': linkedBy([0.9]),
        'recent': linkedBy([1]),
        'stale': linkedBy([0.7]),
        'unwanted': linkedBy([1]),
      };
      final lookAgain = {
        'recent': _now.add(const Duration(days: 1)),
        'stale': _now.subtract(const Duration(days: 1)),
      };
      expect(due(sites, lookAgain: lookAgain, unwanted: {'unwanted'}), ['strong', 'stale', 'weak']);
    });

    test('are the most linked to first, every third one that a single blog links to', () {
      final sites = {
        for (var i = 1; i <= 5; i++) 'known $i': linkedBy([1, 1 - i / 10]),
        'little known 1': linkedBy([0.9]),
        'little known 2': linkedBy([0.6]),
      };
      expect(due(sites), [
        'known 1',
        'known 2',
        'little known 1',
        'known 3',
        'known 4',
        'little known 2',
        'known 5',
      ]);
    });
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
      expect(blog.postsPerWeek, closeTo(14 / 13, 1e-9));
      expect(blog.siteUrl, Uri.parse('https://bob.example/'));
    });

    test('posts as often as it would if you followed it', () {
      // Once a day for the last 40 days, and once a year before that.
      final posts = [
        for (var day = 0; day < 40; day++) post(_now.subtract(Duration(days: day))),
        for (var year = 1; year < 9; year++) post(_now.subtract(Duration(days: 365 * year))),
      ];
      final store = Store.inMemory();
      addTearDown(store.close);
      final id = store.addBlog(
        Uri.parse('https://bob.example/feed'),
        ParsedFeed(title: 'Bob', siteUrl: null, posts: posts),
        now: _now,
      );
      expect(from(posts)!.postsPerWeek, closeTo(7 * 30 / 29, 1e-9));
      expect(store.postsPerWeek(now: _now)[id], from(posts)!.postsPerWeek);
    });

    test('one that stopped, or never started, is none', () {
      expect(from([]), isNull);
      expect(from([post(null)]), isNull);
      expect(from([post(DateTime.utc(2024))]), isNull);
    });
  });

  group('finding a blog on the web', () {
    late FakeWeb web;
    late Fetcher fetcher;
    setUp(() async {
      web = await FakeWeb.start();
      fetcher = Fetcher();
    });
    tearDown(() async {
      fetcher.close();
      await web.close();
    });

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
      final blog = await findBlogWith(fetcher, web.url('/essay'));
      expect(blog!.title, 'Bob');
      expect(blog.feedUrl, web.url('/posts.xml'));
      expect(blog.newest.single.title, 'Hello');
    });

    test('has whole posts, from their pages, where the feed has only the start', () async {
      final essay = [for (var i = 0; i < 300; i++) 'word$i'].join(' ');
      String excerpt(String link) =>
          '<item><guid>$link</guid><title>$link</title><link>$link</link>'
          '<pubDate>${HttpDate.format(DateTime.now())}</pubDate>'
          '<description>word0 word1 word2 word3…</description></item>';
      web.pages['/feed'] = (
        'application/rss+xml',
        '<rss version="2.0"><channel><title>Bob</title><link>${web.url('/')}</link>'
            '${excerpt('${web.url('/whole')}')}${excerpt('${web.url('/gone')}')}'
            '${excerpt('https://elsewhere.example/')}</channel></rss>',
      );
      web.pages['/whole'] = ('text/html', '<article><p>$essay</p></article>');
      final blog = await findBlogWith(fetcher, web.url('/feed'));
      final html = {for (final post in blog!.newest) post.url!.path: post.html};
      expect(html['/whole'], contains('word299'));
      expect(html['/gone'], isNot(contains('word299')), reason: 'as the feed has it');
      expect(html['/'], contains('word3'), reason: 'a link to someone else’s post is not fetched');
    });

    test('tells a site with no feed from one that is down', () async {
      web.pages['/'] = ('text/html', '<html></html>');
      Matcher fails({required bool unreachable}) =>
          throwsA(isA<DiscoveryError>().having((e) => e.unreachable, 'unreachable', unreachable));
      await expectLater(findBlogWith(fetcher, web.url('/')), fails(unreachable: false));
      final address = web.url('/');
      await web.close();
      await expectLater(findBlogWith(fetcher, address), fails(unreachable: true));
    });
  });
}
