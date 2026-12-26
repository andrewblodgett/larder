/// COSMIC's own icons for the window's buttons (and a tab's ×), from System76's
/// cosmic-icons. See README, Icons.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum CosmicIcon {
  minimize,
  maximize,
  restore,
  close;

  String get asset => 'assets/icons/cosmic/window-$name-symbolic.svg';

  /// Reads every icon ahead of time, so that the window's buttons are there in
  /// its first frame rather than a moment after.
  static Future<void> loadAll() =>
      Future.wait([for (final icon in values) SvgAssetLoader(icon.asset).loadBytes(null)]);
}

/// [icon] in one [color], in a square [size] wide. COSMIC draws its icons at 16,
/// the mark itself filling the middle half.
class CosmicIconView extends StatelessWidget {
  const CosmicIconView(this.icon, {super.key, required this.color, this.size = 16});

  final CosmicIcon icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    icon.asset,
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    excludeFromSemantics: true,
  );
}
