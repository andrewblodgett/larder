/// Choosing a blog's level: Pinned, Normal or Quiet (PLAN.md §4), as three
/// words, like every other choice (see [Choices]).
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../core/store.dart';

class LevelChoice extends StatelessWidget {
  const LevelChoice({super.key, required this.level, required this.onChanged});

  final Level level;
  final ValueChanged<Level> onChanged;

  @override
  Widget build(BuildContext context) {
    return Choices<Level>(
      options: [for (final choice in Level.values) (choice, levelName(choice))],
      chosen: level,
      onChoose: onChanged,
      style: Look.of(context).type.small,
    );
  }
}

String levelName(Level level) => switch (level) {
  Level.pinned => 'Pinned',
  Level.normal => 'Normal',
  Level.quiet => 'Quiet',
};
