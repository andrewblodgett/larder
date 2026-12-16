/// Every text style in the app comes from here, so sizes form one scale and
/// nothing drifts. Same scale as the journal: steps of 1.25 from the interface
/// size, 15 px.
///
///     caption 12   label 15   lead 18.75   heading 23.4   display 36.6
///
/// Hierarchy comes from size, italics, spaced capitals and the theme's three
/// inks (ink, detail, faint), never from bold.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import 'look.dart';
import 'themes.dart';

const interfaceSize = 15.0;
const scaleRatio = 1.25;

/// The size [steps] steps up (or down, if negative) the scale from 15 px.
double scaleStep(int steps) => interfaceSize * math.pow(scaleRatio, steps);

class TypeScale {
  TypeScale(Appearance appearance, ThemeColors colors)
    : body = _style(
        appearance.textFont,
        appearance.textSize,
        colors.ink,
        height: appearance.lineHeight,
      ),
      display = _style(appearance.textFont, scaleStep(4), colors.ink, height: 1.15),
      heading = _style(appearance.textFont, scaleStep(2), colors.ink, height: 1.25),
      title = _style(appearance.textFont, scaleStep(1), colors.ink, height: 1.3),
      label = _style(appearance.interfaceFont, scaleStep(0), colors.ink, height: 1.3),
      caption = _style(appearance.interfaceFont, scaleStep(-1), colors.detail, height: 1.3),
      caps = _style(
        appearance.interfaceFont,
        scaleStep(-1),
        colors.detail,
        height: 1.3,
        letterSpacing: 1.1,
      ),
      figureSmall = _style(
        appearance.figuresFont,
        scaleStep(-1),
        colors.detail,
        height: 1.3,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Post text, at your size and line height.
  final TextStyle body;

  /// The largest text: an empty page's title.
  final TextStyle display;

  /// Page headings.
  final TextStyle heading;

  /// A post's title in a list.
  final TextStyle title;

  /// The interface: tabs, buttons, fields.
  final TextStyle label;

  /// Secondary text: a post's blog and date, hints.
  final TextStyle caption;

  /// Section names, set in spaced capitals (see [CapsText]).
  final TextStyle caps;

  /// Numbers where columns must line up: times, counts, key names.
  final TextStyle figureSmall;

  static TextStyle _style(
    String family,
    double size,
    Color color, {
    required double height,
    double letterSpacing = 0,
  }) => TextStyle(
    // No family: the desktop's own font.
    fontFamily: family == systemFont ? null : family,
    // Characters beyond basic Latin (Polish, Czech, Turkish…) live in a
    // separate "Ext" family, so each font file stays small.
    fontFamilyFallback: family == systemFont ? null : ['$family Ext'],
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
