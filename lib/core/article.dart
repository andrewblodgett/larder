/// The whole of a post, from its page, for feeds that send only the start of
/// each post ("Continue reading…"); and, for feeds of links to other sites'
/// articles (such as Hacker News's), the article each item links to.
///
/// [looksCutOff] decides which posts to fetch, [extractArticle] finds the
/// article in the fetched page. Finding it is a heuristic, in the spirit of
/// Mozilla's Readability: first the places blogging platforms put a post's
/// body, then, failing those, the element holding the most paragraph text.
/// It never replaces the feed's text with something that does not continue
/// it.
///
/// A paywall cannot be fetched past (the publisher's server cuts the text off
/// for anyone not signed in), so a paywalled post keeps what is free and is
/// marked as paywalled.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'text.dart';

/// Feeds with fewer words than this for a post rarely send the whole post.
const _shortFeedWords = 150;

/// What a feed puts at the end of an excerpt.
final _cutOffLink = RegExp(
  r'continue reading|read more|read the rest|keep reading|read full|full (?:post|article|story)',
  caseSensitive: false,
);
final _cutOffEnding = RegExp(r'(?:…|\.\.\.|\[…\]|\[\.\.\.\]|\[&hellip;\])\s*$');

/// Whether a feed's [feedHtml] for a post looks like only its beginning.
bool looksCutOff(String feedHtml) {
  final fragment = html.parseFragment(feedHtml);
  final text = fragment.text ?? '';
  if (wordCount(feedHtml) < _shortFeedWords) return true;
  if (_cutOffEnding.hasMatch(text.trimRight())) return true;
  final links = fragment.querySelectorAll('a');
  final last = links.isEmpty ? null : links.last;
  return last != null && _cutOffLink.hasMatch(last.text);
}

/// What came of looking for a post's whole text on its page.
enum ArticleOutcome {
  /// The page had the whole post.
  whole,

  /// The page had only the free part; the rest is behind a paywall.
  paywalled,

  /// The page had nothing more than the feed.
  nothingMore,
}

class Article {
  const Article(this.outcome, [this.html]);

  final ArticleOutcome outcome;

  /// The post's body as HTML, for [ArticleOutcome.whole] and, when the free
  /// part is longer than the feed's, [ArticleOutcome.paywalled].
  final String? html;
}

/// The article in [page], the HTML of a post's page at [pageUrl], when it
/// says more than the feed's [feedHtml] and starts the way it does.
Article extractArticle(String page, Uri pageUrl, {required String feedHtml, String title = ''}) {
  final document = html.parse(page);
  final paywalled = _paywalled(document);
  final noMore = Article(paywalled ? ArticleOutcome.paywalled : ArticleOutcome.nothingMore);
  final body = document.body;
  if (body == null) return noMore;

  _removeClutter(body);
  final found = _articleElement(body);
  if (found == null) return noMore;
  _dropRepeatedTitle(found, title);
  _absolutize(found, pageUrl);
  final article = found.innerHtml;

  final feedWords = wordCount(feedHtml);
  final articleWords = wordCount(article);
  final saysMore = articleWords > feedWords * 1.3 + 30;
  final continues = _continues(feedHtml, article);
  if (saysMore && continues) {
    return Article(paywalled ? ArticleOutcome.paywalled : ArticleOutcome.whole, article);
  }
  return noMore;
}

/// The fewest words a linked page's article must have to be shown in place
/// of a link: less is a video's caption, a tweet or a landing page.
const linkedArticleWords = 120;

/// The article on the page a link feed's item points to (a feed like Hacker
/// News's, of links to other people's articles), at [pageUrl], or no text.
/// Unlike [extractArticle] it does not need to continue the feed's text: the
/// feed has only the link.
Article extractLinkedArticle(String page, Uri pageUrl, {String title = ''}) {
  final document = html.parse(page);
  final paywalled = _paywalled(document);
  final noMore = Article(paywalled ? ArticleOutcome.paywalled : ArticleOutcome.nothingMore);
  final body = document.body;
  if (body == null) return noMore;
  _removeClutter(body);
  final found = _articleElement(body);
  if (found == null) return noMore;
  _dropRepeatedTitle(found, title);
  _absolutize(found, pageUrl);
  if (_words(found) < linkedArticleWords) return noMore;
  return Article(paywalled ? ArticleOutcome.paywalled : ArticleOutcome.whole, found.innerHtml);
}

