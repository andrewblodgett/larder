/// The one column every page's content sits in, centred in the window, as
/// wide as the reading column (Appearance.columnWidth characters of the text
/// font) plus a margin either side.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'look.dart';

const contentMargin = 48.0;

/// The column's width, margins included.
double contentWidth(Look look) =>
    columnPixels(look.type.body, look.appearance.columnWidth) + 2 * contentMargin;

/// A scrolling page with its content in the column.
class ColumnPage extends StatelessWidget {
  const ColumnPage({super.key, required this.child, this.top = 40, this.bottom = 80});

  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final width = contentWidth(Look.of(context));
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnWidth = math.min(width, constraints.maxWidth);
        final left = (constraints.maxWidth - columnWidth) / 2;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(left + contentMargin, top, left + contentMargin, bottom),
          child: child,
        );
      },
    );
  }
}

/// [columns] characters of [body] text, in pixels, from the font's average
/// character width (measured once per font and size).
double columnPixels(TextStyle body, int columns) {
  final key = (body.fontFamily, body.fontSize);
  final perCharacter = _characterWidths.putIfAbsent(key, () {
    final painter = TextPainter(
      text: TextSpan(text: _sample, style: body),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width / _sample.length;
    painter.dispose();
    return width;
  });
  return perCharacter * columns;
}

const _sample =
    'It was late when we came back along the river, and the lamps were lit in '
    'every window of the town.';
final _characterWidths = <(String?, double?), double>{};
