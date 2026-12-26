import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/article.dart';
import 'package:larder/core/text.dart';

/// [count] sentences of prose about [topic], as paragraphs.
String _prose(int count, {String topic = 'gardens'}) => [
  for (var i = 0; i < count; i++)
    '<p>Sentence $i is about $topic, and it goes on for a while, with commas, '
        'so that it reads like a real paragraph of a real post.</p>',
].join('\n');

const _excerpt =
    '<p>Sentence 0 is about gardens, and it goes on for a while, with commas…</p>'
    '<p><a href="/post">Continue reading</a></p>';

final _url = Uri.parse('https://blog.example/2026/post');

void main() {
  group('looksCutOff', () {
    test('a short feed text, or one that ends like an excerpt', () {
      expect(looksCutOff(_excerpt), isTrue);
      expect(looksCutOff(_prose(40)), isFalse);
      expect(looksCutOff('${_prose(40)}<p>And then…</p>'), isTrue);
      expect(looksCutOff('${_prose(40)}<p><a href="x">Read more</a></p>'), isTrue);
    });
  });

  group('extractArticle', () {
    test('finds a WordPress body, leaving the sidebar, comments and sharing out', () {
      final page =
          '''
        <html><body>
          <header><nav><a href="/">Home</a></nav></header>
          <div class="site-content has-sidebar">
            <article>
              <h1 class="entry-title">On gardens</h1>
              <div class="entry-content">${_prose(30)}
                <div class="sharedaddy">Share this: <a href="#">Twitter</a></div>
                <p><img src="/pictures/rose.jpg" alt="A rose"></p>
              </div>
            </article>
            <aside class="widget-area">${_prose(3, topic: 'widgets')}</aside>
            <div id="comments">${_prose(5, topic: 'comments')}</div>
          </div>
        </body></html>''';
      final article = extractArticle(page, _url, feedHtml: _excerpt, title: 'On gardens');
      expect(article.outcome, ArticleOutcome.whole);
      final text = plainText(article.html!);
      expect(text, contains('Sentence 29 is about gardens'));
      expect(text, isNot(contains('widgets')));
      expect(text, isNot(contains('comments')));
      expect(text, isNot(contains('Share this')));
      expect(text, isNot(contains('On gardens')), reason: 'the title is shown above the text');
      expect(article.html, contains('https://blog.example/pictures/rose.jpg'));
    });

    test('without a named body, takes the element with the most paragraphs', () {
      final page =
          '''
        <html><body>
          <div class="x1"><a href="/a">Link one</a> <a href="/b">Link two</a></div>
          <div class="x2"><div class="x3">${_prose(25)}</div></div>
          <div class="x4">${_prose(2, topic: 'other things')}</div>
        </body></html>''';
      final article = extractArticle(page, _url, feedHtml: _excerpt);
      expect(article.outcome, ArticleOutcome.whole);
      expect(plainText(article.html!), isNot(contains('other things')));
    });

    test('a paywalled page keeps its free part and says so', () {
      final page =
          '''
        <html><head><script type="application/ld+json">
          {"@type": "NewsArticle", "isAccessibleForFree": false}
        </script></head><body>
          <div class="available-content"><div class="body markup">${_prose(12)}</div></div>
          <div class="paywall"><h2>Keep reading with a 7-day free trial</h2></div>
        </body></html>''';
      final article = extractArticle(page, _url, feedHtml: _excerpt);
      expect(article.outcome, ArticleOutcome.paywalled);
      expect(plainText(article.html!), contains('Sentence 11'));
      expect(plainText(article.html!), isNot(contains('free trial')));
    });

    test('a paywalled page with nothing past the feed is still marked', () {
      final page = '<html><body><div class="paywall">Subscribe to read</div></body></html>';
      final article = extractArticle(page, _url, feedHtml: _excerpt);
      expect(article.outcome, ArticleOutcome.paywalled);
      expect(article.html, isNull);
    });

    test('a dormant paywall element on a free post is not a paywall', () {
      final page =
          '<html><body><article>${_prose(30)}</article>'
          '<div class="paywall-container"><span>&nbsp;</span>Share</div></body></html>';
      expect(extractArticle(page, _url, feedHtml: _excerpt).outcome, ArticleOutcome.whole);
    });

    test('a page that does not continue the feed text is not used', () {
      // A link post: its address is someone else's article.
      final page = '<html><body><article>${_prose(30, topic: 'boats')}</article></body></html>';
      final article = extractArticle(page, _url, feedHtml: _excerpt);
      expect(article.outcome, ArticleOutcome.nothingMore);
      expect(article.html, isNull);
    });

    test('a comic, all picture, is not replaced by the small print of its page', () {
      const comic = '<img src="https://imgs.example/comics/sky.png" title="Far away." alt="Sky" />';
      String page(String around) =>
          '<html><body><div id="comic"><img src="//imgs.example/comics/sky.png"></div>'
          '<div id="bottom">$around${_prose(6, topic: 'licenses')}</div></body></html>';
      expect(extractArticle(page(''), _url, feedHtml: comic).outcome, ArticleOutcome.nothingMore);
      expect(
        extractArticle(
          page('<img src="//imgs.example/comics/sky.png">'),
          _url,
          feedHtml: comic,
        ).outcome,
        ArticleOutcome.whole,
        reason: 'text around the same picture does continue it',
      );
    });

    test('a short post that the feed already had whole is left alone', () {
      final feed = _prose(3);
      final page = '<html><body><article>${_prose(3)}</article></body></html>';
      expect(extractArticle(page, _url, feedHtml: feed).outcome, ArticleOutcome.nothingMore);
    });
  });
}
