/// A post, as the reader shows it: a tree of blocks (paragraphs, headings,
/// pictures, tables…) holding runs of inline content (text, links, footnote
/// references, math).
///
/// HTML from the wild is converted into this once (lib/core/from_html.dart),
/// and the interface only ever draws this. Keeping the two apart means every
/// rule about what a footnote or a picture is lives in plain Dart, where tests
/// can check it, and the widgets stay simple.
///
/// Everything here is immutable and plain data, so a document can be built on
/// a background isolate and sent to the interface.
library;

// --- the document ---

class Document {
  const Document({required this.blocks, required this.footnotes, required this.anchors});

  final List<Block> blocks;

  /// Each footnote's content, by the id its references point to.
  final Map<String, Footnote> footnotes;

  /// Which top-level block holds each element id, for links to `#id` inside
  /// the post.
  final Map<String, int> anchors;

  /// Every picture in the document, footnotes included, in reading order.
  Iterable<Picture> get pictures sync* {
    for (final block in [...blocks, for (final note in footnotes.values) ...note.blocks]) {
      yield* _picturesIn(block);
    }
  }

  /// Every link in the document, footnotes included.
  Iterable<Uri> get links sync* {
    for (final block in [...blocks, for (final note in footnotes.values) ...note.blocks]) {
      yield* _linksIn(block);
    }
  }

  /// Every block, nested ones and footnotes' included.
  Iterable<Block> get allBlocks sync* {
    for (final block in [...blocks, for (final note in footnotes.values) ...note.blocks]) {
      yield* _blocksIn(block);
    }
  }

  /// Every inline, in nested blocks and footnotes too.
  Iterable<Inline> get allInlines => allBlocks.expand(_ownInlines);

  /// Every footnote reference in the document, in reading order.
  Iterable<FootnoteRef> get footnoteRefs sync* {
    for (final block in blocks) {
      yield* _inlinesIn(block).whereType<FootnoteRef>();
    }
  }
}

class Footnote {
  const Footnote({required this.id, required this.label, required this.blocks});

  final String id;

  /// What the reference shows: "1", "2", "*".
  final String label;
  final List<Block> blocks;
}

// --- blocks ---

sealed class Block {
  const Block();
}

class Paragraph extends Block {
  const Paragraph(this.inlines);
  final List<Inline> inlines;
}

class Heading extends Block {
  const Heading(this.level, this.inlines);

  /// 1 to 6, as in <h1>…<h6>.
  final int level;
  final List<Inline> inlines;
}

class Quote extends Block {
  const Quote(this.blocks);
  final List<Block> blocks;
}

class ListBlock extends Block {
  const ListBlock({required this.ordered, required this.items, this.start = 1});

  final bool ordered;

  /// The first item's number, for an ordered list.
  final int start;
  final List<List<Block>> items;
}

class CodeBlock extends Block {
  const CodeBlock(this.text);
  final String text;
}

/// A picture on its own line, with an optional caption.
class Figure extends Block {
  const Figure(this.picture, {this.caption = const []});

  final Picture picture;
  final List<Inline> caption;
}

class MathBlock extends Block {
  const MathBlock(this.tex);
  final String tex;
}

class Rule extends Block {
  const Rule();
}

class TableBlock extends Block {
  const TableBlock(this.rows, {this.caption = const []});

  final List<TableRow> rows;
  final List<Inline> caption;

  int get columnCount => rows.fold(
    0,
    (most, row) => row.cells.fold<int>(0, (sum, cell) => sum + cell.span) > most
        ? row.cells.fold<int>(0, (sum, cell) => sum + cell.span)
        : most,
  );
}

class TableRow {
  const TableRow(this.cells);
  final List<TableCell> cells;
}

class TableCell {
  const TableCell(this.blocks, {this.header = false, this.span = 1});

  final List<Block> blocks;
  final bool header;

  /// How many columns it covers (colspan).
  final int span;
}

/// An expandy box: `<details>` with its `<summary>`.
class Details extends Block {
  const Details({required this.summary, required this.blocks});

  final List<Inline> summary;
  final List<Block> blocks;
}

/// Something the reader cannot show in place (a video, an embedded app),
/// shown as a link to it.
class Embed extends Block {
  const Embed({required this.url, required this.kind});

  final Uri url;

  /// "Video", "Audio", "Embedded page".
  final String kind;
}

