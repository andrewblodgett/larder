import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/opml.dart';

void main() {
  test('feeds are read from folders and all, each once, in order', () {
    final feeds = readOpml('''<?xml version="1.0"?>
      <opml version="1.0"><head><title>From NewsBlur</title></head><body>
        <outline text="Essays" title="Essays">
          <outline type="rss" text="Alice" xmlUrl="https://alice.example/feed" htmlUrl="https://alice.example/"/>
          <outline type="rss" title="Bob" xmlUrl="https://bob.example/rss"/>
        </outline>
        <outline type="rss" text="Alice again" xmlUrl="https://alice.example/feed"/>
        <outline type="rss" text="Not a web feed" xmlUrl="ftp://carol.example/feed"/>
        <outline text="A folder with nothing"/>
      </body></opml>''');
    expect([for (final feed in feeds) feed.title], ['Alice', 'Bob']);
    expect(feeds.first.siteUrl, Uri.parse('https://alice.example/'));
    expect(feeds.last.feedUrl, Uri.parse('https://bob.example/rss'));
  });

  test('what is written reads back the same', () {
    final feeds = [
      OpmlFeed(
        feedUrl: Uri.parse('https://alice.example/feed?x=1&y=2'),
        title: 'Alice & <Co>',
        siteUrl: Uri.parse('https://alice.example/'),
      ),
      OpmlFeed(feedUrl: Uri.parse('https://bob.example/rss'), title: 'Bob'),
    ];
    final again = readOpml(writeOpml(feeds));
    expect(
      [for (final f in again) (f.feedUrl, f.title, f.siteUrl)],
      [for (final f in feeds) (f.feedUrl, f.title, f.siteUrl)],
    );
  });

  test('a file that is not OPML says so', () {
    expect(() => readOpml('not xml'), throwsFormatException);
    expect(() => readOpml('<rss><channel/></rss>'), throwsFormatException);
  });
}
