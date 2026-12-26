/// Converting a post's HTML, as a feed delivers it, into a [Document].
///
/// Blogs are written with many tools (Substack, WordPress, Jekyll, Hugo, Ghost,
/// hand-written HTML), and each marks up pictures, footnotes and math its own
/// way. This file knows those ways. It works in three passes:
///
///  1. **Clean:** drop what is not part of the post (scripts, styles,
///     subscribe buttons, share widgets, Substack's image-expand icons).
///  2. **Footnotes:** find every link that is a footnote reference and the
///     footnote it points to (see [_findFootnotes]).
///  3. **Convert:** walk the tree, turning block elements into [Block]s and
///     everything inside them into [Inline]s, resolving every URL against the
///     post's address and choosing each picture's best size.
library;

import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import 'document.dart';
import 'mathml.dart';

/// How wide, in pixels, pictures are fetched: about twice the reading column,
/// for HiDPI screens.
const pictureTargetWidth = 1400;

Document documentFromHtml(String source, Uri postUrl) {
  final root = html.parseFragment(source);
  _clean(root);
  final footnotes = _findFootnotes(root, postUrl);
  final converter = _Converter(postUrl, footnotes.refs);
  final blocks = _comicCaptioned(converter.topLevel(_unwrap(root.nodes)));
  final notes = <String, Footnote>{
    for (final note in footnotes.notes)
      note.id: Footnote(
        id: note.id,
        label: note.label,
        blocks: _Converter(postUrl, footnotes.refs).blocks(note.content),
      ),
  };
  return Document(blocks: blocks, footnotes: notes, anchors: converter.anchors);
}

/// [blocks], and if a picture is all there is (a comic), its pointing text as
/// the caption, even one that repeats the description, as in xkcd's feed: the
/// two then hold the joke, which nothing else would show.
List<Block> _comicCaptioned(List<Block> blocks) => switch (blocks) {
  [Figure(:final picture, caption: [])] when picture.title.isNotEmpty => [
    Figure(picture, caption: [TextRun(picture.title)]),
  ],
  _ => blocks,
};

// --- 1. cleaning ---

/// Classes of things that are not part of the post itself.
const _junkClasses = [
  'subscription-widget-wrap',
  'subscription-widget',
  'subscribe-widget',
  'button-wrapper',
  'share-dialog',
  'image-link-expand',
  'post-footer',
  'sharedaddy',
  'jp-relatedposts',
  'wp-block-buttons',
  'easy-footnote-margin-adjust',
];

const _junkTags = ['style', 'form', 'button', 'input', 'select', 'textarea', 'nav', 'template'];

void _clean(dom.DocumentFragment root) {
  for (final tag in _junkTags) {
    for (final element in root.querySelectorAll(tag).toList()) {
      element.remove();
    }
  }
  for (final script in root.querySelectorAll('script').toList()) {
    // MathJax keeps its TeX in scripts; every other script goes.
    if (!(script.attributes['type'] ?? '').startsWith('math/tex')) script.remove();
  }
  for (final name in _junkClasses) {
    for (final element in root.querySelectorAll('.$name').toList()) {
      // An easy-footnote anchor span is a footnote's target: keep its id on
      // its parent rather than lose it.
      final id = element.id;
      if (id.isNotEmpty && element.parent != null && element.parent!.id.isEmpty) {
        element.parent!.id = id;
      }
      element.remove();
    }
  }
  // Lazy-loading plugins put a copy of each picture in <noscript> for
  // browsers without scripts. Where the lazy picture is there too, the copy
  // would show it twice.
  for (final noscript in root.querySelectorAll('noscript').toList()) {
    final parent = noscript.parent;
    final hasLazyTwin =
        parent != null && parent.children.any((c) => c != noscript && c.localName == 'img');
    if (hasLazyTwin) noscript.remove();
  }
  // Inline SVG is almost always an icon (share, expand, like); pictures come
  // as <img>.
  for (final svg in root.querySelectorAll('svg').toList()) {
    svg.remove();
  }
}

/// A post wrapped in a single <div> or <article> is the same post unwrapped,
/// and unwrapping it lets anchors point at real blocks.
List<dom.Node> _unwrap(List<dom.Node> nodes) {
  var current = nodes;
  while (true) {
    final meaningful = current.where(
      (n) => n is dom.Element || (n is dom.Text && n.text.trim().isNotEmpty),
    );
    if (meaningful.length != 1) return current;
    final only = meaningful.first;
    if (only is! dom.Element || !['div', 'article', 'section', 'main'].contains(only.localName)) {
      return current;
    }
    current = only.nodes;
  }
}

// --- 2. footnotes ---

class _FoundNote {
  _FoundNote(this.id, this.label, this.content);

  final String id;
  final String label;
  final List<dom.Node> content;
}

class _Footnotes {
  _Footnotes(this.refs, this.notes);

  /// Each reference link, and what it becomes.
  final Map<dom.Element, FootnoteRef> refs;
  final List<_FoundNote> notes;
}

