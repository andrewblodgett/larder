/// The current look (colors, type, frost) handed down the widget tree, so a
/// widget asks `Look.of(context)` instead of being passed settings.
library;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import 'themes.dart';
import 'typography.dart';

class Look {
  Look(this.appearance, {this.frosted = false})
    : colors = ThemeColors.named(appearance.theme),
      type = TypeScale(appearance, ThemeColors.named(appearance.theme));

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
      look.appearance != oldWidget.look.appearance || look.frosted != oldWidget.look.frosted;
}
