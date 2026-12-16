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

/// The tabs in the top bar.
enum LarderPage {
  home('Home'),

  /// Shown once the ranker has enough to go on.
  picks('Picks'),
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

  /// The tab showing (or, under a blog's page, the tab it was opened from).
  LarderPage get page => _page;
  LarderPage _page = LarderPage.home;

  /// The blog whose own page is open over the tab, or null.
  int? get blogPage => _blogPage;
  int? _blogPage;

  /// Whether the subscribe field is open under the top bar.
  bool get subscribing => _subscribing;
  bool _subscribing = false;

  Future<void> start() async {
    await window.connect();
    await window.setFrost(appearance.frost);
    library.startRefreshing();
  }

  void show(LarderPage page) {
    if (page == _page && _reading == null && _blogPage == null) return;
    _page = page;
    _reading = null;
    _blogPage = null;
    _chromeHidden = false;
    _arrived();
    notifyListeners();
  }

  void openBlog(int blogId) {
    _blogPage = blogId;
    _reading = null;
    _subscribing = false;
    notifyListeners();
  }

  void closeBlog() {
    if (_blogPage == null) return;
    _blogPage = null;
    _arrived();
    notifyListeners();
  }

  void openPost(Post post) {
    _reading = post;
    _subscribing = false;
    library.markOpened(post);
    notifyListeners();
  }

  void closePost() {
    if (_reading == null) return;
    _reading = null;
    _chromeHidden = false;
    _arrived();
    notifyListeners();
  }

  /// Coming back to a page: Home may take its order again, if it is old.
  void _arrived() {
    if (_page == LarderPage.home && _blogPage == null && _reading == null) {
      library.retakeHomeOrderIfOld();
    }
  }

  /// Closes the app. A post being read is left first, so it saves where you
  /// were and how long you read: closing the window skips that otherwise.
  Future<void> quit() async {
    if (_reading != null) {
      closePost();
      // The frame that takes the reader away saves its session. A window
      // that is minimized may not draw one, so not forever.
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
    }
    await window.close();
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
  ///     Ctrl+1   Home      Ctrl+2   Picks      Ctrl+3   Blogs
  ///     F11      full screen              Ctrl+Q   quit
  ///     Esc      close the subscribe field, or a blog's page
  KeyEventResult onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final key = event.logicalKey;
    void Function()? action;
    if (ctrl && key == LogicalKeyboardKey.keyL) action = openSubscribe;
    if (ctrl && key == LogicalKeyboardKey.keyR) action = library.refresh;
    if (ctrl && key == LogicalKeyboardKey.digit1) action = () => show(LarderPage.home);
    if (ctrl && key == LogicalKeyboardKey.digit2 && library.ranking != null) {
      action = () => show(LarderPage.picks);
    }
    if (ctrl && key == LogicalKeyboardKey.digit3) action = () => show(LarderPage.blogs);
    if (ctrl && key == LogicalKeyboardKey.keyQ) action = quit;
    if (key == LogicalKeyboardKey.f11) action = window.toggleFullscreen;
    if (key == LogicalKeyboardKey.escape) {
      if (_subscribing) {
        action = closeSubscribe;
      } else if (_blogPage != null) {
        action = closeBlog;
      }
    }
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }
}
