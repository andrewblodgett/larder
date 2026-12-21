/// The current look (colors, type, frost) handed down the widget tree, so a
/// widget asks `Look.of(context)` instead of being passed settings.
library;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/cosmic_theme.dart';
import 'themes.dart';
import 'typography.dart';

class Look {
  /// [desktop] is what COSMIC says of its theme, where it says it. Whether
  /// the desktop is dark falls back to [platformDark] (what GTK says), for an
  /// appearance that follows the desktop.
  factory Look(
    Appearance appearance, {
    bool frosted = false,
    DesktopTheme desktop = DesktopTheme.unknown,
    bool platformDark = true,
  }) {
    final colors = ThemeColors.named(
      appearance.themeFor(dark: desktop.dark ?? platformDark),
      accent: appearance.accent,
      desktopAccent: desktop.accent,
    );
    return Look._(
      appearance,
      colors,
      TypeScale(appearance, colors),
      frosted: frosted,
      buttonRadius: desktop.cornerRadii?.button,
    );
  }

  Look._(this.appearance, this.colors, this.type, {required this.frosted, this.buttonRadius});

  final Appearance appearance;
  final ThemeColors colors;
  final TypeScale type;

  /// Whether the compositor is blurring the desktop behind the window.
  final bool frosted;

  /// How round the hover highlight of the window's buttons is, as COSMIC's
  /// apps draw theirs; null for a circle.
  final double? buttonRadius;

  /// The window's background: the theme's ground, see-through when frosted.
  Color get background =>
      frosted ? colors.ground.withValues(alpha: appearance.frostOpacity) : colors.ground;

  static Look of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookScope>()!.look;
}

class LookScope extends InheritedWidget {
  const LookScope({super.key, required this.look, required super.child});

  final Look look;

  @override
  bool updateShouldNotify(LookScope oldWidget) =>
      look.appearance != oldWidget.look.appearance ||
      look.frosted != oldWidget.look.frosted ||
      look.colors.name != oldWidget.look.colors.name ||
      look.colors.accent != oldWidget.look.colors.accent ||
      look.buttonRadius != oldWidget.look.buttonRadius;
}
