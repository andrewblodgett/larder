/// Blogs you do not follow and might want to (PLAN.md §5, "Suggesting blogs").
///
/// They come from the links in posts you liked (linked_sites.dart). A few of
/// the sites linked to most are looked at each day: Larder finds the site's
/// feed, and the ranker says what it expects you to think of the newest posts
/// in it, as it would for a blog you had just subscribed to. Since Home shows
/// only the best of a blog, it is judged by its best few ([Promise]). What came
/// of each site is kept (Store.saveSite), so that none is visited again for
/// weeks.
///
/// The ranker knows what you like to read about, but not whether a blog it has
/// never seen is any good; the links say that. So the order weighs both, and
/// learns from which blogs you subscribe to and which you turn down
/// (answers.dart).
library;

import 'dart:collection';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'answers.dart';
import 'article.dart';
import 'discovery.dart';
import 'features.dart';
import 'feed.dart';
import 'fetch.dart';
import 'home.dart';
import 'linked_sites.dart';
import 'meaning.dart';
import 'posting_rate.dart';
import 'public_web.dart';
import 'ranker.dart';
import 'ranking.dart';
import 'store.dart';
import 'text.dart';

/// How many suggestions show at once.
const suggestionsShown = 3;

/// How many sites are looked at each day. Each costs up to [postsJudged]
/// embeddings, about 20 seconds of background work on two cores.
const sitesPerDay = 10;

/// Every this many sites looked at, one is a site that only one of your blogs
/// links to. Those that most link to are often ones you know of already.
const littleKnownOneIn = 3;

/// How many of a blog's newest posts the ranker looks at.
const postsJudged = 8;

/// How many of those, the ones it expects most of, a blog is judged by.
const bestPostsCounted = 3;

/// A blog whose newest post is older than this has stopped.
const _stoppedAfter = Duration(days: 365);

/// A blog found on a site, before the ranker has seen it.
class NewBlog {
  const NewBlog({
    required this.feedUrl,
    required this.siteUrl,
    required this.title,
    required this.postsPerWeek,
    required this.newest,
  });

  final Uri feedUrl;
  final Uri siteUrl;
  final String title;
  final double postsPerWeek;

  /// Its newest posts, at most [postsJudged].
  final List<NewPost> newest;
}

/// A post of a [NewBlog].
class NewPost {
  const NewPost({required this.title, required this.html, this.url});

  final String title;
  final String html;
  final Uri? url;
}

/// Finds the blog that [page] is part of, its newest posts whole even where the
/// feed has only their beginnings: null if it has posted nothing in a
/// year. Throws [DiscoveryError] if there is no feed. It works on another
/// isolate, as parsing a big feed would stutter the interface, and keeps to the
/// public internet, as you did not click [page].
Future<NewBlog?> findBlog(Uri page) => Isolate.run(() async {
  final fetcher = Fetcher(client: publicOnlyClient());
  try {
    return await findBlogWith(fetcher, page);
  } finally {
    fetcher.close();
  }
});

/// [findBlog] on this isolate, with [fetcher].
Future<NewBlog?> findBlogWith(Fetcher fetcher, Uri page) async {
  final found = await discoverFeed(fetcher, '$page');
  final blog = newBlogFrom(found.feedUrl, found.feed, now: DateTime.now());
  if (blog == null) return null;
  return NewBlog(
    feedUrl: blog.feedUrl,
    siteUrl: blog.siteUrl,
    title: blog.title,
    postsPerWeek: blog.postsPerWeek,
    // One page at a time, to go easy on the site.
    newest: [for (final post in blog.newest) await _wholePost(fetcher, post, blog)],
  );
}

/// [post] of [blog] with the text on its page, if the feed has only its
/// beginning, as Larder does for the blogs you follow: the ranker expects less
/// of an excerpt. As it was, if the page has no more or cannot be had.
Future<NewPost> _wholePost(Fetcher fetcher, NewPost post, NewBlog blog) async {
  final url = post.url;
  if (url == null || !looksCutOff(post.html) || !isOnSite(url, [blog.feedUrl, blog.siteUrl])) {
    return post;
  }
  try {
    final page = await fetcher.get(url);
    if (!page.ok) return post;
    final article = extractArticle(page.body, page.url, feedHtml: post.html, title: post.title);
    return NewPost(title: post.title, html: article.html ?? post.html, url: url);
  } catch (_) {
    // Not only a page that cannot be had: one the extractor chokes on must not
    // cost the whole blog.
    return post;
  }
}

