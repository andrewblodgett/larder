import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/platform/picture_cache.dart';

import '../core/fake_web.dart';

void main() {
  late FakeWeb web;
  late Directory folder;
  late PictureCache cache;

  setUp(() async {
    web = await FakeWeb.start();
    folder = await Directory.systemTemp.createTemp('larder_pictures');
    cache = PictureCache(folder.path);
  });

  tearDown(() => folder.delete(recursive: true));

  test('a picture is downloaded once, then read from disk', () async {
    web.pages['/chart.svg'] = ('image/svg+xml', '<svg xmlns="http://www.w3.org/2000/svg"/>');
    final first = await cache.load(web.url('/chart.svg'));
    final second = await cache.load(web.url('/chart.svg'));
    expect(first.svg, isTrue);
    expect(second.bytes, first.bytes);
    expect(web.requests, ['/chart.svg']);
  });

  test('a missing picture fails once, without a stray unhandled error', () async {
    // Two views asking at once share one download. If the failure also
    // escaped somewhere unlistened, the test zone would report it.
    final url = web.url('/gone.png');
    final a = cache.load(url);
    final b = cache.load(url);
    await expectLater(a, throwsA(isA<PictureError>()));
    await expectLater(b, throwsA(isA<PictureError>()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(web.requests, ['/gone.png']);
  });

  test('pruning removes the pictures shown longest ago, down to the limit', () async {
    final now = DateTime(2026, 6, 1);
    File put(String name, int bytes, Duration ago) => File('${folder.path}/$name')
      ..writeAsBytesSync(List.filled(bytes, 0))
      ..setLastModifiedSync(now.subtract(ago));
    put('old', 100, const Duration(days: 30));
    put('older', 100, const Duration(days: 60));
    put('recent', 100, const Duration(days: 1));
    put('arriving.part', 100, const Duration(minutes: 1));
    put('abandoned.part', 100, const Duration(days: 2));

    await cache.prune(limit: 150, now: now);

    final left = folder.listSync().map((entry) => entry.uri.pathSegments.last).toSet();
    expect(left, {'recent', 'arriving.part'});
  });
}