// --- inlines ---

sealed class Inline {
  const Inline();
}

/// Bit flags for how a run of text is set.
abstract final class Marks {
  static const none = 0;
  static const italic = 1;
  static const bold = 2;
  static const code = 4;
  static const superscript = 8;
  static const subscript = 16;
  static const strike = 32;
  static const underline = 64;
  static const small = 128;
}

class TextRun extends Inline {
  const TextRun(this.text, {this.marks = Marks.none, this.link});

  final String text;
  final int marks;

  /// Where it goes when clicked, resolved against the post's address. A link
  /// within the post is the post's address plus a fragment (see [Link]).
  final Link? link;

  bool has(int mark) => marks & mark != 0;
}

class Link {
  const Link(this.url, {this.anchor});

  final Uri url;

  /// The id of the element this link scrolls to, when it points inside the
  /// post; null for a link elsewhere.
  final String? anchor;
}

class FootnoteRef extends Inline {
  const FootnoteRef({required this.id, required this.label});

  /// The key of its footnote in [Document.footnotes].
  final String id;
  final String label;
}

class MathInline extends Inline {
  const MathInline(this.tex, {this.display = false, this.link});
  final String tex;

  /// The link it is part of, if any ("about 1.307ⁿ" linking elsewhere).
  final Link? link;

  /// Written to be set on its own line (\[ … \] or $$ … $$). Alone in a
  /// paragraph it becomes a [MathBlock]; among words it is set inline.
  final bool display;
}

class PictureInline extends Inline {
  const PictureInline(this.picture, {this.link});

  final Picture picture;
  final Link? link;
}

class LineBreak extends Inline {
  const LineBreak();
}

// --- pictures ---

class Picture {
  const Picture({
    required this.url,
    this.alt = '',
    this.title = '',
    this.width,
    this.height,
    this.link,
  });

  /// The image to load, resolved, the best size chosen from its srcset.
  final Uri url;

  /// The description, shown if the picture cannot load.
  final String alt;

  /// What a browser shows when you point at the picture (its title), such as
  /// xkcd's hovertext. Shown as the caption of a picture that has none, if it
  /// says something the description does not or the picture is the whole post.
  final String title;

  /// The size the page says it is, when it says, so the reader can keep its
  /// space before it loads.
  final double? width;
  final double? height;

  /// Where the picture links to, if it is wrapped in a link to somewhere other
  /// than a bigger copy of itself.
  final Link? link;

  double? get aspectRatio =>
      width != null && height != null && width! > 0 && height! > 0 ? width! / height! : null;
}

// --- walking the tree ---

Iterable<Block> _children(Block block) => switch (block) {
  Quote(:final blocks) || Details(:final blocks) => blocks,
  ListBlock(:final items) => items.expand((item) => item),
  TableBlock(:final rows) => rows.expand((row) => row.cells).expand((cell) => cell.blocks),
  _ => const [],
};

Iterable<Inline> _ownInlines(Block block) => switch (block) {
  Paragraph(:final inlines) || Heading(:final inlines) => inlines,
  Figure(:final caption) || TableBlock(:final caption) => caption,
  Details(:final summary) => summary,
  _ => const [],
};

/// [block] and every block inside it.
Iterable<Block> _blocksIn(Block block) sync* {
  yield block;
  for (final child in _children(block)) {
    yield* _blocksIn(child);
  }
}

/// Every inline in [block] and the blocks inside it.
Iterable<Inline> _inlinesIn(Block block) sync* {
  yield* _ownInlines(block);
  for (final child in _children(block)) {
    yield* _inlinesIn(child);
  }
}

Iterable<Picture> _picturesIn(Block block) sync* {
  if (block is Figure) yield block.picture;
  for (final inline in _ownInlines(block)) {
    if (inline is PictureInline) yield inline.picture;
  }
  for (final child in _children(block)) {
    yield* _picturesIn(child);
  }
}

Iterable<Uri> _linksIn(Block block) sync* {
  if (block is Embed) yield block.url;
  if (block is Figure && block.picture.link != null) yield block.picture.link!.url;
  for (final inline in _ownInlines(block)) {
    switch (inline) {
      case TextRun(:final link?):
        yield link.url;
      case PictureInline(:final link?):
        yield link.url;
      default:
    }
  }
  for (final child in _children(block)) {
    yield* _linksIn(child);
  }
}
