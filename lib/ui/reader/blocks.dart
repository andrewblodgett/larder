/// Each kind of block (paragraph, heading, list, table…) as a widget.
///
/// Spacing follows the text: a paragraph is followed by most of a line of
/// space, a heading has more above than below, so it belongs to what follows.
library;

import 'dart:math' as math;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult, BoxParentData, RenderShiftedBox;
import 'package:flutter/widgets.dart' hide TableCell;

import '../../core/appearance.dart';
import '../../core/document.dart' hide TableRow;
import '../reading.dart';
import 'inlines.dart';
import 'picture.dart';
import 'scope.dart';

/// [blocks] one under another.
class BlockList extends StatelessWidget {
  const BlockList(this.blocks, {super.key});

  final List<Block> blocks;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < blocks.length; i++) BlockView(blocks[i], last: i == blocks.length - 1),
    ],
  );
}

class BlockView extends StatelessWidget {
  const BlockView(this.block, {super.key, this.last = false});

  final Block block;

  /// The last block of a list item, quote or cell, which needs no space after.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final body = scope.body;
    final look = Look.of(context);
    final appearance = Reading.of(context).appearance;
    final line = body.fontSize! * (body.height ?? 1.5);
    final after = last ? 0.0 : line * 0.6 * appearance.paragraphSpacing;
    final child = switch (block) {
      Paragraph(:final inlines) => RichInlines(
        inlines,
        style: body,
        textAlign: appearance.justify ? TextAlign.justify : null,
      ),
      Heading(:final level, :final inlines) => _heading(
        level,
        inlines,
        body,
        appearance.headingScale,
      ),
      Quote(:final blocks) => _quote(blocks, look),
      ListBlock() => _ListView(block as ListBlock),
      CodeBlock(:final text) => _code(text, look, scope),
      Figure(:final picture, :final caption) => _figure(
        picture,
        caption,
        body,
        look,
        wide: appearance.widePictures,
      ),
      MathBlock(:final tex) => _math(tex, body, scope),
      Rule() => _rule(body, look),
      TableBlock() => TableView(block as TableBlock),
      Details() => _DetailsView(block as Details),
      Embed(:final url, :final kind) => _embed(url, kind, look, scope),
    };
    final before = block is Heading ? line * 0.7 : 0.0;
    return Padding(
      padding: EdgeInsets.only(top: before, bottom: after),
      child: child,
    );
  }

  /// A heading, sized from the text around it: the top level a good step
  /// bigger, the fourth level and below the text's size, in italics.
  Widget _heading(int level, List<Inline> inlines, TextStyle body, double scale) {
    final step = switch (level) {
      1 => 1.3,
      2 => 1.2,
      3 => 1.08,
      _ => 1.0,
    };
    return RichInlines(
      inlines,
      style: body.copyWith(
        fontSize: body.fontSize! * math.max(1, step * scale),
        height: 1.3,
        fontStyle: level >= 4 ? FontStyle.italic : null,
      ),
    );
  }

  Widget _quote(List<Block> blocks, Look look) => Container(
    padding: const EdgeInsets.only(left: 18),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: look.colors.rule, width: 2)),
    ),
    child: BlockList(blocks),
  );

  Widget _code(String text, Look look, ReaderScope scope) {
    final style = TextStyle(
      fontFamily: figuresFont,
      fontSize: scope.body.fontSize! * 0.78,
      height: 1.5,
      color: look.colors.ink,
    );
    final content = Text(text, style: style, softWrap: scope.inTable);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: look.colors.rule.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(4),
      ),
      child: scope.inTable
          ? content
          : SingleChildScrollView(scrollDirection: Axis.horizontal, child: content),
    );
  }

  Widget _figure(
    Picture picture,
    List<Inline> caption,
    TextStyle body,
    Look look, {
    required bool wide,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      wide ? _Wider(child: PictureView(picture)) : PictureView(picture),
      if (caption.isNotEmpty) ...[
        const SizedBox(height: 8),
        RichInlines(
          caption,
          style: body.copyWith(fontSize: body.fontSize! * 0.8, color: look.colors.detail),
          textAlign: TextAlign.center,
        ),
      ],
    ],
  );

  Widget _math(String tex, TextStyle body, ReaderScope scope) {
    final math = MathText(tex, style: body, display: true);
    if (scope.inTable) return math;
    return Center(
      child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: math),
    );
  }

  Widget _rule(TextStyle body, Look look) => Center(
    child: Text('·   ·   ·', style: body.copyWith(color: look.colors.faint)),
  );

  Widget _embed(Uri url, String kind, Look look, ReaderScope scope) => Align(
    alignment: Alignment.centerLeft,
    child: TextLink(
      '$kind · ${url.host}',
      style: look.type.small,
      onTap: () => scope.onLink(Link(url)),
    ),
  );
}

class _ListView extends StatelessWidget {
  const _ListView(this.list);

