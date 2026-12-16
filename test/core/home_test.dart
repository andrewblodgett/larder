import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/home.dart';
import 'package:larder/core/store.dart';

Blog blog(int id, String title, {int? lastDay, Level level = Level.normal}) => Blog(
  id: id,
  feedUrl: Uri.parse('https://$id.example/feed'),
  title: title,
  siteUrl: null,
  level: level,
  lastFetch: null,
  lastPost: lastDay == null ? null : DateTime.utc(2026, 12, lastDay),
  error: null,
  followed: DateTime.utc(2026),
);

List<String> titles(List<Blog> blogs) => [for (final b in blogs) b.title];

void main() {
  final now = DateTime.utc(2026, 12, 16);

  test('newest post first, blogs that never posted last', () {
    final blogs = [blog(1, 'Old', lastDay: 1), blog(2, 'Never'), blog(3, 'New', lastDay: 9)];
    expect(titles(HomeOrder.take(blogs, now: now).arrange(blogs)), ['New', 'Old', 'Never']);
  });

  test('pinned blogs come first; quiet ones are left off', () {
    final blogs = [
      blog(1, 'New', lastDay: 9),
      blog(2, 'Pinned', lastDay: 1, level: Level.pinned),
      blog(3, 'Quiet', lastDay: 12, level: Level.quiet),
    ];
    expect(titles(HomeOrder.take(blogs, now: now).arrange(blogs)), ['Pinned', 'New']);
  });

  test('a blog that posts after the order is taken stays in its place', () {
    final before = [blog(1, 'A', lastDay: 9), blog(2, 'B', lastDay: 5)];
    final order = HomeOrder.take(before, now: now);
    final after = [blog(1, 'A', lastDay: 9), blog(2, 'B', lastDay: 15)];
    expect(titles(order.arrange(after)), ['A', 'B']);
    expect(titles(HomeOrder.take(after, now: now).arrange(after)), ['B', 'A']);
  });

  test('a blog followed since the order was taken goes first', () {
    final before = [blog(1, 'A', lastDay: 9)];
    final order = HomeOrder.take(before, now: now);
    final after = [...before, blog(2, 'Just followed', lastDay: 1)];
    expect(titles(order.arrange(after)), ['Just followed', 'A']);
  });

  test('changing a level applies at once, without reordering the rest', () {
    final blogs = [blog(1, 'A', lastDay: 9), blog(2, 'B', lastDay: 5), blog(3, 'C', lastDay: 1)];
    final order = HomeOrder.take(blogs, now: now);
    final changed = [blogs[0], blogs[1], blog(3, 'C', lastDay: 1, level: Level.pinned)];
    expect(titles(order.arrange(changed)), ['C', 'A', 'B']);
  });

  test('knows its age', () {
    final order = HomeOrder.take(const [], now: now);
    expect(
      order.olderThan(const Duration(hours: 1), now: now.add(const Duration(minutes: 30))),
      isFalse,
    );
    expect(
      order.olderThan(const Duration(hours: 1), now: now.add(const Duration(hours: 2))),
      isTrue,
    );
  });

  test('with scores, the higher score first, ties newest first', () {
    final blogs = [blog(1, 'A', lastDay: 9), blog(2, 'B', lastDay: 1), blog(3, 'C', lastDay: 5)];
    final order = HomeOrder.take(blogs, scores: {1: 0.2, 2: 0.6, 3: 0.2}, now: now);
    expect(titles(order.arrange(blogs)), ['B', 'A', 'C']);
  });

  test('a Quiet blog with a post sure enough comes through, in its place', () {
    final blogs = [blog(1, 'A', lastDay: 9), blog(2, 'Quiet', lastDay: 1, level: Level.quiet)];
    final order = HomeOrder.take(
      blogs,
      scores: {1: 0.2, 2: 0.9},
      throughQuiet: {
        2: {42},
      },
      now: now,
    );
    expect(titles(order.arrange(blogs)), ['Quiet', 'A']);
  });
}
