import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/home.dart';
import 'package:larder/core/store.dart';

HomeCandidate post(int id, int blog, double claim, {bool sure = false}) =>
    HomeCandidate(id: id, blogId: blog, claim: claim, passesQuietBar: sure);

void main() {
  test('the best claim first', () {
    final order = arrangeHome([post(1, 1, 0.2), post(2, 2, 0.9), post(3, 3, 0.5)], const {});
    expect(order, [2, 3, 1]);
  });

  test('pinned blogs first; Quiet ones only with a post the ranker is sure of', () {
    final levels = {1: Level.normal, 2: Level.pinned, 3: Level.quiet};
    final order = arrangeHome([
      post(1, 1, 0.9),
      post(2, 2, 0.1),
      post(3, 3, 0.8),
      post(4, 3, 0.7, sure: true),
    ], levels);
    expect(order, [2, 1, 4]);
  });

  test('no more than two in a row from one blog, while another has posts', () {
    final order = arrangeHome([
      for (var i = 0; i < 5; i++) post(i, 1, 0.9 - i * 0.01),
      post(10, 2, 0.5),
      post(11, 2, 0.4),
    ], const {});
    expect(order, [0, 1, 10, 2, 3, 11, 4]);
  });

  test('a long list stops at its length', () {
    final many = [for (var i = 0; i < homeLength + 50; i++) post(i, i % 7, i.toDouble())];
    expect(arrangeHome(many, const {}), hasLength(homeLength));
  });
}
