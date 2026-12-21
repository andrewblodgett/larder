/// Color themes, and the WCAG contrast math that keeps every one of them readable.
///
/// Colors are 0xRRGGBB integers so this file needs no Flutter; the interface turns
/// them into `Color`s.
library;

import 'dart:math' as math;

class Theme {
  const Theme({
    required this.name,
    required this.label,
    required this.ground,
    required this.ink,
    required this.detail,
    required this.faint,
    required this.rule,
    required this.mark,
    required this.slip,
  });

  final String name;
  final String label;

  /// Page background.
  final int ground;

  /// Entry text.
  final int ink;

  /// Dates, counts, labels.
  final int detail;

  /// Prompts and hints; see [minimumContrast].
  final int faint;

  /// Hairlines between rows (decorative, no contrast requirement).
  final int rule;

  /// Search-match highlight background.
  final int mark;

  /// The wavy underline under a word that looks misspelled: a muted red, the
  /// color spell checkers have taught everyone to read (decorative, like rule).
  final int slip;

  Map<String, int> get textColors => {'ink': ink, 'detail': detail, 'faint': faint};

  bool get isDark => relativeLuminance(ground) < 0.2;
}

/// A theme whose hairline, highlight and misspelling colors are worked out
/// from its ground and ink: the hairline 15% of the way from ground to ink,
/// the highlight 22%.
Theme _theme(
  String name,
  String label, {
  required int ground,
  required int ink,
  required int detail,
  required int faint,
  int? slip,
}) => Theme(
  name: name,
  label: label,
  ground: ground,
  ink: ink,
  detail: detail,
  faint: faint,
  rule: mix(ground, ink, 0.15),
  mark: mix(ground, ink, 0.22),
  slip: slip ?? 0xB5654F,
);

/// Every theme, in the order the settings page lists them. Each passes
/// [minimumContrast] for its text colors (checked by a test): well above the
/// WCAG minimum, since interface text is small and frosted glass lets the
/// desktop show through behind it.
final themes = <String, Theme>{
  for (final theme in [
    _theme('black', 'Black', ground: 0x000000, ink: 0xEEEBE5, detail: 0xB8B4AC, faint: 0x9E9A92),
    _theme('night', 'Night', ground: 0x0E1116, ink: 0xE6EDF3, detail: 0xB4BDC7, faint: 0x9AA4AF),
    _theme('dim', 'Dim', ground: 0x1B1B1A, ink: 0xE4E0D8, detail: 0xBDB9B1, faint: 0xA6A29A),
    _theme(
      'gruvbox',
      'Gruvbox',
      ground: 0x282828,
      ink: 0xEBDBB2,
      detail: 0xD5C4A1,
      faint: 0xBDAE93,
      slip: 0xFB4934,
    ),
    _theme(
      'solarized-dark',
      'Solarized dark',
      ground: 0x002B36,
      ink: 0xEEE8D5,
      detail: 0xC5CCC9,
      faint: 0xA7B4B4,
      slip: 0xDC322F,
    ),
    _theme(
      'contrast',
      'High contrast',
      ground: 0x000000,
      ink: 0xFFFFFF,
      detail: 0xE6E6E6,
      faint: 0xD0D0D0,
      slip: 0xFF5555,
    ),
    _theme(
      'paper',
      'Paper',
      ground: 0xF4F1EA,
      ink: 0x161513,
      detail: 0x45423D,
      faint: 0x5A5650,
      slip: 0xA8452C,
    ),
    _theme(
      'sepia',
      'Sepia',
      ground: 0xF1E7D0,
      ink: 0x2B2116,
      detail: 0x4A3D2E,
      faint: 0x5C4E3B,
      slip: 0xA8452C,
    ),
    _theme(
      'solarized-light',
      'Solarized light',
      ground: 0xFDF6E3,
      ink: 0x073642,
      detail: 0x2F4F57,
      faint: 0x43626A,
      slip: 0xDC322F,
    ),
    _theme('slate', 'Slate', ground: 0x1E2329, ink: 0xE3E8EE, detail: 0xBCC4CD, faint: 0xA3ACB7),
    _theme('forest', 'Forest', ground: 0x17201B, ink: 0xE2EADF, detail: 0xBAC6B7, faint: 0xA1AE9E),
    _theme('mist', 'Mist', ground: 0xE9EDF1, ink: 0x14191F, detail: 0x39424C, faint: 0x4B5560),
    _theme('linen', 'Linen', ground: 0xFAF7F2, ink: 0x1A1815, detail: 0x45403A, faint: 0x5A544C),
  ])
    theme.name: theme,
};

/// The contrast against the ground each text color must reach.
const minimumContrast = {'ink': 10.0, 'detail': 7.5, 'faint': 6.0};

const defaultTheme = 'black';

/// Accent colors: the color of links, the page showing and the choices made.
/// Each is a hue; [accentOn] darkens or lightens it for a theme until it
/// reads as well as the theme's faint text. 'ink' is no accent at all, and
/// 'desktop' is the desktop's own accent (COSMIC's), whatever it is.
const accents = {
  'ink': ('None', 0),
  'desktop': ('COSMIC', 0),
  'blue': ('Blue', 0x4A8FE0),
  'teal': ('Teal', 0x2BA39A),
  'green': ('Green', 0x5DA34A),
  'amber': ('Amber', 0xD9962B),
  'rose': ('Rose', 0xD9577A),
  'violet': ('Violet', 0x9A72DB),
};

const defaultAccent = 'ink';

/// The accent [name] as it is drawn on [theme]: its hue moved toward the
/// theme's ink, in small steps, until it has the contrast [minimumContrast]
/// asks of faint text. [desktop] is the desktop's accent, for 'desktop'
/// (ink while it is unknown).
int accentOn(Theme theme, String name, {int? desktop}) {
  final hue = name == 'desktop' ? desktop : accents[name]?.$2;
  if (hue == null || name == 'ink') return theme.ink;
  final needed = minimumContrast['faint']!;
  for (var step = 0; step <= 20; step++) {
    final color = mix(hue, theme.ink, step / 20);
    if (contrastRatio(color, theme.ground) >= needed) return color;
  }
  return theme.ink;
}

/// The color [fraction] of the way from [start] to [end], mixing each sRGB channel.
int mix(int start, int end, double fraction) {
  int channel(int shift) {
    final a = (start >> shift) & 0xFF, b = (end >> shift) & 0xFF;
    return (a + (b - a) * fraction).round();
  }

  return (channel(16) << 16) | (channel(8) << 8) | channel(0);
}

/// Shades for a heatmap or bars: index 0 (nothing) is the rule color, and each
/// step moves evenly toward the ink color, which is the most.
List<int> sequentialScale(Theme theme, {int steps = 4}) => [
  theme.rule,
  for (var step = 1; step <= steps; step++) mix(theme.rule, theme.ink, step / steps),
];

/// sRGB channel (0-255) to linear light, as defined by WCAG 2.
double _linear(int value) {
  final c = value / 255;
  return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double relativeLuminance(int color) =>
    0.2126 * _linear((color >> 16) & 0xFF) +
    0.7152 * _linear((color >> 8) & 0xFF) +
    0.0722 * _linear(color & 0xFF);

/// (L_lighter + 0.05) / (L_darker + 0.05); 4.5 is the WCAG AA minimum for body text.
double contrastRatio(int foreground, int background) {
  final a = relativeLuminance(foreground), b = relativeLuminance(background);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}