/// Finds footnote references and their footnotes.
///
/// A link is a footnote reference when it points to an element of this post
/// that comes *after* it, and it looks like one: it is set in superscript, or
/// marked as one by class, `rel` or `role` (Substack's `footnote-anchor`,
/// kramdown's `footnote`, WordPress plugins' `easy-footnote`, the DPUB
/// `doc-noteref` role). This catches the named conventions and the general
/// case of an `#anchor` in a `<sup>` pointing further down.
///
/// A footnote's content is the element the link points to. When that element
/// is only a marker (an empty span, or a number linking back), its nearest
/// enclosing list item, footnote <div> or paragraph is used instead. Links back
/// to the reference ("↩") are removed from the content.
_Footnotes _findFootnotes(dom.DocumentFragment root, Uri postUrl) {
  final all = root.querySelectorAll('*');
  final order = <dom.Element, int>{for (var i = 0; i < all.length; i++) all[i]: i};
  final byId = <String, dom.Element>{};
  for (final element in all) {
    if (element.id.isNotEmpty) byId.putIfAbsent(element.id, () => element);
    final name = element.localName == 'a' ? element.attributes['name'] : null;
    if (name != null && name.isNotEmpty) byId.putIfAbsent(name, () => element);
  }

  final refs = <dom.Element, FootnoteRef>{};
  final notes = <String, _FoundNote>{};
  for (final link in root.querySelectorAll('a[href]')) {
    final id = _fragmentWithin(link.attributes['href']!, postUrl);
    if (id == null) continue;
    final target = byId[id];
    if (target == null || !_looksLikeReference(link)) continue;
    if ((order[target] ?? -1) <= (order[link] ?? 0)) continue; // must point further down
    final container = _noteContainer(target);
    if (container == null || container.contains(link)) continue;
    final label = _label(link.text);
    refs[link] = FootnoteRef(id: id, label: label);
    notes.putIfAbsent(id, () => _FoundNote(id, label, _noteContent(container, link, postUrl)));
    _removeArrowLinks(container);
  }
  return _Footnotes(refs, notes.values.toList());
}

bool _looksLikeReference(dom.Element link) {
  if (_markedAsFootnote(link) || link.querySelector('sup') != null) return true;
  // <sup><a>, or one element further out: <sup><span><a>.
  var up = link.parent;
  for (var level = 0; up != null && level < 2; level++, up = up.parent) {
    if (up.localName == 'sup' || _markedAsFootnote(up)) return true;
  }
  return false;
}

bool _markedAsFootnote(dom.Element element) {
  final attributes = [
    element.className,
    element.attributes['rel'] ?? '',
    element.attributes['role'] ?? '',
    element.id,
  ].join(' ').toLowerCase();
  return attributes.contains('footnote') ||
      attributes.contains('noteref') ||
      attributes.contains('fnref');
}

/// The element whose content is the footnote.
dom.Element? _noteContainer(dom.Element target) {
  dom.Element? element = target;
  while (element != null) {
    final tag = element.localName;
    final classes = element.className.toLowerCase().split(RegExp(r'\s+'));
    // The target's own text is a marker's (a number) only when the target is
    // inside the note; a paragraph pointed at directly is the note itself.
    final markerLength = element == target ? 0 : _label(target.text).length;
    final isNote =
        tag == 'li' ||
        tag == 'aside' ||
        (tag == 'div' && classes.any((c) => c == 'footnote' || c == 'easy-footnote-single')) ||
        (tag == 'p' && element.text.trim().length > markerLength + 2);
    if (isNote) return element;
    if (tag == 'div' && _hasRealText(element, target)) return element;
    element = element.parent;
  }
  return null;
}

/// Whether [element] holds more text than just [marker]'s.
bool _hasRealText(dom.Element element, dom.Element marker) =>
    element.text.trim().length > marker.text.trim().length + 2;

/// The footnote's nodes, without its links back to the text.
List<dom.Node> _noteContent(dom.Element container, dom.Element ref, Uri postUrl) {
  final copy = container.clone(true);
  for (final link in copy.querySelectorAll('a').toList()) {
    final href = link.attributes['href'];
    final back = href == null ? null : _fragmentWithin(href, postUrl);
    final classes = link.className.toLowerCase();
    final text = link.text.trim();
    // Only a short link (an arrow or the note's number) is taken as a link
    // back by its address alone; "see the references" is part of the note.
    final pointsBack =
        back != null &&
        (back == ref.id ||
            back == ref.parent?.id ||
            (text.length <= 4 && (back.contains('ref') || back.startsWith('footnote-anchor'))));
    if (pointsBack ||
        classes.contains('backref') ||
        classes.contains('reversefootnote') ||
        classes.contains('to-top') ||
        classes.contains('footnote-number') ||
        _arrows.contains(text)) {
      link.remove();
    }
  }
  return copy.nodes;
}

/// Removes "↩"-style links from a footnote where it stands at the end of the
/// post: the popover makes them unneeded, and the arrow is drawn by an emoji
/// font. A numbered link back (Substack's) stays, as it is the note's number.
void _removeArrowLinks(dom.Element container) {
  for (final link in container.querySelectorAll('a').toList()) {
    final classes = link.className.toLowerCase();
    if (_arrows.contains(link.text.trim()) ||
        classes.contains('backref') ||
        classes.contains('reversefootnote') ||
        classes.contains('to-top')) {
      link.remove();
    }
  }
}

const _arrows = ['↩', '↩︎', '↑', '^', '⏎'];

String _label(String text) {
  final trimmed = text.trim().replaceAll(RegExp(r'^[\[(]|[\])]$'), '');
  return trimmed.isEmpty ? '*' : trimmed;
}

