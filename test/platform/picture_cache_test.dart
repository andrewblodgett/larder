import 'dart:io';
import 'dart:typed_data';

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

  group('see-through pictures are told apart by their header', () {
    /// The start of a PNG: its signature and header, with [colorType], then
    /// [chunks] (each a 4-letter type, empty) and the data.
    Uint8List png(int colorType, [List<String> chunks = const []]) {
      List<int> chunk(String type, List<int> data) => [
        ...(ByteData(4)..setUint32(0, data.length)).buffer.asUint8List(),
        ...type.codeUnits,
        ...data,
        0, 0, 0, 0, // the checksum, unread
      ];
      return Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        ...chunk('IHDR', [0, 0, 0, 1, 0, 0, 0, 1, 8, colorType, 0, 0, 0]),
        for (final type in chunks) ...chunk(type, const []),
        ...chunk('IDAT', const []),
      ]);
    }

    test('a PNG with alpha, or a transparent color, is see-through', () {
      expect(PictureData(png(6), svg: false).seeThrough, isTrue);
      expect(PictureData(png(4), svg: false).seeThrough, isTrue);
      expect(PictureData(png(3, ['PLTE', 'tRNS']), svg: false).seeThrough, isTrue);
    });

    test('an opaque PNG or a JPEG is not, and an SVG always is', () {
      expect(PictureData(png(2), svg: false).seeThrough, isFalse);
      expect(PictureData(png(3, ['PLTE']), svg: false).seeThrough, isFalse);
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 16]);
      expect(PictureData(jpeg, svg: false).seeThrough, isFalse);
      expect(PictureData(Uint8List.fromList('<svg/>'.codeUnits), svg: true).seeThrough, isTrue);
    });
  });
}
