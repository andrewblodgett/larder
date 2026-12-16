/// How much of a post is not plain prose: its pictures, tables, equations and
/// code. These slow reading down (or speed it up: a picture is looked at, not
/// read), so the read time model (PLAN.md §6) takes them into account.
library;

import 'document.dart';
import 'from_html.dart';

class ContentCounts {
  const ContentCounts({this.pictures = 0, this.tables = 0, this.equations = 0, this.code = 0});

  factory ContentCounts.of(Document document) {
    final blocks = document.allBlocks.toList();
    return ContentCounts(
      pictures: document.pictures.length,
      tables: blocks.whereType<TableBlock>().length,
      equations:
          blocks.whereType<MathBlock>().length + document.allInlines.whereType<MathInline>().length,
      code: blocks.whereType<CodeBlock>().length,
    );
  }

  /// Counts a post's HTML, converting it as the reader would.
  factory ContentCounts.ofHtml(String html, Uri postUrl) =>
      ContentCounts.of(documentFromHtml(html, postUrl));

  static const none = ContentCounts();

  final int pictures;
  final int tables;
  final int equations;

  /// Code blocks (not code words inside a sentence).
  final int code;

  @override
  bool operator ==(Object other) =>
      other is ContentCounts &&
      other.pictures == pictures &&
      other.tables == tables &&
      other.equations == equations &&
      other.code == code;

  @override
  int get hashCode => Object.hash(pictures, tables, equations, code);

  @override
  String toString() =>
      'ContentCounts($pictures pictures, $tables tables, '
      '$equations equations, $code code)';
}

/// [ContentCounts.ofHtml], or null if converting the HTML fails. Counting is
/// a side matter: a post the converter trips on must not stop a refresh.
ContentCounts? countSafely(String html, Uri postUrl) {
  try {
    return ContentCounts.ofHtml(html, postUrl);
  } on Object {
    return null;
  }
}