/// The id a link points to when it points inside this post: "#fn1", or this
/// post's own address with "#fn1" on the end. Null otherwise.
String? _fragmentWithin(String href, Uri postUrl) {
  final trimmed = href.trim();
  if (trimmed.startsWith('#')) return _decode(trimmed.substring(1));
  final resolved = Uri.tryParse(trimmed);
  if (resolved == null || !resolved.hasFragment) return null;
  final absolute = postUrl.resolveUri(resolved);
  if (_withoutFragment(absolute) != _withoutFragment(postUrl)) return null;
  return _decode(absolute.fragment);
}

String _withoutFragment(Uri url) => url.removeFragment().toString().replaceFirst(RegExp(r'/$'), '');

/// [text] with its %-escapes read, or as it is where they do not spell text
/// (broken off, or in an encoding from before UTF-8).
String _decode(String text) {
  try {
    return Uri.decodeComponent(text);
  } on ArgumentError {
    return text;
  } on FormatException {
    return text;
  }
}

// --- 3. converting ---

const _blockTags = {
  'p', 'div', 'section', 'article', 'header', 'footer', 'main', 'aside', 'center', //
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'ul', 'ol', 'li', 'pre', 'figure',
  'hr', 'table', 'details', 'iframe', 'video', 'audio', 'embed', 'object', 'dl', 'dt',
  'dd', 'address', 'figcaption', 'picture',
};

class _Converter {
  _Converter(this.postUrl, this.refs);

  final Uri postUrl;
  final Map<dom.Element, FootnoteRef> refs;

  /// Element ids, and the top-level block each one is in.
  final anchors = <String, int>{};

  /// The top-level block being built, for [anchors].
  int _top = 0;

  /// What the inline elements around the blocks being converted ask of the
  /// text in them: a link or a <strong> may wrap whole paragraphs.
  int _marks = Marks.none;
  Link? _link;

  /// The document's top level: like [blocks], but records which block each
  /// id is in.
  List<Block> topLevel(List<dom.Node> nodes) => _blocksOf(nodes, top: true);

  List<Block> blocks(List<dom.Node> nodes) => _blocksOf(nodes, top: false);

  List<Block> _blocksOf(List<dom.Node> nodes, {required bool top}) {
    final out = <Block>[];
    final pending = <Inline>[];
    void flush() {
      out.addAll(_paragraphs(pending));
      pending.clear();
    }

    for (final node in nodes) {
      if (top) _top = out.length;
      if (node is dom.Text) {
        pending.addAll(_text(node.text, _marks, _link));
      } else if (node is dom.Element) {
        if (_isBlock(node)) {
          flush();
          if (top) _top = out.length;
          out.addAll(_block(node));
        } else {
          pending.addAll(_inline(node, _marks, _link));
        }
      }
    }
    flush();
    return out;
  }

  bool _isBlock(dom.Element element) {
    final tag = element.localName!;
    if (_blockTags.contains(tag)) return true;
    if (tag == 'img') return false;
    if (_isMath(element)) return _isDisplayMath(element);
    // An inline element wrapping blocks (Substack wraps each picture in <a>,
    // and the picture in <div>s) is treated as the blocks it holds.
    return element.querySelector(_blockTags.join(',')) != null;
  }

