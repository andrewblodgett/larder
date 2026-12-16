import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/buckets.dart';

void main() {
  final now = DateTime.utc(2026, 12, 16);
  final longAgo = DateTime.utc(2025);

  ReadingBucket bucket(int published, int opened, {DateTime? followed}) =>
      bucketOf(published: published, opened: opened, followed: followed ?? longAgo, now: now);

  test('by the share of recent posts opened', () {
    expect(bucket(10, 9), ReadingBucket.most);
    expect(bucket(10, 3), ReadingBucket.sometimes);
    expect(bucket(10, 0), ReadingBucket.rarely);
  });

  test('one post opened is not yet "read most"', () {
    expect(bucket(1, 1), ReadingBucket.sometimes);
  });

  test('a blog followed lately is new, whatever its numbers', () {
    expect(bucket(10, 10, followed: now.subtract(const Duration(days: 3))), ReadingBucket.fresh);
  });

  test('a blog with nothing in the window is not posting', () {
    expect(bucket(0, 0), ReadingBucket.silent);
  });
}
