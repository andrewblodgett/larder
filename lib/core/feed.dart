/// Turning a feed's XML into posts.
///
/// Three formats cover nearly every blog: RSS 2.0 (WordPress, Substack, most
/// static sites), Atom (Blogger, many static site generators), and the older
/// RSS 1.0, which is RDF. All three are read into the same [ParsedFeed].
///
/// Links inside a post are left as the feed wrote them; the reader resolves
/// them against the post's URL when it renders (milestone 2). The post's own
/// URL and the site's URL are resolved here, against the feed's URL.
library;

import 'package:xml/xml.dart';

import 'dates.dart';

class ParsedFeed {
  const ParsedFeed({required this.title, required this.siteUrl, required this.posts});

  final String title;

  /// The blog's home page, when the feed says.
  final Uri? siteUrl;
  final List<ParsedPost> posts;
}

class ParsedPost {
  const ParsedPost({
    required this.guid,
    required this.title,
    required this.url,
    required this.published,
    required this.html,
  });

  /// What the feed uses to tell this post from the others: its id, or failing
  /// that its link, or failing both its title.
  final String guid;
  final String title;
  final Uri? url;

  /// When it was published (or updated, if the feed gives no publication date),
  /// in UTC. Null when the feed gives no readable date.
  final DateTime? published;

  /// The full post when the feed carries it, otherwise its summary.
  final String html;
}

class FeedFormatError implements Exception {
  const FeedFormatError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Parses [text], fetched from [feedUrl]. Throws [FeedFormatError] if it is not
/// a feed.
ParsedFeed parseFeed(String text, Uri feedUrl) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(text.trimLeft());
  } on XmlException catch (error) {
    throw FeedFormatError('not XML: ${error.message}');
  }
  final root = document.rootElement;
  return switch (root.localName.toLowerCase()) {
    'rss' => _rss(root, feedUrl),
    'feed' => _atom(root, feedUrl),
    'rdf' => _rss(root, feedUrl),
    _ => throw FeedFormatError('not a feed: the document is <${root.localName}>'),
  };
}

/// Whether [text] looks like a feed rather than a web page, from its first
/// element. Cheap enough to run on anything fetched.
bool looksLikeFeed(String text) {
  final start = RegExp(r'<(rss|feed|rdf:RDF)[\s>]', caseSensitive: false);
  final head = text.length > 2000 ? text.substring(0, 2000) : text;
  return start.hasMatch(head);
}

// --- RSS 2.0 and RSS 1.0 ---

ParsedFeed _rss(XmlElement root, Uri feedUrl) {
  final channel = _child(root, 'channel') ?? root;
  // RSS 1.0 puts its items beside the channel, RSS 2.0 inside it.
  final items = [..._children(channel, 'item'), ..._children(root, 'item')];
  return ParsedFeed(
    title: _text(_child(channel, 'title')) ?? feedUrl.host,
    siteUrl: _resolve(feedUrl, _text(_child(channel, 'link'))),
    posts: [for (final item in items) _rssItem(item, feedUrl)],
  );
}

ParsedPost _rssItem(XmlElement item, Uri feedUrl) {
  final title = _text(_child(item, 'title')) ?? '';
  final link = _resolve(feedUrl, _text(_child(item, 'link')));
  // content:encoded holds the whole post; description is often only a summary.
  final html = _text(_child(item, 'encoded')) ?? _text(_child(item, 'description')) ?? '';
  final date = _text(_child(item, 'pubDate')) ?? _text(_child(item, 'date'));
  return ParsedPost(
    guid: _text(_child(item, 'guid')) ?? link?.toString() ?? title,
    title: _plainTitle(title),
    url: link,
    published: parseFeedDate(date),
    html: html,
  );
}

// --- Atom ---

ParsedFeed _atom(XmlElement root, Uri feedUrl) => ParsedFeed(
  title: _text(_child(root, 'title')) ?? feedUrl.host,
  siteUrl: _atomLink(root, feedUrl),
  posts: [for (final entry in _children(root, 'entry')) _atomEntry(entry, feedUrl)],
);

ParsedPost _atomEntry(XmlElement entry, Uri feedUrl) {
  final link = _atomLink(entry, feedUrl);
  final title = _text(_child(entry, 'title')) ?? '';
  final html = _text(_child(entry, 'content')) ?? _text(_child(entry, 'summary')) ?? '';
  final date = _text(_child(entry, 'published')) ?? _text(_child(entry, 'updated'));
  return ParsedPost(
    guid: _text(_child(entry, 'id')) ?? link?.toString() ?? title,
    title: _plainTitle(title),
    url: link,
    published: parseFeedDate(date),
    html: html,
  );
}

/// The `alternate` link (the web page), which is also the one with no rel.
Uri? _atomLink(XmlElement parent, Uri feedUrl) {
  for (final link in _children(parent, 'link')) {
    final rel = link.getAttribute('rel') ?? 'alternate';
    if (rel == 'alternate') return _resolve(feedUrl, link.getAttribute('href'));
  }
  return null;
}

// --- helpers ---

/// Children by local name, so namespaced elements (content:encoded, dc:date)
/// are found without knowing the prefix a feed chose.
Iterable<XmlElement> _children(XmlElement parent, String localName) =>
    parent.childElements.where((element) => element.localName == localName);

XmlElement? _child(XmlElement parent, String localName) => _children(parent, localName).firstOrNull;

/// The element's text (CDATA included), trimmed, or null if empty.
String? _text(XmlElement? element) {
  if (element == null) return null;
  final text = element.innerText.trim();
  return text.isEmpty ? null : text;
}

Uri? _resolve(Uri base, String? link) {
  if (link == null || link.trim().isEmpty) return null;
  try {
    return base.resolve(link.trim());
  } on FormatException {
    return null;
  }
}

/// Titles occasionally arrive with markup or entities left in ("Q&amp;A",
/// "<em>On</em> Liberty"). Titles are shown as plain text.
String _plainTitle(String title) => title
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&#8217;', '’')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