/// The blog that [feed] is of, or null if it has posted nothing in a year.
NewBlog? newBlogFrom(Uri feedUrl, ParsedFeed feed, {required DateTime now}) {
  final dated = [
    for (final post in feed.posts)
      if (post.published case final published? when !published.isAfter(now))
        (post: post, published: published),
  ]..sort((a, b) => b.published.compareTo(a.published));
  if (dated.isEmpty || now.difference(dated.first.published) > _stoppedAfter) return null;
  final recent = dated.take(postsForRate);
  return NewBlog(
    feedUrl: feedUrl,
    siteUrl: feed.siteUrl ?? feedUrl.resolve('/'),
    title: feed.title,
    postsPerWeek: postingRate(recent.length, oldest: recent.last.published, now: now),
    newest: [
      for (final (:post, published: _) in dated.take(postsJudged))
        NewPost(title: post.title, html: post.html, url: post.url),
    ],
  );
}

/// What the ranker expects you to think of a blog's best posts.
class Promise {
  const Promise({required this.expected, required this.cautious});

  /// From what it predicts for each of the blog's newest posts (at least one).
  factory Promise.of(List<Prediction> posts) => Promise(
    expected: _meanOfBest([for (final post in posts) post.mean]),
    cautious: _meanOfBest([for (final post in posts) post.mean - math.sqrt(post.postVariance)]),
  );

  /// The mean of its predictions for the [bestPostsCounted] best: whether the
  /// blog is worth following.
  final double expected;

  /// The same with each prediction lowered by its standard deviation, so that
  /// of two blogs it expects as much of, the one it is surer of goes first.
  final double cautious;

  static double _meanOfBest(List<double> values) {
    final best = ([...values]..sort((a, b) => b.compareTo(a))).take(bestPostsCounted);
    return best.reduce((a, b) => a + b) / best.length;
  }
}

/// The least a blog must promise to be suggested: what the blogs you follow
/// do on average, judged the same way by the newest posts of each in
/// [blogs].
double promiseToBeat(Ranker ranker, Iterable<List<PostFacts>> blogs) {
  final promises = [
    for (final posts in blogs) Promise.of(posts.map(ranker.predict).toList()).expected,
  ];
  return promises.reduce((a, b) => a + b) / promises.length;
}

/// The blogs to suggest among [found], those you are likeliest to subscribe to
/// by [answers] first, each once however many sites led to it.
List<SuggestedBlog> bestSuggestions(List<SuggestedBlog> found, AnswerModel answers) {
  final odds = {for (final blog in found) blog: answers.oddsOf(blog.signs)};
  final best = [...found]..sort((a, b) => odds[b]!.compareTo(odds[a]!));
  final feeds = <Uri>{};
  return best.where((blog) => feeds.add(blog.feedUrl)).take(suggestionsShown).toList();
}

/// Why [blog] is suggested: "Linked from “A post” on Alice, and by Bob".
String whySuggested(SuggestedBlog blog) {
  final first = blog.links.first;
  final others = blog.links.skip(1).toList();
  final also = switch (others.length) {
    0 => '',
    1 => ', and by ${others.single.blogTitle}',
    final count => ', and by $count other blogs you follow',
  };
  return 'Linked from “${first.postTitle}” on ${first.blogTitle}$also';
}

/// Looks at the sites that posts you liked link to, and keeps the blogs found.
class SuggestionFinder {
  SuggestionFinder(this.store, {required this.embed, this.find = findBlog});

  final Store store;

  /// What a post is about, or null if that cannot be told.
  final Future<PostVectors?> Function(String title, String html) embed;

  /// [findBlog], but for tests.
  final Future<NewBlog?> Function(Uri page) find;

  /// Set when the app closes, or suggestions are turned off: a look under way
  /// visits no more sites and saves nothing more.
  bool stopped = false;

  /// Looks at sites that have not been looked at lately, in [sitesDue]'s order,
  /// as far as the day's [sitesPerDay] allow. [model] is the one that posts
  /// were embedded with, if any.
  Future<void> look(Ranking ranking, {required String? model, required DateTime now}) async {
    final posts = store.likedPosts(ranking.liked);
    final followed = store.followedSites();
    final sites = await _linkedSitesInBackground(posts, followed);
    if (stopped) return;
    store.saveSiteLinks(sites);
    final due = sitesDue(
      sites,
      lookAgain: store.sitesLookedAt(),
      unwanted: store.unwantedSites(),
      now: now,
    );
    final left = sitesPerDay - store.sitesLookedAtSince(homeDayStart(now));
    final today = due.take(math.max(0, left)).toList();
    if (today.isEmpty) return;
    final toBeat = await _promiseToBeatInBackground(ranking.ranker, _newestPosts(model));
    if (stopped) return;
    for (final site in today) {
      await _lookAt(site, sites[site]!.page, ranking.ranker, toBeat, model: model, now: now);
      if (stopped) return;
    }
  }

  /// The newest posts of each blog you follow, as many as a new blog is judged
  /// by.
  List<List<PostFacts>> _newestPosts(String? model) => [
    for (final posts in store.latestPosts(perBlog: postsJudged).values)
      store.postFacts(model: model, ids: [for (final post in posts) post.id]),
  ];

