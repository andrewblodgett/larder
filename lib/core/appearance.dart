/// How Larder looks and how posts are set, which the settings page changes
/// (see settings.dart).
library;

import 'json_fields.dart';
import 'themes.dart';

/// Use the desktop's own font instead of a bundled one.
const systemFont = 'System';

/// A font that comes with Larder.
class BundledFont {
  const BundledFont(this.family, {required this.serif, this.splitLatin = false});

  final String family;
  final bool serif;

  /// Whether characters beyond basic Latin are in a separate "Ext" family
  /// (see pubspec.yaml), which keeps the more common file small.
  final bool splitLatin;
}

/// The fonts offered for post text and for the interface: serifs, then sans
/// serifs. Any of them can be used for either.
const bundledFonts = [
  BundledFont('Literata', serif: true, splitLatin: true),
  BundledFont('Newsreader', serif: true, splitLatin: true),
  BundledFont('Source Serif 4', serif: true),
  BundledFont('Charis SIL', serif: true),
  BundledFont('Crimson Pro', serif: true, splitLatin: true),
  BundledFont('EB Garamond', serif: true, splitLatin: true),
  BundledFont('Libre Baskerville', serif: true),
  BundledFont('Inter', serif: false, splitLatin: true),
  BundledFont('IBM Plex Sans', serif: false),
  BundledFont('Source Sans 3', serif: false),
  BundledFont('Atkinson Hyperlegible', serif: false, splitLatin: true),
];

final fontChoices = [for (final font in bundledFonts) font.family, systemFont];

/// The family that holds [family]'s characters beyond basic Latin, if any.
String? latinExtOf(String family) {
  for (final font in bundledFonts) {
    if (font.family == family) return font.splitLatin ? '$family Ext' : null;
  }
  return null;
}

/// The steps the settings page offers.
const textSizes = [15.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 24.0];
const interfaceSizes = [14.0, 15.0, 16.0, 17.0, 18.0];
const lineHeights = [1.4, 1.5, 1.6, 1.7, 1.8, 1.9];
const columnWidths = [56, 60, 64, 68, 72, 76, 80, 84];
const frostOpacities = [0.6, 0.7, 0.78, 0.86, 0.94];

/// Space between paragraphs, as a share of a line.
const paragraphSpacings = [0.5, 1.0, 1.5, 2.0];

/// Extra space between letters, as a share of the text size.
const letterSpacings = [-0.01, 0.0, 0.01, 0.02];

/// How much bigger than usual headings in posts are.
const headingScales = [0.9, 1.0, 1.15, 1.3];

/// How close together rows in lists are.
enum Density { compact, comfortable, roomy }

/// Where a footnote shows when you point at or click its number.
enum Footnotes { popover, atEnd }

class Appearance {
  const Appearance({
    this.theme = defaultTheme,
    this.followDesktop = false,
    this.lightTheme = 'paper',
    this.darkTheme = defaultTheme,
    this.accent = defaultAccent,
    this.frost = true,
    this.frostOpacity = 0.86,
    this.textFont = 'Literata',
    this.interfaceFont = 'Newsreader',
    this.figuresFont = 'Monaspace Xenon',
    this.interfaceSize = 16,
    this.density = Density.comfortable,
    this.textSize = 19,
    this.lineHeight = 1.6,
    this.columnWidth = 68,
    this.paragraphSpacing = 1.0,
    this.letterSpacing = 0,
    this.headingScale = 1.0,
    this.justify = false,
    this.widePictures = false,
    this.dimPictures = true,
    this.footnotes = Footnotes.popover,
  });

  factory Appearance.fromJson(Object? json) {
    const defaults = Appearance();
    final fields = JsonFields(json);
    return Appearance(
      theme: fields.pick('theme', defaults.theme, themes.containsKey),
      followDesktop: fields.pick('followDesktop', defaults.followDesktop),
      lightTheme: fields.pick('lightTheme', defaults.lightTheme, themes.containsKey),
      darkTheme: fields.pick('darkTheme', defaults.darkTheme, themes.containsKey),
      accent: fields.pick('accent', defaults.accent, accents.containsKey),
      frost: fields.pick('frost', defaults.frost),
      frostOpacity: fields.number('frostOpacity', defaults.frostOpacity, frostOpacities),
      textFont: fields.pick('textFont', defaults.textFont, fontChoices.contains),
      interfaceFont: fields.pick('interfaceFont', defaults.interfaceFont, fontChoices.contains),
      interfaceSize: fields.number('interfaceSize', defaults.interfaceSize, interfaceSizes),
      density: fields.choice('density', Density.values, defaults.density),
      textSize: fields.number('textSize', defaults.textSize, textSizes),
      lineHeight: fields.number('lineHeight', defaults.lineHeight, lineHeights),
      columnWidth: fields.pick('columnWidth', defaults.columnWidth, columnWidths.contains),
      paragraphSpacing: fields.number(
        'paragraphSpacing',
        defaults.paragraphSpacing,
        paragraphSpacings,
      ),
      letterSpacing: fields.number('letterSpacing', defaults.letterSpacing, letterSpacings),
      headingScale: fields.number('headingScale', defaults.headingScale, headingScales),
      justify: fields.pick('justify', defaults.justify),
      widePictures: fields.pick('widePictures', defaults.widePictures),
      dimPictures: fields.pick('dimPictures', defaults.dimPictures),
      footnotes: fields.choice('footnotes', Footnotes.values, defaults.footnotes),
    );
  }

