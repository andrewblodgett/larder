/// The sites that posts you liked link to: where Larder looks for blogs you
/// might want to follow (see suggestions.dart). Writers link to what they
/// think is worth reading, so a link from a post you liked is a recommendation
/// by someone whose judgment you share.
library;

import 'dart:math' as math;

import 'package:html/parser.dart' as html;

/// A site's name: the host of its pages, less a leading "www.".
String siteOf(Uri page) {
  final host = page.host.toLowerCase();
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// A post you liked, as the search for links in it needs it.
class LikedPost {
  const LikedPost({
    required this.id,
    required this.blogId,
    required this.url,
    required this.html,
    required this.value,
    required this.isLink,
  });

  final int id;
  final int blogId;
  final Uri? url;
  final String html;

  /// How much you liked it, 0 to 1 (lib/core/value.dart).
  final double value;

  /// Whether it is from a feed of links (Blog.fetchLinks), so that [url] is
  /// itself a link to someone else's article.
  final bool isLink;
}

/// A site that posts you liked link to.
class LinkedSite {
  LinkedSite(this.page);

  /// The page to look for the site's feed from: the one linked to by the post
  /// you liked most.
  Uri page;

  /// For each of your blogs that links to it, the post you liked most of those
  /// that do. One each: a blog that links somewhere in every post is still one
  /// blog's opinion.
  final posts = <int, LikedPost>{};

  /// How much your blogs vouch for it: how much you liked those posts, added up.
  double get support => posts.values.fold(0, (sum, post) => sum + post.value);

  void _add(LikedPost post, Uri page) {
    final best = posts.values.fold(0.0, (best, other) => math.max(best, other.value));
    if (post.value > best) this.page = page;
    final sameBlog = posts[post.blogId];
    if (sameBlog == null || post.value > sameBlog.value) posts[post.blogId] = post;
  }
}

/// The sites [posts] link to, by name, leaving out [followed] (the sites of
/// the blogs you follow), the posts' own, and those that are no one's blog.
Map<String, LinkedSite> linkedSites(List<LikedPost> posts, {required Set<String> followed}) {
  final known = {
    ...followed,
    for (final post in posts)
      if (!post.isLink && post.url != null) siteOf(post.url!),
  };
  final sites = <String, LinkedSite>{};
  for (final post in posts) {
    for (final page in _linksIn(post)) {
      final site = siteOf(page);
      if (known.contains(site) || !_mayBeBlog(page)) continue;
      (sites[site] ??= LinkedSite(page))._add(post, page);
    }
  }
  return sites;
}

Iterable<Uri> _linksIn(LikedPost post) sync* {
  if (post.isLink && post.url != null) yield post.url!;
  for (final link in html.parseFragment(post.html).querySelectorAll('a[href]')) {
    final page = Uri.tryParse(link.attributes['href']!.trim());
    // A relative link is to the post's own site.
    if (page != null && page.hasAuthority) yield page;
  }
}

bool _mayBeBlog(Uri page) {
  if (page.scheme != 'http' && page.scheme != 'https') return false;
  final host = siteOf(page);
  return _isPublic(page) &&
      !_isFile.hasMatch(page.path) &&
      !_blogHosts.contains(host) &&
      !_notBlogs.any((site) => host == site || host.endsWith('.$site'));
}

/// Whether [page] is on the public internet. Larder visits these sites without
/// being asked, and a post must not be able to send it to your router or
/// another machine on your network. So the host must be a name, not an address
/// (whose last part is a number), and the port the usual one.
bool _isPublic(Uri page) =>
    !page.hasPort && _publicName.hasMatch(page.host) && !_localName.hasMatch(page.host);

final _publicName = RegExp(r'\.[a-z][a-z0-9-]*$', caseSensitive: false);
final _localName = RegExp(r'\.(local|localhost|internal|lan|home|arpa)$', caseSensitive: false);

/// A link to a file is to what it holds, not to the site it is on.
final _isFile = RegExp(
  r'\.(pdf|ps|epub|zip|gz|csv|xlsx?|docx?|pptx?|png|jpe?g|gif|svg|webp|mp3|mp4|webm)$',
  caseSensitive: false,
);

/// Where many people's blogs are: each has an address under these, and the
/// bare name is the company's own.
const _blogHosts = {
  'medium.com',
  'substack.com',
  'open.substack.com',
  'wordpress.com',
  'blogspot.com',
  'tumblr.com',
};

/// Sites that posts link to all the time and that are not blogs, though many
/// have feeds (Wikipedia's is of its latest edits). Their subdomains too. Not
/// meant to be complete: most other sites have no feed, or one the ranker
/// expects little of.
const _notBlogs = {
  'amazon.co.uk',
  'amazon.com',
  'amzn.to',
  'apple.com',
  'archive.is',
  'archive.org',
  'archive.ph',
  'arxiv.org',
  'bit.ly',
  'bsky.app',
  'discord.com',
  'discord.gg',
  'doi.org',
  'facebook.com',
  'github.com',
  'gitlab.com',
  'goodreads.com',
  'google.com',
  'imdb.com',
  'instagram.com',
  'jstor.org',
  'kickstarter.com',
  'linkedin.com',
  'nih.gov',
  'patreon.com',
  'reddit.com',
  'researchgate.net',
  'spotify.com',
  'ssrn.com',
  'stackexchange.com',
  'stackoverflow.com',
  't.co',
  't.me',
  'threads.net',
  'tiktok.com',
  'twitter.com',
  'vimeo.com',
  'wikimedia.org',
  'wikipedia.org',
  'x.com',
  'ycombinator.com',
  'youtu.be',
  'youtube.com',
};