  List<Block> _block(dom.Element element) {
    _registerIds(element);
    final tag = element.localName!;
    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final inlines = _trim(_inlines(element.nodes, _marks, _link));
        return inlines.isEmpty ? const [] : [Heading(int.parse(tag.substring(1)), inlines)];
      case 'blockquote':
        final inner = blocks(element.nodes);
        return inner.isEmpty ? const [] : [Quote(inner)];
      case 'ul' || 'ol':
        return [_list(element)];
      case 'pre':
        for (final lineBreak in element.querySelectorAll('br').toList()) {
          lineBreak.replaceWith(dom.Text('\n'));
        }
        return [CodeBlock(element.text.replaceFirst(RegExp(r'^\n'), '').trimRight())];
      case 'hr':
        return const [Rule()];
      case 'table':
        return [_table(element)];
      case 'details':
        final summary = element.querySelector('summary');
        summary?.remove();
        return [
          Details(
            summary: summary == null
                ? [const TextRun('Details')]
                : _trim(_inlines(summary.nodes, _marks, _link)),
            blocks: blocks(element.nodes),
          ),
        ];
      case 'figure' || 'picture':
        return _figure(element);
      case 'iframe' || 'video' || 'audio' || 'embed' || 'object':
        return _embed(element);
      case 'dt':
        return _paragraphs(_inlines(element.nodes, _marks | Marks.bold, _link));
      case 'figcaption':
        // A caption outside a figure we recognized: show it as small text.
        return _paragraphs(_inlines(element.nodes, _marks | Marks.small, _link));
    }
    if (_isMath(element)) return [MathBlock(_tex(element))];
    if (element.classes.contains('latex-rendered')) {
      final tex = _substackTex(element);
      if (tex != null) return [MathBlock(tex)];
    }
    // A link that only wraps a picture (Substack's image links) is the picture.
    if (tag == 'a') {
      final img = element.querySelector('img');
      if (img != null && element.text.trim().isEmpty) {
        return _figureFrom(img, element, caption: const []);
      }
    }
    return _wrappedBlocks(element);
  }

  /// The blocks inside [element], their text marked and linked as it asks.
  List<Block> _wrappedBlocks(dom.Element element) {
    final outerMarks = _marks, outerLink = _link;
    _marks |= _marksOf(element.localName!);
    if (element.localName == 'a') _link = _linkOf(element) ?? _link;
    try {
      return blocks(element.nodes);
    } finally {
      _marks = outerMarks;
      _link = outerLink;
    }
  }

  // --- lists, tables, figures, embeds ---

  ListBlock _list(dom.Element element) {
    final items = <List<Block>>[];
    for (final child in element.children) {
      if (child.localName == 'li') {
        _registerIds(child);
        items.add(blocks(child.nodes));
      } else if (child.localName == 'ul' || child.localName == 'ol') {
        // A list straight inside a list, which HTML does not allow but many
        // editors write, is part of the item before it, as browsers show it.
        if (items.isEmpty) items.add([]);
        items.last.add(_list(child));
      }
    }
    return ListBlock(
      ordered: element.localName == 'ol',
      start: int.tryParse(element.attributes['start'] ?? '') ?? 1,
      items: items,
    );
  }

  TableBlock _table(dom.Element table) {
    final rows = <TableRow>[];
    // For each column, how many rows below are still covered by a cell above
    // (rowspan): an empty cell stands there, keeping the rest in line.
    final covered = <int, int>{};
    TableRow rowOf(dom.Element tr) {
      final cells = <TableCell>[];
      var column = 0;
      void skipCovered() {
        while ((covered[column] ?? 0) > 0) {
          covered[column] = covered[column]! - 1;
          cells.add(const TableCell([]));
          column++;
        }
      }

      for (final cell in tr.children) {
        if (cell.localName != 'td' && cell.localName != 'th') continue;
        skipCovered();
        final span = _spanOf(cell, 'colspan'), rowsBelow = _spanOf(cell, 'rowspan') - 1;
        cells.add(TableCell(blocks(cell.nodes), header: cell.localName == 'th', span: span));
        for (var i = 0; i < span; i++) {
          covered[column++] = rowsBelow;
        }
      }
      skipCovered();
      return TableRow(cells);
    }

    void addRows(dom.Element parent) {
      for (final child in parent.children) {
        switch (child.localName) {
          case 'thead' || 'tbody' || 'tfoot':
            addRows(child);
          case 'tr':
            rows.add(rowOf(child));
        }
      }
    }

    addRows(table);
    final caption = table.querySelector('caption');
    return TableBlock(
      rows,
      caption: caption == null ? const [] : _trim(_inlines(caption.nodes, _marks, _link)),
    );
  }

  /// How many columns or rows [cell] covers, by its [attribute].
  static int _spanOf(dom.Element cell, String attribute) =>
      (int.tryParse(cell.attributes[attribute] ?? '') ?? 1).clamp(1, 50);

  List<Block> _figure(dom.Element figure) {
    if (figure.querySelector('figure') != null) return _gallery(figure);
    final img = figure.querySelector('img');
    final table = figure.querySelector('table');
    final captionElement = figure.querySelector('figcaption');
    final caption = captionElement == null
        ? const <Inline>[]
        : _trim(_inlines(captionElement.nodes, _marks, _link));
    if (img == null) {
      if (table != null) {
        final converted = _table(table);
        return [TableBlock(converted.rows, caption: caption)];
      }
      captionElement?.remove();
      return [...blocks(figure.nodes), if (caption.isNotEmpty) Paragraph(caption)];
    }
    // Several pictures in one figure (a gallery): each on its own line, the
    // caption under the last.
    final images = figure.querySelectorAll('img');
    if (images.length > 1) {
      final figures = [
        for (final image in images) ..._figureFrom(image, _linkAround(image), caption: const []),
      ];
      if (figures.isNotEmpty && caption.isNotEmpty) {
        final last = figures.removeLast() as Figure;
        figures.add(Figure(last.picture, caption: caption));
      }
      return figures;
    }
    return _figureFrom(img, _linkAround(img), caption: caption);
  }

  /// A gallery whose pictures are figures themselves, with captions of their
  /// own (WordPress's): each in turn, whatever list or <div> lays them out,
  /// then the caption of the whole.
  List<Block> _gallery(dom.Element gallery) {
    bool ofGallery(dom.Element element) {
      var up = element.parent;
      while (up != null && up.localName != 'figure') {
        up = up.parent;
      }
      return up == gallery;
    }

    return [
      for (final item in gallery.querySelectorAll('figure, img').where(ofGallery))
        ...item.localName == 'figure'
            ? _figure(item)
            : _figureFrom(item, _linkAround(item), caption: const []),
      for (final caption in gallery.querySelectorAll('figcaption').where(ofGallery))
        ..._block(caption),
    ];
  }

  List<Block> _figureFrom(dom.Element img, dom.Element? link, {required List<Inline> caption}) {
    final picture = _picture(img, link);
    return picture == null ? const [] : [_figureOf(picture, caption: caption)];
  }

  dom.Element? _linkAround(dom.Element element) {
    for (var up = element.parent; up != null; up = up.parent) {
      if (up.localName == 'a') return up;
      if (up.localName == 'figure') return null;
    }
    return null;
  }

  List<Block> _embed(dom.Element element) {
    final src =
        element.attributes['src'] ??
        element.attributes['data'] ??
        element.querySelector('source')?.attributes['src'];
    final url = src == null ? null : _resolve(src);
    if (url == null) return const [];
    final host = url.host;
    final kind = switch (element.localName) {
      'video' => 'Video',
      'audio' => 'Audio',
      _ when host.contains('youtube') || host.contains('vimeo') => 'Video',
      _ when host.contains('spotify') || host.contains('soundcloud') => 'Audio',
      _ => 'Embedded page',
    };
    return [Embed(url: url, kind: kind)];
  }

  // --- pictures ---

  Picture? _picture(dom.Element img, dom.Element? link) {
    final url = _pictureUrl(img);
    if (url == null) return null;
    Link? linkTo;
    final href = link?.attributes['href'];
    if (href != null) {
      final target = _linkTo(href);
      // A link to a bigger copy of the picture is not a link: clicking the
      // picture shows it full-window anyway.
      if (target != null && !_isImageAddress(target.url)) linkTo = target;
    }
    final alt = (img.attributes['alt'] ?? '').trim();
    return Picture(
      url: url,
      alt: alt,
      title: _pointingText(img.attributes['title']),
      width: _number(img.attributes['width']),
      height: _number(img.attributes['height']),
      link: linkTo,
    );
  }

  /// The best address for [img]: from its srcset (or a `<picture>`'s
  /// `<source>`), else its src, else the attributes lazy-loading scripts use.
  Uri? _pictureUrl(dom.Element img) {
    // As in a browser, a <picture>'s sources come before its <img>. AVIF is
    // skipped: Flutter cannot decode it on Linux.
    final srcsets = [
      if (img.parent?.localName == 'picture')
        for (final source in img.parent!.querySelectorAll('source'))
          if (!(source.attributes['type'] ?? '').contains('avif')) source.attributes['srcset'],
      img.attributes['srcset'],
      img.attributes['data-srcset'],
      img.attributes['data-lazy-srcset'],
    ];
    for (final srcset in srcsets) {
      if (srcset == null || srcset.trim().isEmpty) continue;
      final chosen = chooseFromSrcset(parseSrcset(srcset), pictureTargetWidth);
      if (chosen != null) {
        final url = _resolve(chosen);
        if (url != null) return url;
      }
    }
    for (final name in ['src', 'data-src', 'data-lazy-src', 'data-original']) {
      final value = img.attributes[name];
      if (value == null || value.trim().isEmpty || value.startsWith('data:')) continue;
      final url = _resolve(value);
      if (url != null) return url;
    }
    return null;
  }

  // --- inlines ---

  List<Inline> _inlines(List<dom.Node> nodes, int marks, Link? link) => [
    for (final node in nodes)
      if (node is dom.Text)
        ..._text(node.text, marks, link)
      else if (node is dom.Element)
        ..._inline(node, marks, link),
  ];

  List<Inline> _inline(dom.Element element, int marks, Link? link) {
    _registerIds(element);
    final ref = refs[element];
    if (ref != null) return [ref];
    final tag = element.localName!;

    // A <sup> holding only a footnote link is the reference.
    if (tag == 'sup') {
      final onlyRef = element.children.length == 1 ? refs[element.children.single] : null;
      if (onlyRef != null && element.text.trim() == element.children.single.text.trim()) {
        return [onlyRef];
      }
    }
    if (_isMath(element)) return [MathInline(_tex(element), link: link)];
    if (_emoji(element) case final emoji?) return [TextRun(emoji, marks: marks, link: link)];
    if (tag == 'img') {
      final picture = _picture(element, null);
      return picture == null ? const [] : [PictureInline(picture, link: link)];
    }
    if (tag == 'br') return const [LineBreak()];
    if (tag == 'wbr') return const [];
    if (tag == 'q') {
      return [
        TextRun('“', marks: marks, link: link),
        ..._inlines(element.nodes, marks, link),
        TextRun('”', marks: marks, link: link),
      ];
    }
    if (tag == 'a') return _inlines(element.nodes, marks, _linkOf(element) ?? link);
    return _inlines(element.nodes, marks | _marksOf(tag), link);
  }

  /// Where the <a> [element] leads, or null if nowhere.
  Link? _linkOf(dom.Element element) {
    final href = element.attributes['href'];
    return href == null ? null : _linkTo(href);
  }

  static int _marksOf(String tag) => switch (tag) {
    'em' || 'i' || 'cite' || 'var' || 'dfn' => Marks.italic,
    'strong' || 'b' => Marks.bold,
    'code' || 'kbd' || 'samp' || 'tt' => Marks.code,
    'sup' => Marks.superscript,
    'sub' => Marks.subscript,
    's' || 'del' || 'strike' => Marks.strike,
    'u' || 'ins' => Marks.underline,
    'small' => Marks.small,
    _ => Marks.none,
  };

  List<Inline> _text(String text, int marks, Link? link) {
    if (text.isEmpty) return const [];
    final collapsed = marks & Marks.code != 0 ? text : text.replaceAll(_whitespace, ' ');
    return [TextRun(collapsed, marks: marks, link: link)];
  }

  /// The blocks a run of [inlines] makes: usually one paragraph, but a
  /// picture on a line of its own (between line breaks, as in a comic
  /// followed by its hovertext) is a [Figure] of its own, splitting the
  /// paragraph around it. Only a picture its page declares icon-sized stays
  /// among the words there.
  List<Block> _paragraphs(List<Inline> inlines) {
    final out = <Block>[];
    final pending = <Inline>[];
    void flush() {
      final paragraph = _paragraph(pending);
      if (paragraph != null) out.add(paragraph);
      pending.clear();
    }

    var line = <Inline>[];
    void endLine({required bool broken}) {
      final content = [
        for (final inline in line)
          if (!_blank(inline)) inline,
      ];
      if (content case [PictureInline(:final picture, :final link)] when !_iconSized(picture)) {
        flush();
        out.add(_figureOf(_withLink(picture, link)));
      } else {
        pending.addAll(line);
        if (broken) pending.add(const LineBreak());
      }
      line = [];
    }

    for (final inline in inlines) {
      if (inline is LineBreak) {
        endLine(broken: true);
      } else {
        line.add(inline);
      }
    }
    endLine(broken: false);
    flush();
    return out;
  }

  /// A paragraph from [inlines], tidied, or null if there is nothing in it.
  /// A paragraph that is only a picture is a [Figure]; one that is only
  /// display math is a [MathBlock].
  Block? _paragraph(List<Inline> inlines) {
    final tidy = _splitMath(_trim(_merge(inlines)));
    if (tidy.isEmpty) return null;
    if (tidy.length == 1) {
      final only = tidy.single;
      if (only is PictureInline) return _figureOf(_withLink(only.picture, only.link));
      if (only is MathInline && only.display) return MathBlock(only.tex);
    }
    return Paragraph(tidy);
  }

  // --- ids, links, addresses ---

  void _registerIds(dom.Element element) {
    final id = element.id;
    if (id.isNotEmpty) anchors.putIfAbsent(id, () => _top);
    final name = element.localName == 'a' ? element.attributes['name'] : null;
    if (name != null && name.isNotEmpty) anchors.putIfAbsent(name, () => _top);
  }

  Link? _linkTo(String href) {
    final trimmed = href.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase().startsWith('javascript:')) return null;
    final url = _resolve(trimmed);
    if (url == null) return null;
    return Link(url, anchor: _fragmentWithin(trimmed, postUrl));
  }

  Uri? _resolve(String address) {
    final parsed = Uri.tryParse(address.trim());
    if (parsed == null) return null;
    try {
      return postUrl.resolveUri(parsed);
    } on FormatException {
      return null;
    }
  }
}

