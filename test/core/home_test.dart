import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/home.dart';
import 'package:larder/core/store.dart';

HomeCandidate post(int id, int blog, double claim, {double? drawn, bool sure = false}) =>
    HomeCandidate(id: id, blogId: blog, claim: claim, drawnClaim: drawn, passesQuietBar: sure);

/// A Home with room for everything, unless given a [length].
List<int> arrange(List<HomeCandidate> posts, Map<int, Level> levels, {int length = 100}) => [
  for (final place in arrangeHome(posts, levels, length: length)) place.id,
];

void main() {
  test('the best claim first', () {
    final order = arrange([post(1, 1, 0.2), post(2, 2, 0.9), post(3, 3, 0.5)], const {});
    expect(order, [2, 3, 1]);
  });

  test('pinned blogs first; Quiet ones only with a post the ranker is sure of', () {
    final levels = {1: Level.normal, 2: Level.pinned, 3: Level.quiet};
    final order = arrange([
      post(1, 1, 0.9),
      post(2, 2, 0.1),
      post(3, 3, 0.8),
      post(4, 3, 0.7, sure: true),
    ], levels);
    expect(order, [2, 1, 4]);
  });

  test('no more than two in a row from one blog, while another has posts', () {
    final order = arrange([
      for (var i = 0; i < 5; i++) post(i, 1, 0.9 - i * 0.01),
      post(10, 2, 0.5),
      post(11, 2, 0.4),
    ], const {});
    expect(order, [0, 1, 10, 2, 3, 11, 4]);
  });

  test('the best posts fill Home, and no more than fit', () {
    final many = [for (var i = 0; i < 50; i++) post(i, i % 7, i.toDouble())];
    expect(arrange(many, const {}, length: 4), [49, 48, 47, 46]);
  });

  test('pinned blogs take half of Home, and more only if nothing else would fill it', () {
    const levels = {1: Level.pinned, 2: Level.pinned};
    final pinned = [for (var i = 0; i < 8; i++) post(i, 1 + i % 2, 9.0 - i)];
    final others = [for (var i = 10; i < 18; i++) post(i, i, 1)];
    Iterable<int> pinnedOf(List<int> order) => order.where((id) => id < 10);

    final full = arrange([...pinned, ...others], levels, length: 8);
    expect(full.take(4), [0, 1, 2, 3]);
    expect(pinnedOf(full), hasLength(4));

    final short = arrange([...pinned, ...others.take(2)], levels, length: 8);
    expect(short, hasLength(8));
    expect(pinnedOf(short), hasLength(6));
  });

  test('luck fills only the last places, with one post from each new blog', () {
    final read = [for (var i = 0; i < 20; i++) post(i, i % 5, 0.9 - i * 0.01, drawn: 0.5)];
    // A news feed you never open, with a lucky draw for all of it.
    final news = [for (var i = 100; i < 150; i++) post(i, 50, 0.05, drawn: 2 + i / 1000)];
    final other = [post(200, 60, 0.04, drawn: 1), post(201, 61, 0.03, drawn: 0.1)];
    final order = arrange([...read, ...news, ...other], const {}, length: 12);
    expect(order.take(10), [for (var i = 0; i < 10; i++) i]);
    expect(order.skip(10), [149, 200]);
  });

  test('each place a blog has makes its next harder to get', () {
    final news = [for (var i = 0; i < 10; i++) post(i, 1, 0.5)];
    final others = [for (var i = 20; i < 24; i++) post(i, i, 0.3)];
    final order = arrange([...news, ...others], const {}, length: 5);
    // 0.5 and 0.35 beat 0.3, but 0.245 does not.
    expect(order, [9, 8, 23, 22, 21]);
  });

  test('each place says what won it: a pin, a claim, or a turn for the blog', () {
    final places = arrangeHome(
      [
        post(1, 1, 0.1, drawn: 0.1),
        for (var i = 10; i < 20; i++) post(i, i % 2, 0.5, drawn: 0.5),
        post(30, 3, 0.1, drawn: 0.9),
      ],
      const {1: Level.pinned},
      length: 6,
    );
    final wonBy = {for (final place in places) place.id: place.wonBy};
    expect(wonBy[30], WonBy.turn);
    expect({for (final id in wonBy.keys.where((id) => id.isOdd)) wonBy[id]}, {WonBy.pin});
    expect(
      {for (final id in wonBy.keys.where((id) => id.isEven && id < 30)) wonBy[id]},
      {WonBy.claim},
    );
  });

  group('the post that takes the place of one turned down', () {
    int? replacement(int place, List<int> blogs, List<HomeCandidate> posts) =>
        replacementFor(place, blogs, posts, const {5: Level.quiet})?.id;

    test('has the best claim, less for each place its blog has', () {
      final posts = [post(1, 1, 0.5), post(2, 2, 0.4), post(3, 3, 0.2)];
      expect(replacement(2, [7, 8, 9], posts), 1);
      expect(replacement(2, [1, 8, 9], posts), 2); // 0.5 × 0.7 is less than 0.4
      expect(replacement(0, [1, 8, 9], posts), 1, reason: 'the place given up does not count');
    });

    test('is not a third in a row from its blog, nor from a Quiet one', () {
      final posts = [post(1, 1, 0.9), post(2, 2, 0.1), post(5, 5, 0.8)];
      expect(replacement(1, [1, 9, 1], posts), 2);
      expect(replacement(0, [9, 1, 1], posts), 2);
      expect(replacement(1, [1, 9, 1], [posts.first]), 1, reason: 'better than none');
      expect(replacement(0, [9], const []), isNull);
    });
  });

  test("Home's day runs from four in the morning", () {
    final evening = homeDay(DateTime(2027, 1, 31, 23));
    expect(homeDay(DateTime(2027, 2, 1, 3, 59)), evening);
    expect(homeDay(DateTime(2027, 2, 1, 4)), isNot(evening));
  });
}
