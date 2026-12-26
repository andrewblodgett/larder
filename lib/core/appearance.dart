/// How Larder looks and how posts are set, which the settings page changes
/// (see settings.dart).
library;

import 'package:cosmic_kit/cosmic_kit.dart';

import 'json_fields.dart';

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

/// Code and numbers. Not a setting: tabular figures need a font made for them,
/// and only this one is bundled.
const figuresFont = 'Monaspace Xenon';

final fontChoices = [for (final font in bundledFonts) font.family, systemFont];

/// The families that hold [family]'s characters beyond basic Latin, if any.
List<String> latinExtOf(String family) => [
  for (final font in bundledFonts)
    if (font.family == family && font.splitLatin) '$family Ext',
];

/// The steps the settings page offers.
const textSizes = [15.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 24.0];
const lineHeights = [1.4, 1.5, 1.6, 1.7, 1.8, 1.9];
const columnWidths = [56, 60, 64, 68, 72, 76, 80, 84];

/// Space between paragraphs, as a share of a line.
const paragraphSpacings = [0.5, 1.0, 1.5, 2.0];

/// Extra space between letters, as a share of the text size.
const letterSpacings = [-0.01, 0.0, 0.01, 0.02];

/// How much bigger than usual headings in posts are.
const headingScales = [0.9, 1.0, 1.15, 1.3];

/// How the interface looks until you change it: COSMIC's, else Larder's own
/// colors in the font of its titles.
const defaultLook = LookSettings(interfaceFont: 'Newsreader');

/// Where a footnote shows when you point at or click its number.
enum Footnotes { popover, atEnd }

class Appearance {
  const Appearance({
    this.look = defaultLook,
    this.textFont = 'Literata',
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
      look: LookSettings.fromJson(fields.section('look'), defaults: _olderLook(fields)),
      textFont: fields.pick('textFont', defaults.textFont, fontChoices.contains),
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
    'look': look.toJson(),
    'textFont': textFont,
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
    LookSettings? look,
    String? textFont,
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
    look: look ?? this.look,
    textFont: textFont ?? this.textFont,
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

  /// The interface: colors, glass, font, size and density.
  final LookSettings look;

  // --- posts ---

  /// Post text, titles and headings.
  final String textFont;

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

/// The look as Larder saved it before it shared cosmic_kit's settings, so that
/// a theme you had chosen is still there when you turn from COSMIC's.
LookSettings _olderLook(JsonFields fields) => LookSettings.fromJson({
  'theme': fields.pick<String?>('theme', null),
  'lightTheme': fields.pick<String?>('lightTheme', null),
  'darkTheme': fields.pick<String?>('darkTheme', null),
  'accent': fields.pick<String?>('accent', null),
  'glass': fields.pick<bool?>('frost', null),
  'glassOpacity': fields.pick<num?>('frostOpacity', null),
  'interfaceFont': fields.pick<String?>('interfaceFont', null),
  'interfaceSize': fields.pick<num?>('interfaceSize', null),
  'density': switch (fields.pick<String?>('density', null)) {
    'comfortable' => Density.standard.name,
    'roomy' => Density.spacious.name,
    final density => density,
  },
}, defaults: defaultLook);