final _whitespace = RegExp(r'\s+');

bool _isImageAddress(Uri url) =>
    RegExp(r'\.(jpe?g|png|gif|webp|svg|avif)$', caseSensitive: false).hasMatch(url.path) ||
    (url.host.contains('substackcdn.com') && url.path.startsWith('/image/'));

double? _number(String? text) =>
    text == null ? null : double.tryParse(text.trim().replaceFirst(RegExp(r'px$'), ''));

// --- math ---

bool _isMath(dom.Element element) {
  final tag = element.localName;
  if (tag == 'math' || tag == 'mjx-container') return true;
  if (tag == 'script') return (element.attributes['type'] ?? '').startsWith('math/tex');
  if (tag == 'img') return _formulaPictureTex(element) != null;
  final classes = element.classes;
  if (classes.contains('katex') || classes.contains('katex-display')) return true;
  return _isPrerenderedMathJax(element);
}

/// The emoji a picture of one stands for (WordPress draws emoji as
/// pictures, with the emoji as their description), or null. As text, it takes
/// the desktop's own emoji, sized to the words around it.
String? _emoji(dom.Element img) {
  if (img.localName != 'img') return null;
  final classes = img.classes;
  if (!classes.contains('emoji') && !classes.contains('wp-smiley')) return null;
  final alt = (img.attributes['alt'] ?? '').trim();
  return alt.isEmpty || alt.runes.length > 8 ? null : alt;
}

