/// Plain text from a post's HTML: what it says, without the markup.
library;

import 'package:html/parser.dart' as html;

/// Elements whose text is not part of what a reader reads.
const _skipped = ['script', 'style', 'noscript', 'template', 'svg'];

/// The visible text of [fragment], with block elements on their own lines.
String plainText(String fragment) {
  final document = html.parseFragment(fragment);
  for (final tag in _skipped) {
    for (final element in document.querySelectorAll(tag)) {
      element.remove();
    }
  }
  return document.text ?? '';
}

/// How many words [fragment] has, counted the way a reader would: runs of
/// letters or digits, with apostrophes and hyphens inside a word kept in it.
int wordCount(String fragment) => _word.allMatches(plainText(fragment)).length;

final _word = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);
