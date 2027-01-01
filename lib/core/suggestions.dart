/// Blogs you do not follow and might want to (PLAN.md §5, "Suggesting blogs").
///
/// They come from the links in posts you liked (linked_sites.dart). A few of
/// the sites linked to most are looked at each day: Larder finds the site's
/// feed, and the ranker says what it expects you to think of the newest posts
/// in it, as it would for a blog you had just subscribed to. What came of each
/// site is kept (Store.saveSite), so that none is visited again for weeks.
///
/// The ranker knows what you like to read about, but not whether a blog it has
/// never seen is any good; the links say that. So the order weighs both
/// ([claimOf]).
library;

import 'dart:isolate';
import 'dart:math' as math;

import 'discovery.dart';
import 'features.dart';
import 'feed.dart';
import 'fetch.dart';
import 'home.dart';
import 'linked_sites.dart';
import 'meaning.dart';
import 'ranking.dart';
import 'store.dart';
import 'text.dart';

/// How many suggestions show at once.
const suggestionsShown = 3;

/// How many sites are looked at each day. Each costs up to [postsJudged]
/// embeddings, about 20 seconds of background work on two cores.
const sitesPerDay = 10;

/// How many of a blog's newest posts the ranker judges it by.
const postsJudged = 8;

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
  final List<({String title, String html, int words})> newest;
}

/// Finds the blog that [page] is part of: null if it has posted nothing in a
/// year. Throws [DiscoveryError] if there is no feed. It works on another
/// isolate, as parsing a big feed would stutter the interface.
Future<NewBlog?> findBlog(Uri page) => Isolate.run(() async {
  final fetcher = Fetcher();
  try {
    final found = await discoverFeed(fetcher, '$page');
    return newBlogFrom(found.feedUrl, found.feed, now: DateTime.now());
  } finally {
    fetcher.close();
  }
});

/// The blog that [feed] is of, or null if it has posted nothing in a year.
NewBlog? newBlogFrom(Uri feedUrl, ParsedFeed feed, {required DateTime now}) {
  final dated = [
    for (final post in feed.posts)
      if (post.published case final published? when !published.isAfter(now))
        (post: post, published: published),
  ]..sort((a, b) => b.published.compareTo(a.published));
  if (dated.isEmpty || now.difference(dated.first.published) > _stoppedAfter) return null;
  final days = math.max(1, now.difference(dated.last.published).inHours / 24);
  return NewBlog(
    feedUrl: feedUrl,
    siteUrl: feed.siteUrl ?? feedUrl.resolve('/'),
    title: feed.title,
    postsPerWeek: 7 * dated.length / days,
    newest: [
      for (final (:post, published: _) in dated.take(postsJudged))
        (title: post.title, html: post.html, words: wordCount(post.html)),
    ],
  );
}

/// How strongly to suggest [blog]: what the ranker expects of its posts, less
/// for posting often as on Home, times how far to trust that it is any good.
/// The trust is 1 − ½^(how much your blogs vouch for it): half with one link
/// from a post you loved, three quarters with two, and so on toward 1.
double claimOf(SuggestedBlog blog) {
  final support = blog.links.fold(0.0, (sum, link) => sum + link.value);
  final trust = 1 - math.pow(0.5, support);
  return blog.expected * keptForFrequency(blog.postsPerWeek) * trust;
}

/// The blogs to suggest among [found], the best first, each once however many
/// sites led to it.
List<SuggestedBlog> bestSuggestions(List<SuggestedBlog> found, {int count = suggestionsShown}) {
  final best = [...found]..sort((a, b) => claimOf(b).compareTo(claimOf(a)));
  final feeds = <Uri>{};
  return best.where((blog) => feeds.add(blog.feedUrl)).take(count).toList();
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

  /// Looks at sites that have not been looked at lately, those your blogs vouch
  /// for most first, as far as the day's [sitesPerDay] allow.
  Future<void> look(Ranking ranking, {required DateTime now}) async {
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
    for (final site in due.take(math.max(0, left))) {
      await _lookAt(site, sites[site]!.page, ranking, now);
      if (stopped) return;
    }
  }

  Future<void> _lookAt(String site, Uri page, Ranking ranking, DateTime now) async {
    final (outcome, blog) = await _tryToFind(page);
    if (stopped) return;
    if (blog == null) {
      store.saveSite(site, outcome, at: now);
      return;
    }
    final judged = await _judge(blog, ranking, now);
    if (stopped) return;
    final isGoodMatch = judged.expected >= ranking.ranker.average;
    store.saveSite(
      site,
      isGoodMatch ? SiteOutcome.found : SiteOutcome.poorMatch,
      at: now,
      found: SuggestedBlog(
        site: site,
        feedUrl: blog.feedUrl,
        siteUrl: blog.siteUrl,
        title: blog.title,
        expected: judged.expected,
        postsPerWeek: blog.postsPerWeek,
        bestPost: judged.bestPost,
      ),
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

  /// What the ranker expects of [blog]'s posts on average, and the title of
  /// the one it expects the most of, if it has one.
  Future<({double expected, String? bestPost})> _judge(
    NewBlog blog,
    Ranking ranking,
    DateTime now,
  ) async {
    final vectors = await Future.wait([
      for (final post in blog.newest) embed(post.title, post.html),
    ]);
    final values = [
      for (final (i, post) in blog.newest.indexed)
        ranking.ranker
            .predict(
              PostFacts(
                id: _notSaved,
                blogId: _notSaved,
                title: post.title,
                words: post.words,
                firstSeen: now,
                titleVector: vectors[i]?.title,
                bodyVector: vectors[i]?.body,
              ),
            )
            .mean
            .clamp(0.0, 1.0),
    ];
    final best = blog.newest[values.indexOf(values.reduce(math.max))];
    return (
      expected: values.reduce((a, b) => a + b) / values.length,
      bestPost: best.title.isEmpty ? null : best.title,
    );
  }

  /// The id of a post or blog that is not in the library, which the ranker
  /// takes as one it knows nothing of.
  static const _notSaved = -1;
}

/// Finds the links on another isolate: parsing every post you liked takes too
/// long between frames. Top-level, so the closure holds only the data.
Future<Map<String, LinkedSite>> _linkedSitesInBackground(
  List<LikedPost> posts,
  Set<String> followed,
) => Isolate.run(() => linkedSites(posts, followed: followed));

/// The names of [sites] to look at, most vouched for first: not [unwanted],
/// and not looked at before, or due again by [lookAgain].
List<String> sitesDue(
  Map<String, LinkedSite> sites, {
  required Map<String, DateTime> lookAgain,
  required Set<String> unwanted,
  required DateTime now,
}) => [
  for (final site in sites.keys)
    if (!unwanted.contains(site) && !(lookAgain[site]?.isAfter(now) ?? false)) site,
]..sort((a, b) => sites[b]!.support.compareTo(sites[a]!.support));
