import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/text.dart';

void main() {
  test('paragraphs never run together, and scripts are not text', () {
    expect(wordCount('<p>end</p><p>Next</p>'), 2);
    expect(wordCount('<li>one</li><li>two</li><br>three<script>var x = 1;</script>'), 3);
    expect(plainText('<p>end</p><p>Next</p>').split('\n').where((l) => l.isNotEmpty), [
      'end',
      'Next',
    ]);
  });

  test('inline elements stay inside their words', () {
    expect(wordCount('<p>un<em>believ</em>able, isn’t it</p>'), 3);
  });
}