/// MathJax 2's output saved into the page (LessWrong does this): nested
/// `mjx-` spans, each glyph its own, with the TeX kept for screen readers in
/// the formula's aria-label.
bool _isPrerenderedMathJax(dom.Element element) {
  final classes = element.classes;
  if (!classes.contains('mjpage') && !classes.contains('mjx-chtml')) return false;
  return _mathJaxLabel(element) != null;
}

String? _mathJaxLabel(dom.Element element) {
  final label = element.querySelector('.mjx-math[aria-label]')?.attributes['aria-label']?.trim();
  return label == null || label.isEmpty ? null : label;
}

/// The TeX of a picture of a formula, drawn on a server: WordPress.com's
/// `$latex …$`, the QuickLaTeX plugin's, Wikipedia's (each with the TeX as
/// the picture's description) or CodeCogs' (with it in the address). Null
/// for any other picture. Typeset here instead, a formula takes the post's
/// size and color, where the picture is dark on any background.
String? _formulaPictureTex(dom.Element img) {
  final alt = _withoutDelimiters(img.attributes['alt'] ?? '');
  final classes = img.classes;
  final named =
      classes.contains('latex') ||
      classes.any((c) => c.startsWith('ql-img-') || c.startsWith('mwe-math-fallback-image'));
  if (named && alt.isNotEmpty) return alt;
  final src = Uri.tryParse(img.attributes['src'] ?? '');
  if (src != null && src.host == 'latex.codecogs.com' && src.query.isNotEmpty) {
    if (alt.isNotEmpty) return alt;
    // Settings for the picture come first: \dpi{110}, \bg_white, \fn_cm.
    final tex = _decode(src.query)
        .replaceAll(RegExp(r'\\(?:dpi\{\d+\}|bg_\w+|bg\{\w+\}|fn_\w+)\s*'), '');
    return tex.trim().isEmpty ? null : tex.trim();
  }
  return null;
}