  Map<String, Object?> toJson() => {
    'theme': theme,
    'followDesktop': followDesktop,
    'lightTheme': lightTheme,
    'darkTheme': darkTheme,
    'accent': accent,
    'frost': frost,
    'frostOpacity': frostOpacity,
    'textFont': textFont,
    'interfaceFont': interfaceFont,
    'interfaceSize': interfaceSize,
    'density': density.name,
    'textSize': textSize,
    'lineHeight': lineHeight,
    'columnWidth': columnWidth,
    'paragraphSpacing': paragraphSpacing,
    'letterSpacing': letterSpacing,
    'headingScale': headingScale,
    'justify': justify,
    'widePictures': widePictures,
    'dimPictures': dimPictures,
    'footnotes': footnotes.name,
  };

  Appearance copyWith({
    String? theme,
    bool? followDesktop,
    String? lightTheme,
    String? darkTheme,
    String? accent,
    bool? frost,
    double? frostOpacity,
    String? textFont,
    String? interfaceFont,
    double? interfaceSize,
    Density? density,
    double? textSize,
    double? lineHeight,
    int? columnWidth,
    double? paragraphSpacing,
    double? letterSpacing,
    double? headingScale,
    bool? justify,
    bool? widePictures,
    bool? dimPictures,
    Footnotes? footnotes,
  }) => Appearance(
    theme: theme ?? this.theme,
    followDesktop: followDesktop ?? this.followDesktop,
    lightTheme: lightTheme ?? this.lightTheme,
    darkTheme: darkTheme ?? this.darkTheme,
    accent: accent ?? this.accent,
    frost: frost ?? this.frost,
    frostOpacity: frostOpacity ?? this.frostOpacity,
    textFont: textFont ?? this.textFont,
    interfaceFont: interfaceFont ?? this.interfaceFont,
    figuresFont: figuresFont,
    interfaceSize: interfaceSize ?? this.interfaceSize,
    density: density ?? this.density,
    textSize: textSize ?? this.textSize,
    lineHeight: lineHeight ?? this.lineHeight,
    columnWidth: columnWidth ?? this.columnWidth,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    headingScale: headingScale ?? this.headingScale,
    justify: justify ?? this.justify,
    widePictures: widePictures ?? this.widePictures,
    dimPictures: dimPictures ?? this.dimPictures,
    footnotes: footnotes ?? this.footnotes,
  );

  // --- colors ---

  /// The theme, unless [followDesktop].
  final String theme;

  /// Use [lightTheme] or [darkTheme], whichever matches the desktop's setting.
  final bool followDesktop;
  final String lightTheme;
  final String darkTheme;

  /// The color of links, the page showing, and choices made (see [accents]).
  final String accent;

  final bool frost;

  /// How much of the theme's background is kept when frosted (the rest is the
  /// blurred desktop).
  final double frostOpacity;

  /// The theme to use while the desktop is [dark] or not.
  String themeFor({required bool dark}) => followDesktop ? (dark ? darkTheme : lightTheme) : theme;

  // --- fonts and the interface ---

  /// Post text, titles and headings.
  final String textFont;

  /// The top bar, labels, blog names.
  final String interfaceFont;

  /// Numbers: times, counts. Not offered as a setting: tabular figures need
  /// a font made for them, and only this one is bundled.
  final String figuresFont;

  /// The size of interface text; the rest of the interface scales with it.
  final double interfaceSize;

  final Density density;

  // --- posts ---

  final double textSize;
  final double lineHeight;

  /// Characters per line of post text.
  final int columnWidth;

  /// Space between paragraphs, as a share of a line.
  final double paragraphSpacing;

  /// Extra space between letters, as a share of the text size.
  final double letterSpacing;

  /// How much bigger than usual headings in posts are.
  final double headingScale;

  /// Text set flush on both sides.
  final bool justify;

  /// Pictures may be wider than the column of text (up to the window).
  final bool widePictures;

  /// Pictures dimmed a little on dark themes, so they do not glare.
  final bool dimPictures;

  final Footnotes footnotes;
}
