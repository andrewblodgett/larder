import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/search.dart';

void main() {
  test('a query quotes every word and lets the last be unfinished', () {
    expect(textQuery('feed rea'), '"feed" "rea"*');
    expect(textQuery('"AND" (near)'), '"AND" "near"*');
    expect(textQuery(' ?! '), isNull);
  });

  test('a snippet loses its marks and keeps where they were', () {
    final (text, spans) = unmark(
      '  one ${matchStart}two$matchEnd\n\n three ${matchStart}four$matchEnd',
    );
    expect(text, 'one two three four');
    expect([for (final (s, e) in spans) text.substring(s, e)], ['two', 'four']);
  });

  test('a blog is found by the starts of the words of its name, in order', () {
    expect(namesBlog('Slate Star Codex', 'sla'), isTrue);
    expect(namesBlog('Slate Star Codex', 'star co'), isTrue);
    expect(namesBlog('Slate Star Codex', 'co star'), isFalse);
    expect(namesBlog('Slate Star Codex', 'tar'), isFalse);
    expect(namesBlog('Slate Star Codex', ''), isFalse);
  });
}