/// [tex] without the $…$, \(…\) or \[…\] some descriptions wrap it in.
String _withoutDelimiters(String tex) {
  final trimmed = tex.trim();
  final match = RegExp(
    r'^(?:\$\$(.*)\$\$|\$(.*)\$|\\\((.*)\\\)|\\\[(.*)\\\])$',
    dotAll: true,
  ).firstMatch(trimmed);
  if (match == null) return trimmed;
  return (match[1] ?? match[2] ?? match[3] ?? match[4]!).trim();
}

bool _isDisplayMath(dom.Element element) {
  final tag = element.localName;
  if (tag == 'script') return (element.attributes['type'] ?? '').contains('mode=display');
  if (tag == 'math') return element.attributes['display'] == 'block';
  if (tag == 'mjx-container') return element.attributes['display'] == 'true';
  if (tag == 'img') {
    return element.classes.any(
      (c) => c == 'ql-img-displayed-equation' || c == 'mwe-math-fallback-image-display',
    );
  }
  final classes = element.classes;
  return classes.contains('katex-display') ||
      classes.contains('mjpage__block') ||
      classes.contains('MJXc-display') ||
      element.querySelector('.MJXc-display') != null;
}

/// The TeX source of a math element: a MathJax script's text, a formula
/// picture's (see [_formulaPictureTex]), MathJax's aria-label, the annotation
/// KaTeX keeps it in, or MathML's, turned into TeX.
String _tex(dom.Element element) {
  switch (element.localName) {
    case 'script':
      return element.text.trim();
    case 'img':
      return _formulaPictureTex(element)!;
    case 'math':
      return texFromMathMl(element);
    case 'mjx-container':
      // MathJax 3 keeps MathML beside what it draws, for screen readers.
      final math = element.querySelector('math');
      return math == null ? element.text.trim() : texFromMathMl(math);
  }
  if (_mathJaxLabel(element) case final label?) return label;
  final annotation = element.querySelector('annotation[encoding="application/x-tex"]');
  if (annotation != null) return annotation.text.trim();
  final math = element.querySelector('math');
  return math == null ? element.text.trim() : texFromMathMl(math);
}

/// Substack stores an equation as JSON in data-attrs.
String? _substackTex(dom.Element element) {
  try {
    final attrs = jsonDecode(element.attributes['data-attrs'] ?? '');
    if (attrs is Map && attrs['persistentExpression'] is String) {
      return (attrs['persistentExpression'] as String).trim();
    }
  } on FormatException {
    return null;
  }
  return null;
}

/// TeX left in the text for a script to typeset in the browser: \( … \)
/// (group 1); $$ … $$ and \[ … \] (2 and 3), set on their own line; and
/// WordPress's `$latex …$` shortcode (4). A lone $ is not taken as math: it is
/// far more often money.
final _mathDelimiters = RegExp(
  r'\\\((.+?)\\\)|\\\[(.+?)\\\]|\$\$(.+?)\$\$|\$latex\s+([^$]+?)\$',
  dotAll: true,
);

/// The options WordPress lets a `$latex` shortcode end with, for its picture
/// of the formula (size and colors): "&s=2&bg=ffffff". They are not TeX.
final _shortcodeOptions = RegExp(r'(&(amp;)?(s|bg|fg)=[^&]*)+$');

List<Inline> _splitMath(List<Inline> inlines) {
  final out = <Inline>[];
  for (final inline in inlines) {
    if (inline is! TextRun || inline.has(Marks.code) || !_mathDelimiters.hasMatch(inline.text)) {
      out.add(inline);
      continue;
    }
    var at = 0;
    for (final match in _mathDelimiters.allMatches(inline.text)) {
      if (match.start > at) {
        out.add(
          TextRun(inline.text.substring(at, match.start), marks: inline.marks, link: inline.link),
        );
      }
      final link = inline.link;
      if (match[1] case final tex?) {
        out.add(MathInline(tex.trim(), link: link));
      } else if (match[4] case final shortcode?) {
        out.add(MathInline(shortcode.replaceFirst(_shortcodeOptions, '').trim(), link: link));
      } else {
        out.add(MathInline((match[2] ?? match[3])!.trim(), display: true, link: link));
      }
      at = match.end;
    }
    if (at < inline.text.length) {
      out.add(TextRun(inline.text.substring(at), marks: inline.marks, link: inline.link));
    }
  }
  return _trim(out);
}

// --- tidying runs of text ---

