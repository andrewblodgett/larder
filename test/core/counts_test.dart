import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/counts.dart';

final url = Uri.parse('https://example.com/post');

void main() {
  test('pictures, tables, equations and code blocks, nested ones too', () {
    final counts = ContentCounts.ofHtml(
      '<p>Prose with \\(x^2\\) and <code>inline code</code>.</p>'
      '<figure><img src="a.png"></figure>'
      '<table><tr><td><img src="b.png"></td><td>\\[y\\]</td></tr></table>'
      '<pre>let x = 1;</pre>'
      '<blockquote><pre>quoted();</pre></blockquote>',
      url,
    );
    expect(counts, const ContentCounts(pictures: 2, tables: 1, equations: 2, code: 2));
  });

  test('plain prose counts nothing', () {
    expect(ContentCounts.ofHtml('<p>Just words.</p>', url), ContentCounts.none);
  });
}