  Future<void> _lookAt(
    String site,
    Uri page,
    Ranker ranker,
    double toBeat, {
    required String? model,
    required DateTime now,
  }) async {
    final (outcome, blog) = await _tryToFind(page);
    if (stopped) return;
    if (blog == null) {
      store.saveSite(site, outcome, at: now);
      return;
    }
    final posts = await _factsOf(blog, now);
    if (stopped) return;
    final predictions = posts.map(ranker.predict).toList();
    final promise = Promise.of(predictions);
    final best = predictions.indexed.reduce((a, b) => b.$2.mean > a.$2.mean ? b : a).$1;
    final bestPost = blog.newest[best].title;
    store.saveSite(
      site,
      promise.expected >= toBeat ? SiteOutcome.found : SiteOutcome.poorMatch,
      at: now,
      found: SuggestedBlog(
        site: site,
        feedUrl: blog.feedUrl,
        siteUrl: blog.siteUrl,
        title: blog.title,
        expected: promise.cautious.clamp(0.0, 1.0),
        postsPerWeek: blog.postsPerWeek,
        bestPost: bestPost.isEmpty ? null : bestPost,
        topic: _mean([for (final post in posts) ?post.bodyVector]),
      ),
      model: model,
    );
  }

  Future<(SiteOutcome, NewBlog?)> _tryToFind(Uri page) async {
    try {
      final blog = await find(page);
      return (blog == null ? SiteOutcome.noBlog : SiteOutcome.found, blog);
    } on DiscoveryError catch (error) {
      return (error.unreachable ? SiteOutcome.unreachable : SiteOutcome.noBlog, null);
    } catch (_) {
      // Anything, not only the expected failures: a site that trips a bug in
      // the parser must be noted too, or it would be the first tried every day.
      return (SiteOutcome.noBlog, null);
    }
  }

  /// What the ranker needs to know about each of [blog]'s newest posts.
  Future<List<PostFacts>> _factsOf(NewBlog blog, DateTime now) async {
    final vectors = await Future.wait([
      for (final post in blog.newest) embed(post.title, post.html),
    ]);
    return [
      for (final (i, post) in blog.newest.indexed)
        PostFacts(
          id: _notSaved,
          blogId: _notSaved,
          title: post.title,
          words: wordCount(post.html),
          firstSeen: now,
          titleVector: vectors[i]?.title,
          bodyVector: vectors[i]?.body,
        ),
    ];
  }

  /// The id of a post or blog that is not in the library, which the ranker
  /// takes as one it knows nothing of.
  static const _notSaved = -1;
}

/// The mean of [vectors], or null if there are none.
Float32List? _mean(List<Float32List> vectors) {
  if (vectors.isEmpty) return null;
  final mean = Float32List(vectors.first.length);
  for (final vector in vectors) {
    for (var i = 0; i < mean.length; i++) {
      mean[i] += vector[i] / vectors.length;
    }
  }
  return mean;
}

/// Finds the links on another isolate: parsing every post you liked takes too
/// long between frames. Top-level, so the closure holds only the data.
Future<Map<String, LinkedSite>> _linkedSitesInBackground(
  List<LikedPost> posts,
  Set<String> followed,
) => Isolate.run(() => linkedSites(posts, followed: followed));

/// Predicts hundreds of posts on another isolate. Top-level, so the closure
/// holds only the data.
Future<double> _promiseToBeatInBackground(Ranker ranker, List<List<PostFacts>> blogs) =>
    Isolate.run(() => promiseToBeat(ranker, blogs));

/// The names of [sites] to look at, in order: not [unwanted], and not looked at
/// before, or due again by [lookAgain]. Those your blogs vouch for most come
/// first, but one place in [littleKnownOneIn] goes to a site that only one of
/// them links to, from the posts you liked most.
List<String> sitesDue(
  Map<String, LinkedSite> sites, {
  required Map<String, DateTime> lookAgain,
  required Set<String> unwanted,
  required DateTime now,
}) {
  final due = [
    for (final site in sites.keys)
      if (!unwanted.contains(site) && !(lookAgain[site]?.isAfter(now) ?? false)) site,
  ]..sort((a, b) => sites[b]!.support.compareTo(sites[a]!.support));
  bool isLittleKnown(String site) => sites[site]!.posts.length == 1;
  final littleKnown = Queue.of(due.where(isLittleKnown));
  final wellKnown = Queue.of(due.where((site) => !isLittleKnown(site)));
  return [
    for (var place = 1; place <= due.length; place++)
      if (wellKnown.isEmpty || (place % littleKnownOneIn == 0 && littleKnown.isNotEmpty))
        littleKnown.removeFirst()
      else
        wellKnown.removeFirst(),
  ];
}
