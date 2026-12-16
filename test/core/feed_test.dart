import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/dates.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/text.dart';

final base = Uri.parse('https://example.com/feed.xml');

const rss = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
  <channel>
    <title>Alice's Blog</title>
    <link>https://example.com/</link>
    <item>
      <title>Open Thread 12</title>
      <link>/2026/12/open-thread-12</link>
      <guid isPermaLink="false">post-12</guid>
      <pubDate>Tue, 15 Dec 2026 09:30:00 +0000</pubDate>
      <description>Short summary</description>
      <content:encoded><![CDATA[<p>The <em>whole</em> post.</p>]]></content:encoded>
    </item>
    <item>
      <title>Q&amp;A: &lt;b&gt;on liberty&lt;/b&gt;</title>
      <link>https://example.com/qa</link>
      <pubDate>3 Dec 2026 18:00 EST</pubDate>
      <description>Only a summary.</description>
    </item>
  </channel>
</rss>''';

const atom = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Bob Writes</title>
  <link rel="self" href="https://bob.example/atom.xml"/>
  <link href="https://bob.example/"/>
  <entry>
    <title type="html">Why the liver is fine</title>
    <id>tag:bob.example,2026:liver</id>
    <link rel="alternate" href="posts/liver/"/>
    <published>2026-11-30T12:00:00-05:00</published>
    <updated>2026-12-01T00:00:00Z</updated>
    <summary>Summary</summary>
    <content type="html">&lt;p&gt;Full text here.&lt;/p&gt;</content>
  </entry>
</feed>''';

const rdf = '''<?xml version="1.0"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
         xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel><title>Old School</title><link>https://old.example/</link></channel>
  <item>
    <title>First</title>
    <link>https://old.example/first</link>
    <dc:date>2026-10-01T08:00:00Z</dc:date>
  </item>
</rdf:RDF>''';

void main() {
  group('RSS 2.0', () {
    final feed = parseFeed(rss, base);

    test('reads the channel', () {
      expect(feed.title, "Alice's Blog");
      expect(feed.siteUrl, Uri.parse('https://example.com/'));
      expect(feed.posts, hasLength(2));
    });

    test('prefers the full post to the summary', () {
      expect(feed.posts[0].html, '<p>The <em>whole</em> post.</p>');
      expect(feed.posts[1].html, 'Only a summary.');
    });

    test('resolves relative links against the feed', () {
      expect(feed.posts[0].url, Uri.parse('https://example.com/2026/12/open-thread-12'));
    });

    test('uses the guid, or the link when there is none', () {
      expect(feed.posts[0].guid, 'post-12');
      expect(feed.posts[1].guid, 'https://example.com/qa');
    });

    test('shows titles as plain text', () {
      expect(feed.posts[1].title, 'Q&A: on liberty');
    });

    test('reads dates in UTC, named zones included', () {
      expect(feed.posts[0].published, DateTime.utc(2026, 12, 15, 9, 30));
      expect(feed.posts[1].published, DateTime.utc(2026, 12, 3, 23));
    });
  });

  group('Atom', () {
    final feed = parseFeed(atom, base);

    test('reads the feed and its alternate link', () {
      expect(feed.title, 'Bob Writes');
      expect(feed.siteUrl, Uri.parse('https://bob.example/'));
    });

    test('reads an entry', () {
      final post = feed.posts.single;
      expect(post.title, 'Why the liver is fine');
      expect(post.guid, 'tag:bob.example,2026:liver');
      expect(post.url, Uri.parse('https://example.com/posts/liver/'));
      expect(post.published, DateTime.utc(2026, 11, 30, 17));
      expect(post.html, '<p>Full text here.</p>');
    });
  });

  test('RSS 1.0 (RDF)', () {
    final feed = parseFeed(rdf, base);
    expect(feed.title, 'Old School');
    expect(feed.posts.single.published, DateTime.utc(2026, 10, 1, 8));
  });

  test('a web page is not a feed', () {
    expect(looksLikeFeed('<!doctype html><html><head>'), isFalse);
    expect(looksLikeFeed(rss), isTrue);
    expect(() => parseFeed('<html><body>hi</body></html>', base), throwsA(isA<FeedFormatError>()));
    expect(() => parseFeed('not xml at all <', base), throwsA(isA<FeedFormatError>()));
  });

  group('dates', () {
    test('RFC 822 variants', () {
      expect(parseFeedDate('Wed, 02 Oct 2002 13:00:00 GMT'), DateTime.utc(2002, 10, 2, 13));
      expect(parseFeedDate('2 Oct 02 13:00 +0200'), DateTime.utc(2002, 10, 2, 11));
      expect(parseFeedDate('Wed, 2 Oct. 2002 08:00:00 -07:00'), DateTime.utc(2002, 10, 2, 15));
    });

    test('unreadable dates are null, not guesses', () {
      expect(parseFeedDate('sometime last week'), isNull);
      expect(parseFeedDate(''), isNull);
      expect(parseFeedDate('Wed, 02 Oct 2002 13:00:00 XYZ'), isNull);
    });

    test('ago', () {
      final now = DateTime.utc(2026, 12, 16, 12);
      expect(ago(now.subtract(const Duration(minutes: 5)), now: now), '5 min ago');
      expect(ago(now.subtract(const Duration(hours: 30)), now: now), 'yesterday');
      expect(ago(now.subtract(const Duration(days: 4)), now: now), '4 days ago');
      expect(ago(now.subtract(const Duration(days: 21)), now: now), '3 weeks ago');
    });
  });

  test('word count ignores markup and scripts', () {
    expect(wordCount("<p>It's a <b>well-known</b> fact.</p><script>var x = 1;</script>"), 4);
  });
}
