import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/themes.dart';

void main() {
  test('every theme keeps its text well readable on its ground', () {
    for (final theme in themes.values) {
      for (final MapEntry(key: role, value: color) in theme.textColors.entries) {
        expect(
          contrastRatio(color, theme.ground),
          greaterThanOrEqualTo(minimumContrast[role]!),
          reason: '${theme.name} $role',
        );
      }
    }
  });

  test('the default theme exists', () => expect(themes, contains(defaultTheme)));

  test('every accent reads as well as faint text on every theme, and keeps some color', () {
    for (final theme in themes.values) {
      for (final name in accents.keys) {
        // COSMIC's default accent stands in for the desktop's.
        final color = accentOn(theme, name, desktop: 0x63D0DF);
        expect(
          contrastRatio(color, theme.ground),
          greaterThanOrEqualTo(minimumContrast['faint']!),
          reason: '${theme.name} $name',
        );
        if (name != 'ink') expect(color, isNot(theme.ink), reason: '${theme.name} $name');
      }
    }
  });

  test("the desktop's accent is ink until the desktop says what it is", () {
    final theme = themes[defaultTheme]!;
    expect(accentOn(theme, 'desktop'), theme.ink);
  });

  test("any desktop accent, however dark or pale, is made readable", () {
    for (final theme in themes.values) {
      for (final desktop in [0x000000, 0xFFFFFF, 0x0000FF, 0xFFFF00]) {
        expect(
          contrastRatio(accentOn(theme, 'desktop', desktop: desktop), theme.ground),
          greaterThanOrEqualTo(minimumContrast['faint']!),
          reason: '${theme.name} $desktop',
        );
      }
    }
  });
}
