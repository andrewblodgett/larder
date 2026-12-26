/// How posts are set, handed down the widget tree beside the look
/// (cosmic_kit's, which is the interface's): a widget asks
/// `Reading.of(context)`.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';

class Reading {
  Reading(this.appearance, {required Color ink})
    : body = _style(
        appearance,
        appearance.textSize,
        ink,
        height: appearance.lineHeight,
        letterSpacing: appearance.letterSpacing * appearance.textSize,
      ),
      postTitle = _style(appearance, appearance.textSize * 1.6, ink, height: 1.2);

  final Appearance appearance;

  /// Post text, at your size and line height.
  final TextStyle body;

  /// A post's title, over its text in the reader.
  final TextStyle postTitle;

  static Reading of(BuildContext context) => Reading(
    context.dependOnInheritedWidgetOfExactType<ReadingScope>()!.appearance,
    ink: Look.of(context).colors.ink,
  );

  static TextStyle _style(
    Appearance appearance,
    double size,
    Color color, {
    required double height,
    double letterSpacing = 0,
  }) => TextStyle(
    // No family: the desktop's own font.
    fontFamily: appearance.textFont == systemFont ? null : appearance.textFont,
    fontFamilyFallback: latinExtOf(appearance.textFont),
    fontSize: size,
    height: height,
    letterSpacing: letterSpacing,
    color: color,
  );
}

class ReadingScope extends InheritedWidget {
  const ReadingScope({super.key, required this.appearance, required super.child});

  final Appearance appearance;

  @override
  bool updateShouldNotify(ReadingScope oldWidget) => appearance != oldWidget.appearance;
}
