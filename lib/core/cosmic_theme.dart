/// Reading the COSMIC desktop's theme: whether it is dark, its accent color,
/// and how round it draws corners, so Larder can look like COSMIC's own apps.
///
/// COSMIC keeps each setting in a file of its own, in RON (Rust's object
/// notation), at `~/.config/cosmic/<id>/v<version>/<key>`, falling back to the
/// system's defaults under /usr/share/cosmic. The files are read in
/// platform/desktop_theme.dart; this file only makes sense of their text.
library;

/// What Larder takes from the desktop. Each part is null where the desktop
/// did not say (not COSMIC, or a file Larder could not read).
class DesktopTheme {
  const DesktopTheme({this.dark, this.accent, this.cornerRadii});

  /// None of it known.
  static const unknown = DesktopTheme();

  /// Whether the desktop is set to dark.
  final bool? dark;

  /// The accent color, 0xRRGGBB.
  final int? accent;

  final CornerRadii? cornerRadii;

  @override
  bool operator ==(Object other) =>
      other is DesktopTheme &&
      other.dark == dark &&
      other.accent == accent &&
      other.cornerRadii == cornerRadii;

  @override
  int get hashCode => Object.hash(dark, accent, cornerRadii);
}

/// The two of COSMIC's corner sizes Larder uses. COSMIC's "Roundness"
/// setting (round, slightly round, square) sets them all.
class CornerRadii {
  const CornerRadii({required this.small, required this.extraLarge});

  /// radius_s: 8 unless the style is square (2).
  final double small;

  /// radius_xl: 160 (a circle, on anything button-sized) when round, 8
  /// slightly round, 2 square.
  final double extraLarge;

  /// The window's corners, as COSMIC's apps round theirs: radius_s with 4
  /// added, unless it is under 4 (square).
  double get window => small < 4 ? small : small + 4;

  /// The hover highlight of a header bar button, as COSMIC's apps draw it.
  double get button => extraLarge;

  @override
  bool operator ==(Object other) =>
      other is CornerRadii && other.small == small && other.extraLarge == extraLarge;

  @override
  int get hashCode => Object.hash(small, extraLarge);
}

/// The `true` or `false` of a file like Mode's `is_dark`, or null.
bool? parseCosmicBool(String text) => switch (text.trim()) {
  'true' => true,
  'false' => false,
  _ => null,
};

/// The `base` color of a theme's `accent` file (a "component": its colors at
/// rest, hovered, pressed and so on), as 0xRRGGBB, or null.
int? parseCosmicAccent(String text) {
  final base = RegExp(r'\bbase\s*:\s*').firstMatch(text);
  if (base == null) return null;
  return parseCosmicColor(text.substring(base.end));
}

/// The color at the start of [text], as 0xRRGGBB, or null. COSMIC writes a
/// color either as a hex string, "#RRGGBB" or "#RRGGBBAA", or (older
/// versions) as a struct of channels from 0 to 1:
/// `(red: 0.39, green: 0.82, blue: 0.85, alpha: 1.0)`.
int? parseCosmicColor(String text) {
  final hex = RegExp(r'^\s*"#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?"').firstMatch(text);
  if (hex != null) return int.parse(hex[1]!, radix: 16);
  final struct = RegExp(r'^\s*\(([^)]*)\)').firstMatch(text);
  if (struct == null) return null;
  double? channel(String name) =>
      switch (RegExp('\\b$name\\s*:\\s*([0-9.eE+-]+)').firstMatch(struct[1]!)) {
        final match? => double.tryParse(match[1]!),
        null => null,
      };
  final red = channel('red'), green = channel('green'), blue = channel('blue');
  if (red == null || green == null || blue == null) return null;
  int byte(double value) => (value.clamp(0.0, 1.0) * 255).round();
  return (byte(red) << 16) | (byte(green) << 8) | byte(blue);
}

/// The radii in a theme's `corner_radii` file, or null. Each radius is four
/// numbers, one per corner, written `(8.0, 8.0, 8.0, 8.0)` or with square
/// brackets; Larder takes the first, as COSMIC rounds all four alike.
CornerRadii? parseCosmicCornerRadii(String text) {
  double? radius(String name) =>
      switch (RegExp('\\b$name\\s*:\\s*[(\\[]\\s*([0-9.]+)').firstMatch(text)) {
        final match? => double.tryParse(match[1]!),
        null => null,
      };
  final small = radius('radius_s'), extraLarge = radius('radius_xl');
  if (small == null || extraLarge == null) return null;
  return CornerRadii(small: small, extraLarge: extraLarge);
}
