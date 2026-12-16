import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/fetch.dart';

void main() {
  group('decoding a response', () {
    test('UTF-8 by default, bad bytes replaced rather than failing', () {
      expect(decodeBody(utf8.encode('café'), null), 'café');
      expect(decodeBody([0x61, 0xFF, 0x62], 'utf-8'), 'a\uFFFDb');
    });

    test('Latin-1 and Windows-1252, with its curly quotes and dashes', () {
      expect(decodeBody([0x63, 0x61, 0x66, 0xE9], 'ISO-8859-1'), 'café');
      // Curly quotes, an em dash and the euro sign.
      expect(
        decodeBody([0x93, 0x49, 0x74, 0x92, 0x73, 0x94, 0x20, 0x97, 0x20, 0x80], 'windows-1252'),
        '\u201CIt\u2019s\u201D \u2014 \u20AC',
      );
    });
  });
}
