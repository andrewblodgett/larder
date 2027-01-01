/// Finding a blog's feed from any page of the blog, so subscribing never
/// needs you to know what a feed URL is.
///
/// In order, it tries:
///
///  1. the URL itself, in case it already is a feed;
///  2. the page's `<link rel="alternate">` tags, which most blogs have;
///  3. the same tags on the site's home page, for a post page that lacks them;
///  4. the paths blogging platforms use: Substack's `/feed`, then `/rss`,
///     `/atom.xml`, `/feed.xml`, `/index.xml`, `/rss.xml`.
///
/// The first that parses as a feed wins.
library;

import 'package:html/parser.dart' as html;

import 'feed.dart';
import 'fetch.dart';

const commonFeedPaths = ['/feed', '/rss', '/atom.xml', '/feed.xml', '/index.xml', '/rss.xml'];

class Discovered {
  const Discovered(this.feedUrl, this.feed, this.etag, this.lastModified);

  final Uri feedUrl;
  final ParsedFeed feed;
  final String? etag;
  final String? lastModified;
}

class DiscoveryError implements Exception {
  const DiscoveryError(this.message, {this.unreachable = false});

  final String message;

  /// Whether the address could not be fetched at all, which may pass, rather
  /// than having no feed.
  final bool unreachable;

  @override
  String toString() => message;
}

/// Reads what you typed or pasted as a URL: "dynomight.net" becomes
/// https://dynomight.net/. Throws [DiscoveryError] if it cannot be one.
Uri normalizeAddress(String typed) {
  var text = typed.trim();
  if (text.isEmpty) throw const DiscoveryError('Type or paste the address of a blog.');
  if (text.startsWith('feed:')) text = text.substring(5).replaceFirst(RegExp('^//'), '');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null ||
      !(uri.scheme == 'http' || uri.scheme == 'https') ||
      !(uri.host.contains('.') || uri.host == 'localhost')) {
    throw DiscoveryError('“${typed.trim()}” does not look like a web address.');
  }
  return uri.path.isEmpty ? uri.replace(path: '/') : uri;
}

Future<Discovered> discoverFeed(Fetcher fetcher, String typed) async {
  final address = normalizeAddress(typed);
  final tried = <Uri>{};

  Future<Discovered?> tryFeed(Uri url, {FetchResult? already}) async {
    if (!tried.add(url) && already == null) return null;
    final FetchResult result;
    try {
      result = already ?? await fetcher.get(url);
    } on FetchError {
      return null;
    }
    if (!result.ok || !looksLikeFeed(result.body)) return null;
    try {
      final feed = parseFeed(result.body, result.url);
      return Discovered(result.url, feed, result.etag, result.lastModified);
    } on FeedFormatError {
      return null;
    }
  }

  // 1. The address itself.
  final FetchResult page;
  try {
    page = await fetcher.get(address);
  } on FetchError catch (error) {
    throw DiscoveryError('Could not reach ${address.host}: $error.', unreachable: true);
  }
  tried.add(address);
  final direct = await tryFeed(address, already: page);
  if (direct != null) return direct;

  // 2. The page's own links.
  for (final link in page.ok ? alternateLinks(page.body, page.url) : const <Uri>[]) {
    final found = await tryFeed(link);
    if (found != null) return found;
  }

  // 3. The home page's links.
  final home = Uri(scheme: page.url.scheme, host: page.url.host, port: page.url.port, path: '/');
  if (home != page.url) {
    try {
      final homePage = await fetcher.get(home);
      tried.add(home);
      if (homePage.ok) {
        for (final link in alternateLinks(homePage.body, homePage.url)) {
          final found = await tryFeed(link);
          if (found != null) return found;
        }
      }
    } on FetchError {
      // fall through to the usual paths
    }
  }

  // 4. Where platforms put feeds.
  for (final path in commonFeedPaths) {
    final found = await tryFeed(home.replace(path: path));
    if (found != null) return found;
  }
  throw DiscoveryError('Found no feed at ${address.host}.');
}

/// The feeds a page links to with `<link rel="alternate">`, in page order,
/// resolved against [base]. Comment feeds are left out.
List<Uri> alternateLinks(String page, Uri base) {
  final document = html.parse(page);
  final links = <Uri>[];
  for (final link in document.querySelectorAll('link[rel~="alternate"]')) {
    final type = (link.attributes['type'] ?? '').toLowerCase();
    final href = link.attributes['href'];
    final title = (link.attributes['title'] ?? '').toLowerCase();
    if (href == null || !(type.contains('rss') || type.contains('atom'))) continue;
    if (title.contains('comments')) continue;
    final resolved = Uri.tryParse(href);
    if (resolved != null) links.add(base.resolveUri(resolved));
  }
  return links;
}
