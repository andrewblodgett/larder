/// How Larder looks. Fixed for now; a settings page (and saving these) comes
/// with milestone 2, when there is reading text to size.
library;

import 'themes.dart';

class Appearance {
  const Appearance({
    this.theme = defaultTheme,
    this.textFont = 'Literata',
    this.interfaceFont = 'Newsreader',
    this.figuresFont = 'Monaspace Xenon',
    this.textSize = 19,
    this.lineHeight = 1.6,
    this.columnWidth = 68,
    this.frost = true,
    this.frostOpacity = 0.78,
  });

  final String theme;

  /// Post text, titles and headings.
  final String textFont;

  /// The top bar, labels, blog names.
  final String interfaceFont;

  /// Numbers: times, counts.
  final String figuresFont;

  final double textSize;
  final double lineHeight;

  /// Characters per line of post text.
  final int columnWidth;

  final bool frost;

  /// How much of the theme's background is kept when frosted (the rest is the
  /// blurred desktop).
  final double frostOpacity;
}
