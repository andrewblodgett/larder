/// The desktop app's parts in one place (the library, the window, which page
/// is showing) and the keys that act on them.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../platform/window.dart';
import 'library.dart';

enum LarderPage {
  posts('Posts'),
  blogs('Blogs');

  const LarderPage(this.title);
  final String title;
}

class AppState extends ChangeNotifier {
  AppState({required this.library, required this.window, this.appearance = const Appearance()});

  final Library library;
  final AppWindow window;
  final Appearance appearance;

  LarderPage get page => _page;
  LarderPage _page = LarderPage.posts;

  /// Whether the subscribe field is open under the top bar.
  bool get subscribing => _subscribing;
  bool _subscribing = false;

  Future<void> start() async {
    await window.connect();
    await window.setFrost(appearance.frost);
    library.startRefreshing();
  }

  void show(LarderPage page) {
    if (page == _page) return;
    _page = page;
    notifyListeners();
  }

  void openSubscribe() {
    _subscribing = true;
    notifyListeners();
  }

  void closeSubscribe() {
    if (!_subscribing) return;
    _subscribing = false;
    notifyListeners();
  }

  /// Keys the focused widget did not handle.
  ///
  ///     Ctrl+L   subscribe to a blog      Ctrl+R   check every blog now
  ///     Ctrl+1   Posts                    Ctrl+2   Blogs
  ///     F11      full screen              Ctrl+Q   quit
  ///     Esc      close the subscribe field
  KeyEventResult onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final key = event.logicalKey;
    void Function()? action;
    if (ctrl && key == LogicalKeyboardKey.keyL) action = openSubscribe;
    if (ctrl && key == LogicalKeyboardKey.keyR) action = library.refresh;
    if (ctrl && key == LogicalKeyboardKey.digit1) action = () => show(LarderPage.posts);
    if (ctrl && key == LogicalKeyboardKey.digit2) action = () => show(LarderPage.blogs);
    if (ctrl && key == LogicalKeyboardKey.keyQ) action = window.close;
    if (key == LogicalKeyboardKey.f11) action = window.toggleFullscreen;
    if (key == LogicalKeyboardKey.escape && _subscribing) action = closeSubscribe;
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }
}
