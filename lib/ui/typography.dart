/// Every text style in the app comes from here, so sizes form one scale and
/// nothing drifts.
///
/// Outside a post there is one typeface (the interface font) at four sizes,
/// steps of 1.25 from the interface size (a setting, 16 px unless changed):
///
///     small 12.8   text 16   itemTitle 20   pageTitle 25
///
/// plus [caps], the small size in spaced capitals, for section and group
/// headings. Inside a post there is the post font: [body], and [postTitle].
///
/// Hierarchy comes from size, spaced capitals and the theme's three inks,
/// never from bold, and each ink has one job:
///
///  * ink: what you read or act on (titles, text, the choice made);
///  * detail: about something else (dates, read times, blog names, links
///    such as "Save" and "Open in browser");
///  * faint: hints that explain (notes under settings, placeholders).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import 'look.dart';
import 'themes.dart';

const scaleRatio = 1.25;

class TypeScale {
  TypeScale(Appearance appearance, ThemeColors colors)
    : this._(appearance, colors, (steps) {
        return appearance.interfaceSize * math.pow(scaleRatio, steps);
      });

  TypeScale._(Appearance appearance, ThemeColors colors, double Function(int) step)
    : body = _style(
        appearance.textFont,
        appearance.textSize,
        colors.ink,
        height: appearance.lineHeight,
        letterSpacing: appearance.letterSpacing * appearance.textSize,
      ),
      postTitle = _style(appearance.textFont, appearance.textSize * 1.6, colors.ink, height: 1.2),
      pageTitle = _style(appearance.interfaceFont, step(2), colors.ink, height: 1.25),
      itemTitle = _style(appearance.interfaceFont, step(1), colors.ink, height: 1.3),
      text = _style(appearance.interfaceFont, step(0), colors.ink, height: 1.3),
      small = _style(appearance.interfaceFont, step(-1), colors.detail, height: 1.3),
      caps = _style(
        appearance.interfaceFont,
        step(-1),
        colors.detail,
        height: 1.3,
        letterSpacing: 1.1,
      );

  /// Post text, at your size and line height.
  final TextStyle body;

  /// A post's title, over its text in the reader.
  final TextStyle postTitle;

  /// A page's own title: a blog's name on its page, an empty page's.
  final TextStyle pageTitle;

  /// A post's title in a list.
  final TextStyle itemTitle;

  /// The interface: tabs, buttons, fields, settings.
  final TextStyle text;

  /// About something else: a post's date and read time, notes, hints.
  final TextStyle small;

  /// Section and group headings, in spaced capitals (see [CapsText]).
  final TextStyle caps;

  static TextStyle _style(
    String family,
    double size,
    Color color, {
    required double height,
    double letterSpacing = 0,
  }) => TextStyle(
    // No family: the desktop's own font.
    fontFamily: family == systemFont ? null : family,
    // Characters beyond basic Latin (Polish, Czech, Turkish…) may live in a
    // separate "Ext" family, so the common file stays small.
    fontFamilyFallback: [?latinExtOf(family)],
    fontSize: size,
    height: height,
    letterSpacing: letterSpacing,
    color: color,
  );
}

/// Text in spaced capitals: section names and small headings.
class CapsText extends StatelessWidget {
  const CapsText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: style ?? Look.of(context).type.caps);
}
