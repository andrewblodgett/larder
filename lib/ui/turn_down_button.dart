/// The thumbs down at the end of a row on Home: you are not interested, and
/// another post takes its place (Library.turnDown).
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

class TurnDownButton extends StatelessWidget {
  const TurnDownButton({super.key, required this.onTap});

  final VoidCallback onTap;

  /// How wide and high the button is, for a row without one to leave as much
  /// room.
  static const size = 24.0;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: onTap,
      tooltip: 'Not interested',
      builder: (context, hovered, focused) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(look.corners.button.clamp(0, size / 2)),
          color: hovered || focused ? textButtonHover : null,
        ),
        child: SvgPicture.string(
          _thumbDown,
          width: 16,
          height: 16,
          colorFilter: ColorFilter.mode(
            hovered || focused ? look.colors.ink : look.colors.detail,
            BlendMode.srcIn,
          ),
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// A cuff at the left, and a fist with its thumb down.
const _thumbDown = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" fill="none"
     stroke="#000" stroke-width="1.2" stroke-linejoin="round">
  <path d="M2 3h2.5v6H2z"/>
  <path d="M4.5 3h6.3a1.5 1.5 0 0 1 1.45 1.1l1.15 3.7a1.2 1.2 0 0 1-1.15 1.55H9.1
           l.5 2.75a1.25 1.25 0 0 1-2.35.8L4.5 9z"/>
</svg>''';
