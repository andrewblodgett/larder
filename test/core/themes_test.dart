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
        final color = accentOn(theme, name);
        expect(
          contrastRatio(color, theme.ground),
          greaterThanOrEqualTo(minimumContrast['faint']!),
          reason: '${theme.name} $name',
        );
        if (name != 'ink') expect(color, isNot(theme.ink), reason: '${theme.name} $name');
      }
    }
  });
}
