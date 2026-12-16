/// Every command in the app, declared once: its name, its keys and what it
/// does. The key handler (AppState.onKey) and the command palette
/// (Ctrl+Shift+P) both read this one list, so they cannot drift apart.
///
/// Keys a page handles itself (the reader's scrolling, Esc stepping back a
/// layer) are not commands: they belong to what has focus.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../platform/places.dart';
import 'app_state.dart';

/// One key with its modifiers, matched exactly: Ctrl+P is not Ctrl+Shift+P.
@immutable
class Keystroke {
  const Keystroke(this.key, {this.control = false, this.shift = false});

  const Keystroke.ctrl(this.key, {this.shift = false}) : control = true;

  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;

  bool matches(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    return event.logicalKey == key &&
        keyboard.isControlPressed == control &&
        keyboard.isShiftPressed == shift &&
        !keyboard.isAltPressed;
  }

  String get label => [if (control) 'Ctrl', if (shift) 'Shift', key.keyLabel].join('+');
}

class Command {
  const Command({required this.title, required this.run, this.keys, this.available});

  final String title;
  final VoidCallback run;

  /// What runs it from the keyboard, if anything does.
  final Keystroke? keys;

  /// When this says no, the palette leaves the command out and its keys go
  /// to whatever has focus.
  final bool Function()? available;

  bool get isAvailable => available?.call() ?? true;
}

/// The available command [event] runs, if any.
Command? commandFor(List<Command> commands, KeyEvent event) {
  for (final command in commands) {
    if ((command.keys?.matches(event) ?? false) && command.isAvailable) return command;
  }
  return null;
}

List<Command> buildCommands(AppState app) {
  final library = app.library;
  bool reading() => app.reading != null;

  return [
    // --- pages ---
    Command(
      title: 'Home',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.digit1),
      run: () => app.show(LarderPage.home),
    ),
    Command(
      title: 'Blogs',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.digit2),
      run: () => app.show(LarderPage.blogs),
    ),
    Command(
      title: 'Continue',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.digit3),
      run: () => app.show(LarderPage.continuing),
    ),
    Command(
      title: 'Settings',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.comma),
      run: () => app.show(LarderPage.settings),
    ),
    Command(
      title: 'Search…',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyP),
      run: () => app.openSheet(Sheet.search),
    ),
    Command(
      title: 'Commands…',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyP, shift: true),
      run: () => app.openSheet(Sheet.commands),
    ),

    // --- the post being read ---
    Command(
      title: 'Save this post for later, or unsave it',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyS),
      run: app.toggleSaved,
      available: reading,
    ),
    Command(
      title: 'Open this post in the browser',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.enter),
      run: () => openInBrowser(app.reading!.url!),
      available: () => app.reading?.url != null,
    ),
    Command(
      title: 'Close this post',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyW),
      run: app.closePost,
      available: reading,
    ),

    // --- tabs ---
    Command(
      title: 'Next tab',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.tab),
      run: () => app.stepTabs(1),
      available: () => app.tabs.isNotEmpty,
    ),
    Command(
      title: 'Previous tab',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.tab, shift: true),
      run: () => app.stepTabs(-1),
      available: () => app.tabs.isNotEmpty,
    ),

    // --- blogs ---
    Command(
      title: 'Subscribe to a blog…',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyL),
      run: app.openSubscribe,
    ),
    Command(
      title: 'Check every blog now',
      keys: const Keystroke.ctrl(LogicalKeyboardKey.keyR),
      run: library.refresh,
    ),

    // --- window ---
    Command(
      title: 'Full screen',
      keys: const Keystroke(LogicalKeyboardKey.f11),
      run: app.window.toggleFullscreen,
    ),
    Command(title: 'Quit', keys: const Keystroke.ctrl(LogicalKeyboardKey.keyQ), run: app.quit),
  ];
}