/// What the reader shows for an item of a link feed whose article was found:
/// the article, then, after a rule, what the feed itself said (on Hacker
/// News, the points and a link to the comments).
String linkedPostHtml(String article, String feedHtml) =>
    feedHtml.trim().isEmpty ? article : '$article\n<hr>\n$feedHtml';

// --- paywalls ---

final _paywallMarker = RegExp(
  r'paywall|subscriber-only|premium-content|locked-content',
  caseSensitive: false,
);

/// What a paywall's message says.
final _paywallWords = RegExp(
  r'subscri|sign in|log in|signed in|logged in|member|trial|paid|premium|unlock|keep reading',
  caseSensitive: false,
);

/// Whether the page says its text is cut off for readers not signed in: the
/// schema.org flag publishers set for search engines, or an element named
/// for a paywall that asks you to subscribe or sign in. (Some sites keep an
/// empty or dormant paywall element on free posts too, so the name alone is
/// not enough.)
bool _paywalled(Document document) {
  for (final script in document.querySelectorAll('script[type="application/ld+json"]')) {
    if (RegExp(
      r'"isAccessibleForFree"\s*:\s*"?false',
      caseSensitive: false,
    ).hasMatch(script.text)) {
      return true;
    }
  }
  for (final element in document.querySelectorAll('[class], [id]')) {
    final names = '${element.className} ${element.id}';
    if (_paywallMarker.hasMatch(names) && _paywallWords.hasMatch(element.text)) return true;
  }
  return false;
}

// --- clutter ---

const _clutterTags = [
  'script',
  'style',
  'noscript',
  'template',
  'nav',
  'header',
  'footer',
  'aside',
  'form',
  'button',
  'input',
  'select',
  'textarea',
  'dialog',
];

/// Class and id words of the parts of a page around an article.
final _clutterName = RegExp(
  r'comment|share|sharing|social|related|recommend|subscribe|newsletter|signup|sign-up|'
  r'sidebar|promo|sponsor|advert|(?:^|[-_ ])ads?(?:[-_ ]|$)|breadcrumb|author-bio|popup|modal|'
  r'cookie|banner|paywall|toolbar|menu|masthead|byline|meta-?data|tags?(?:[-_ ]|$)',
  caseSensitive: false,
);

/// Tags that may be named like clutter but hold the article itself.
const _keptTags = {'html', 'body', 'main', 'article'};

void _removeClutter(Element root) {
  for (final tag in _clutterTags) {
    for (final element in root.querySelectorAll(tag)) {
      // MathJax 2 keeps each formula's TeX in a script, which the reader
      // typesets.
      final mathScript =
          tag == 'script' && (element.attributes['type'] ?? '').startsWith('math/tex');
      if (!mathScript) element.remove();
    }
  }
  final pageWords = _words(root);
  for (final element in root.querySelectorAll('[class], [id]').toList()) {
    if (_keptTags.contains(element.localName)) continue;
    final names = '${element.className} ${element.id}';
    if (!_clutterName.hasMatch(names)) continue;
    // A wrapper named for what sits beside the article ("content
    // has-sidebar") can hold the article itself: clutter is never most of
    // the page.
    if (_words(element) * 2 > pageWords) continue;
    element.remove();
  }
}

// --- finding the article ---

/// Where platforms put a post's body: schema.org, Substack, WordPress and
/// most themes, then the generic tags.
const _bodySelectors = [
  '[itemprop="articleBody"]',
  '.available-content',
  '.body.markup',
  '.entry-content',
  '.post-content',
  '.post-body',
  '.article-content',
  '.article-body',
  '.story-body',
  '.content-body',
  'article',
  'main',
];

/// Fewer words than this is not an article body, whatever it is called.
const _bodyWords = 40;

