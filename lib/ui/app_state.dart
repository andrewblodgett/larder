/// The desktop app's parts in one place (the library, the window, which page
/// is showing) and the keys that act on them.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/store.dart';
import '../platform/picture_cache.dart';
import '../platform/window.dart';
import 'library.dart';

enum LarderPage {
  posts('Posts'),
  blogs('Blogs');

  const LarderPage(this.title);
  final String title;
}

class AppState extends ChangeNotifier {
  AppState({
    required this.library,
    required this.window,
    required this.pictures,
    this.appearance = const Appearance(),
  });

  final Library library;
  final AppWindow window;
  final PictureCache pictures;
  final Appearance appearance;

  /// The post open in the reader, or null for the list.
  Post? get reading => _reading;
  Post? _reading;

  /// Whether the top bar and scrollbar have faded out (while reading, after
  /// you scroll; moving the mouse brings them back).
  bool get chromeHidden => _chromeHidden;
  bool _chromeHidden = false;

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
    if (page == _page && _reading == null) return;
    _page = page;
    _reading = null;
    _chromeHidden = false;
    notifyListeners();
  }

  void openPost(Post post) {
    _reading = post;
    _subscribing = false;
    notifyListeners();
  }

  void closePost() {
    if (_reading == null) return;
    _reading = null;
    _chromeHidden = false;
    notifyListeners();
  }

  void hideChrome() {
    if (_chromeHidden || _reading == null) return;
    _chromeHidden = true;
    notifyListeners();
  }

  void showChrome() {
    if (!_chromeHidden) return;
    _chromeHidden = false;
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
