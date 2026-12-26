import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/store.dart';
import 'package:larder/ui/reader/reading_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Store store;
  late int postId;
  late DateTime now;

  setUp(() {
    store = Store.inMemory();
    final blog = store.addBlog(
      Uri.parse('https://a.example/feed'),
      ParsedFeed(
        title: 'A',
        siteUrl: null,
        posts: [ParsedPost(guid: 'a', title: 'A', url: null, published: null, html: '')],
      ),
    );
    postId = store.postsOf(blog).single.id;
    now = DateTime.utc(2026, 12, 16, 9);
  });

  tearDown(() => store.close());

  ReadingSession open() => ReadingSession(store, postId, clock: () => now);
  void wait(int seconds) => now = now.add(Duration(seconds: seconds));

  test('active time and the farthest depth are saved, in pieces that add up', () {
    final session = open();
    for (var i = 0; i < 6; i++) {
      wait(10);
      session.touch();
    }
    session.reached(0.5);
    session.save();
    wait(10);
    session.touch();
    session.reached(0.3); // scrolled back up: still 0.5
    session.end();
    final record = store.readingRecords().single;
    expect(record.activeTime, const Duration(seconds: 70));
    expect(record.depth, 0.5);
  });

  test('the last save keeps even a small gain in depth', () {
    final session = open();
    wait(5);
    session.touch();
    session.reached(0.88);
    session.save();
    session.reached(0.92);
    session.save(); // too small to save on its own
    session.end();
    expect(store.readingRecords().single.depth, 0.92);
  });

  test('a post put back as Larder starts is not being read until you do something', () {
    final session = ReadingSession(store, postId, attended: false, clock: () => now);
    wait(3600);
    session.touch();
    wait(20);
    session.end();
    expect(store.readingRecords().single.activeTime, const Duration(seconds: 20));
  });

  test('walking away stops the clock', () {
    final session = open();
    wait(10);
    session.touch();
    wait(3600);
    session.end();
    expect(store.readingRecords().single.activeTime, const Duration(seconds: 40));
  });
}
