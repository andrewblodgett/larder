/// The current look (colors, type, frost) handed down the widget tree, so a
/// widget asks `Look.of(context)` instead of being passed settings.
library;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import 'themes.dart';
import 'typography.dart';

class Look {
  /// [desktopDark] is whether the desktop is set to dark, for an appearance
  /// that follows it.
  factory Look(Appearance appearance, {bool frosted = false, bool desktopDark = true}) {
    final colors = ThemeColors.named(
      appearance.themeFor(dark: desktopDark),
      accent: appearance.accent,
    );
    return Look._(appearance, colors, TypeScale(appearance, colors), frosted: frosted);
  }

  Look._(this.appearance, this.colors, this.type, {required this.frosted});

  final Appearance appearance;
  final ThemeColors colors;
  final TypeScale type;

  /// Whether the compositor is blurring the desktop behind the window.
  final bool frosted;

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
      look.colors.name != oldWidget.look.colors.name;
}