Element? _articleElement(Element body) {
  Element? named;
  for (final selector in _bodySelectors) {
    final matches = body.querySelectorAll(selector);
    if (matches.isEmpty) continue;
    final longest = matches.reduce((a, b) => _words(a) >= _words(b) ? a : b);
    if (_words(longest) >= _bodyWords) {
      named = longest;
      break;
    }
  }
  final scored = _bestScored(body);
  if (named == null) return scored;
  // A named element far shorter than the paragraphs found elsewhere is a
  // summary or a card, not the body.
  if (scored != null && _words(named) * 2 < _words(scored)) return scored;
  return named;
}

/// The element whose paragraphs hold the most text, each paragraph scoring
/// its parent and, half as much, its grandparent; less for an element that is
/// mostly links.
Element? _bestScored(Element body) {
  final scores = <Element, double>{};
  for (final paragraph in body.querySelectorAll('p, pre, blockquote')) {
    final text = paragraph.text.trim();
    if (text.length < 25) continue;
    final score = 1 + ','.allMatches(text).length + (text.length / 100).clamp(0, 3);
    final parent = paragraph.parent;
    if (parent == null) continue;
    scores[parent] = (scores[parent] ?? 0) + score;
    final grandparent = parent.parent;
    if (grandparent != null) scores[grandparent] = (scores[grandparent] ?? 0) + score / 2;
  }
  Element? best;
  var bestScore = 0.0;
  for (final MapEntry(key: element, value: score) in scores.entries) {
    final adjusted = score * (1 - _linkDensity(element));
    if (adjusted > bestScore) {
      best = element;
      bestScore = adjusted;
    }
  }
  return best != null && _words(best) >= _bodyWords ? best : null;
}

double _linkDensity(Element element) {
  final length = element.text.length;
  if (length == 0) return 0;
  final linked = element.querySelectorAll('a').fold(0, (sum, a) => sum + a.text.length);
  return linked / length;
}

int _words(Element element) => _word.allMatches(element.text).length;
final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

// --- tidying ---

/// The reader shows the title above the text, so a first heading that only
/// repeats it goes.
void _dropRepeatedTitle(Element article, String title) {
  if (title.isEmpty) return;
  final heading = article.querySelector('h1, h2');
  if (heading != null && _squash(heading.text) == _squash(title)) heading.remove();
}

/// Links and pictures pointing where they did on the page, wherever the
/// reader places the text.
void _absolutize(Element article, Uri pageUrl) {
  for (final (selector, attribute) in const [('a[href]', 'href'), ('img[src]', 'src')]) {
    for (final element in article.querySelectorAll(selector)) {
      final value = element.attributes[attribute]!;
      final resolved = Uri.tryParse(value);
      if (resolved != null) element.attributes[attribute] = '${pageUrl.resolveUri(resolved)}';
    }
  }
}

/// Whether [article] starts the way the feed's text does: the first words
/// of the feed's first line of any length appear in it. A feed that sends only
/// a picture (a comic) is continued by something with that picture in it, not
/// by whatever else its page says; one that sends nothing, by anything.
bool _continues(String feedHtml, String article) {
  final lines = [for (final line in plainText(feedHtml).split('\n')) _squash(line)];
  final first = lines.firstWhere((line) => line.split(' ').length >= 3, orElse: () => '');
  if (first.isEmpty) {
    final pictures = _pictureNames(feedHtml);
    return pictures.isEmpty || pictures.intersection(_pictureNames(article)).isNotEmpty;
  }
  final opening = first.split(' ').take(8).join(' ');
  return _squash(plainText(article)).contains(opening);
}

/// The file names of the pictures in [fragment]: a page and its feed may
/// give the same picture by different addresses.
Set<String> _pictureNames(String fragment) => {
  for (final picture in html.parseFragment(fragment).querySelectorAll('img[src]'))
    ?Uri.tryParse(picture.attributes['src']!)?.pathSegments.lastOrNull,
};

/// Lowercase words separated by single spaces, punctuation gone, so text
/// compares the same however it was marked up.
String _squash(String text) =>
    [for (final match in _word.allMatches(text.toLowerCase())) match[0]].join(' ');