/// Joins neighbouring runs set the same way, so a paragraph is a few long
/// runs rather than one per HTML text node.
List<Inline> _merge(List<Inline> inlines) {
  final out = <Inline>[];
  for (final inline in inlines) {
    final last = out.isEmpty ? null : out.last;
    if (inline is TextRun &&
        last is TextRun &&
        last.marks == inline.marks &&
        identical(last.link, inline.link)) {
      out[out.length - 1] = TextRun(last.text + inline.text, marks: last.marks, link: last.link);
    } else {
      out.add(inline);
    }
  }
  // Collapse spaces that met across runs ("word " + " word").
  for (var i = 1; i < out.length; i++) {
    final previous = out[i - 1], current = out[i];
    if (previous is TextRun &&
        current is TextRun &&
        previous.text.endsWith(' ') &&
        current.text.startsWith(' ') &&
        !current.has(Marks.code)) {
      out[i] = TextRun(current.text.substring(1), marks: current.marks, link: current.link);
    }
  }
  return out.where((i) => i is! TextRun || i.text.isNotEmpty).toList();
}

/// Without leading and trailing spaces (and line breaks) on the whole run.
List<Inline> _trim(List<Inline> inlines) {
  final out = [...inlines];
  while (out.isNotEmpty && (out.first is LineBreak || _blank(out.first))) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && (out.last is LineBreak || _blank(out.last))) {
    out.removeLast();
  }
  if (out.isEmpty) return out;
  if (out.first case TextRun(:final text, :final marks, :final link) when !_isCode(marks)) {
    out[0] = TextRun(text.trimLeft(), marks: marks, link: link);
  }
  if (out.last case TextRun(:final text, :final marks, :final link) when !_isCode(marks)) {
    out[out.length - 1] = TextRun(text.trimRight(), marks: marks, link: link);
  }
  return out;
}

/// A figure of [picture]: under it [caption], or with none, the picture's
/// pointing text (its title), unless that is only its description again:
/// blogging platforms fill in both with the same few words.
Figure _figureOf(Picture picture, {List<Inline> caption = const []}) {
  final saysMore = picture.title.isNotEmpty && picture.title != picture.alt;
  return Figure(picture, caption: caption.isEmpty && saysMore ? [TextRun(picture.title)] : caption);
}

/// A picture's title, if it is worth showing: not empty, not a file name.
String _pointingText(String? title) {
  final text = (title ?? '').replaceAll(_whitespace, ' ').trim();
  final fileName = RegExp(r'^[\w.-]+\.(png|jpe?g|gif|webp|svg|avif)$', caseSensitive: false);
  return text.length < 3 || fileName.hasMatch(text) ? '' : text;
}

/// [picture] with the link around it, if any.
Picture _withLink(Picture picture, Link? link) => Picture(
  url: picture.url,
  alt: picture.alt,
  title: picture.title,
  width: picture.width,
  height: picture.height,
  link: link ?? picture.link,
);

/// Whether the page says [picture] is the size of an icon or emoji, which
/// belongs among words even on a line of its own.
bool _iconSized(Picture picture) =>
    (picture.width ?? double.infinity) <= 64 || (picture.height ?? double.infinity) <= 64;

bool _blank(Inline inline) => inline is TextRun && inline.text.trim().isEmpty;
bool _isCode(int marks) => marks & Marks.code != 0;

// --- srcset ---

class SrcsetCandidate {
  const SrcsetCandidate(this.url, {this.width, this.density});

  final String url;
  final int? width;
  final double? density;
}

/// Parses a srcset attribute. URLs may themselves contain commas (Substack's
/// do: `w_424,c_limit,f_webp`), so a URL runs to the next whitespace, as the
/// HTML standard says, not to the next comma.
List<SrcsetCandidate> parseSrcset(String srcset) {
  final candidates = <SrcsetCandidate>[];
  var i = 0;
  final s = srcset;
  bool space(int at) => ' \t\n\r\f'.contains(s[at]);
  while (i < s.length) {
    while (i < s.length && (space(i) || s[i] == ',')) {
      i++;
    }
    if (i >= s.length) break;
    final start = i;
    while (i < s.length && !space(i)) {
      i++;
    }
    var url = s.substring(start, i);
    var descriptor = '';
    if (url.endsWith(',')) {
      url = url.replaceFirst(RegExp(r',+$'), '');
    } else {
      final descriptorStart = i;
      while (i < s.length && s[i] != ',') {
        i++;
      }
      descriptor = s.substring(descriptorStart, i).trim();
    }
    final w = RegExp(r'^(\d+)w$').firstMatch(descriptor);
    final x = RegExp(r'^([\d.]+)x$').firstMatch(descriptor);
    candidates.add(
      SrcsetCandidate(
        url,
        width: w == null ? null : int.parse(w[1]!),
        density: x == null ? null : double.tryParse(x[1]!),
      ),
    );
  }
  return candidates;
}

/// The smallest candidate at least [targetWidth] wide, or the widest if none
/// is; for density descriptors, 2x, or the densest.
String? chooseFromSrcset(List<SrcsetCandidate> candidates, int targetWidth) {
  if (candidates.isEmpty) return null;
  final widths = candidates.where((c) => c.width != null).toList()
    ..sort((a, b) => a.width!.compareTo(b.width!));
  if (widths.isNotEmpty) {
    return widths.firstWhere((c) => c.width! >= targetWidth, orElse: () => widths.last).url;
  }
  final densities = candidates.where((c) => c.density != null).toList()
    ..sort((a, b) => a.density!.compareTo(b.density!));
  if (densities.isNotEmpty) {
    return densities.firstWhere((c) => c.density! >= 2, orElse: () => densities.last).url;
  }
  return candidates.first.url;
}