  final ListBlock list;

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final look = Look.of(context);
    final body = scope.body;
    final gap = body.fontSize! * 0.35;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < list.items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == list.items.length - 1 ? 0 : gap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: body.fontSize! * 1.6,
                  child: Text(
                    list.ordered ? '${list.start + i}.' : '•',
                    style: body.copyWith(
                      color: look.colors.detail,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(child: BlockList(list.items[i])),
              ],
            ),
          ),
      ],
    );
  }
}

/// A table that keeps its shape: columns as wide as their content needs (up to
/// a limit, then their text wraps), and the whole table scrolling sideways
/// inside the column when it is wider than the column.
class TableView extends StatelessWidget {
  const TableView(this.table, {super.key});

  final TableBlock table;

  /// The widest a column grows before its text wraps.
  static const maxColumn = 320.0;

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final look = Look.of(context);
    final columns = table.columnCount;
    if (columns == 0) return const SizedBox.shrink();
    final cellStyle = scope.body.copyWith(fontSize: scope.body.fontSize! * 0.82, height: 1.45);
    final border = BorderSide(color: look.colors.rule);

    Widget cell(TableCell cell) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: ReaderScope.within(
        context,
        inTable: true,
        body: cell.header
            ? cellStyle.copyWith(color: look.colors.detail, fontStyle: FontStyle.italic)
            : cellStyle,
        child: BlockList(cell.blocks),
      ),
    );

    // A cell spanning several columns sits in the first of them, with empty
    // cells after it (Flutter's Table has no colspan).
    final rows = [
      for (final row in table.rows)
        [
          for (final c in row.cells) ...[
            cell(c),
            for (var extra = 1; extra < c.span; extra++) const SizedBox.shrink(),
          ],
        ],
    ];
    final grid = Table(
      defaultColumnWidth: const MinColumnWidth(IntrinsicColumnWidth(), FixedColumnWidth(maxColumn)),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      border: TableBorder(horizontalInside: border, top: border, bottom: border),
      children: [
        for (final row in rows)
          TableRow(
            children: [
              for (var i = 0; i < columns; i++) i < row.length ? row[i] : const SizedBox.shrink(),
            ],
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (table.caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RichInlines(table.caption, style: cellStyle.copyWith(color: look.colors.detail)),
          ),
        scope.inTable ? grid : SingleChildScrollView(scrollDirection: Axis.horizontal, child: grid),
      ],
    );
  }
}

class _DetailsView extends StatefulWidget {
  const _DetailsView(this.details);

  final Details details;

  @override
  State<_DetailsView> createState() => _DetailsViewState();
}

class _DetailsViewState extends State<_DetailsView> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Clickable(
          onTap: () => setState(() => _open = !_open),
          builder: (context, hovered, focused) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: scope.body.fontSize! * 1.2,
                child: Text(
                  _open ? '▾' : '▸',
                  style: scope.body.copyWith(color: look.colors.detail),
                ),
              ),
              Expanded(
                child: RichInlines(
                  widget.details.summary,
                  style: scope.body.copyWith(
                    color: hovered || focused ? look.colors.ink : look.colors.detail,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_open)
          Padding(
            padding: EdgeInsets.only(left: scope.body.fontSize! * 1.2, top: 8),
            child: BlockList(widget.details.blocks),
          ),
      ],
    );
  }
}

/// Lets a picture be wider than the column of text: up to half as wide again,
/// and never past the window's edges. It stays centered on the column.
class _Wider extends StatelessWidget {
  const _Wider({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (ReaderScope.of(context).inTable) return child;
    final window = MediaQuery.sizeOf(context).width;
    return LayoutBuilder(
      builder: (context, constraints) {
        final column = constraints.maxWidth;
        return _Hanging(
          widest: math.max(column, math.min(column * 1.5, window - 48)),
          child: child,
        );
      },
    );
  }
}

/// Lays its child out up to [widest] wide and centers it on itself, hanging
/// over its own edges evenly if the child is wider than it may be.
class _Hanging extends SingleChildRenderObjectWidget {
  const _Hanging({required this.widest, super.child});

  final double widest;

  @override
  _RenderHanging createRenderObject(BuildContext context) => _RenderHanging(widest);

  @override
  void updateRenderObject(BuildContext context, _RenderHanging renderObject) =>
      renderObject.widest = widest;
}

class _RenderHanging extends RenderShiftedBox {
  _RenderHanging(this._widest) : super(null);

  double _widest;
  set widest(double value) {
    if (value == _widest) return;
    _widest = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(
      BoxConstraints(maxWidth: math.max(_widest, constraints.maxWidth)),
      parentUsesSize: true,
    );
    size = constraints.constrain(child.size);
    (child.parentData! as BoxParentData).offset = Offset((size.width - child.size.width) / 2, 0);
  }

  /// The part hanging over the edges is clickable too.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      hitTestChildren(result, position: position);
}
