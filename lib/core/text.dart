/// Plain text from a post's HTML: what it says, without the markup.
library;

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

/// Elements whose text is not part of what a reader reads.
const _skipped = ['script', 'style', 'noscript', 'template', 'svg'];

/// Elements that start a new line of text, so the last word of one and the
/// first of the next never run together.
const _blocks = {
  'p',
  'div',
  'li',
  'ul',
  'ol',
  'dl',
  'dt',
  'dd',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'pre',
  'figure',
  'figcaption',
  'table',
  'tr',
  'td',
  'th',
  'section',
  'article',
  'header',
  'footer',
  'aside',
  'hr',
  'br',
  'details',
  'summary',
};

/// The visible text of [fragment], with block elements on their own lines.
String plainText(String fragment) {
  final text = StringBuffer();
  void walk(dom.Node node) {
    if (node is dom.Text) {
      text.write(node.data);
      return;
    }
    if (node is dom.Element) {
      if (_skipped.contains(node.localName)) return;
      final block = _blocks.contains(node.localName);
      if (block) text.write('\n');
      node.nodes.forEach(walk);
      if (block) text.write('\n');
      return;
    }
    node.nodes.forEach(walk);
  }

  walk(html.parseFragment(fragment));
  return text.toString();
}

/// How many words [fragment] has, counted the way a reader would: runs of
/// letters or digits, with apostrophes and hyphens inside a word kept in it.
int wordCount(String fragment) => _word.allMatches(plainText(fragment)).length;

final _word = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);
