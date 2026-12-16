/// Choosing a blog's level: Pinned, Normal or Quiet (PLAN.md §4), as three
/// words, the current one in full ink.
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'look.dart';
import 'widgets.dart';

class LevelChoice extends StatelessWidget {
  const LevelChoice({super.key, required this.level, required this.onChanged});

  final Level level;
  final ValueChanged<Level> onChanged;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final choice in Level.values) ...[
          if (choice != Level.values.first) const SizedBox(width: 12),
          TextLink(
            levelName(choice),
            style: look.type.caption.copyWith(
              color: choice == level ? look.colors.ink : look.colors.faint,
            ),
            onTap: choice == level ? null : () => onChanged(choice),
          ),
        ],
      ],
    );
  }
}

String levelName(Level level) => switch (level) {
  Level.pinned => 'Pinned',
  Level.normal => 'Normal',
  Level.quiet => 'Quiet',
};
