/// How Larder looks, which the settings page changes (see settings.dart).
library;

import 'themes.dart';

/// Use the desktop's own font instead of a bundled one.
const systemFont = 'System';

/// The fonts offered for post text, and for the interface.
const textFonts = ['Literata', 'Newsreader', systemFont];
const interfaceFonts = ['Newsreader', 'Literata', systemFont];

/// The steps the settings page offers.
const textSizes = [15.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 24.0];
const lineHeights = [1.4, 1.5, 1.6, 1.7, 1.8, 1.9];
const columnWidths = [56, 60, 64, 68, 72, 76, 80, 84];
const frostOpacities = [0.6, 0.7, 0.78, 0.86, 0.94];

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

  /// Read from settings.json, each value checked: one that is missing, of the
  /// wrong kind, or not among the choices keeps its default, so a hand-edited
  /// or older file never stops Larder from starting.
  factory Appearance.fromJson(Map<String, Object?> json) {
    const defaults = Appearance();
    T pick<T>(String key, T fallback, bool Function(T) allowed) => switch (json[key]) {
      final T value when allowed(value) => value,
      _ => fallback,
    };
    double number(String key, double fallback, List<double> choices) => switch (json[key]) {
      final num value when choices.contains(value.toDouble()) => value.toDouble(),
      _ => fallback,
    };
    return Appearance(
      theme: pick<String>('theme', defaults.theme, themes.containsKey),
      textFont: pick<String>('textFont', defaults.textFont, textFonts.contains),
      interfaceFont: pick<String>('interfaceFont', defaults.interfaceFont, interfaceFonts.contains),
      textSize: number('textSize', defaults.textSize, textSizes),
      lineHeight: number('lineHeight', defaults.lineHeight, lineHeights),
      columnWidth: pick<int>('columnWidth', defaults.columnWidth, columnWidths.contains),
      frost: pick<bool>('frost', defaults.frost, (_) => true),
      frostOpacity: number('frostOpacity', defaults.frostOpacity, frostOpacities),
    );
  }

  Map<String, Object?> toJson() => {
    'theme': theme,
    'textFont': textFont,
    'interfaceFont': interfaceFont,
    'textSize': textSize,
    'lineHeight': lineHeight,
    'columnWidth': columnWidth,
    'frost': frost,
    'frostOpacity': frostOpacity,
  };

  Appearance copyWith({
    String? theme,
    String? textFont,
    String? interfaceFont,
    double? textSize,
    double? lineHeight,
    int? columnWidth,
    bool? frost,
    double? frostOpacity,
  }) => Appearance(
    theme: theme ?? this.theme,
    textFont: textFont ?? this.textFont,
    interfaceFont: interfaceFont ?? this.interfaceFont,
    figuresFont: figuresFont,
    textSize: textSize ?? this.textSize,
    lineHeight: lineHeight ?? this.lineHeight,
    columnWidth: columnWidth ?? this.columnWidth,
    frost: frost ?? this.frost,
    frostOpacity: frostOpacity ?? this.frostOpacity,
  );

  final String theme;

  /// Post text, titles and headings.
  final String textFont;

  /// The top bar, labels, blog names.
  final String interfaceFont;

  /// Numbers: times, counts. Not offered as a setting: tabular figures need
  /// a font made for them, and only this one is bundled.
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
