/// The command palette (Ctrl+Shift+P): every command available right now,
/// found by typing any words of its name, with its keys beside it, so the
/// palette also teaches the keys.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'commands.dart';
import 'picker.dart';

class PaletteSheet extends StatelessWidget {
  const PaletteSheet({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final available = [
      for (final command in app.commands)
        if (command.isAvailable) command,
    ];
    return Picker<Command>(
      hint: 'Type a command',
      itemsFor: (query) => [
        for (final command in available)
          if (matchesWords(command.title, query))
            PickerItem(command, command.title, detail: command.keys?.label),
      ],
      onPick: (command) {
        app.closeSheet();
        command.run();
      },
      onDismiss: app.closeSheet,
      empty: 'No command matches.',
    );
  }
}

/// Whether every word of [query] appears in [text], ignoring case.
bool matchesWords(String text, String query) {
  final lower = text.toLowerCase();
  return query.toLowerCase().split(' ').where((word) => word.isNotEmpty).every(lower.contains);
}
