/// The desktop app's parts in one place (the library, the window, which page
/// is showing) and the keys that act on them.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/larder_link.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../platform/desktop_theme.dart';
import '../platform/picture_cache.dart';
import '../platform/single_instance.dart';
import '../platform/whole_file.dart';
import '../platform/window.dart';
import 'commands.dart';
import 'library.dart';
import 'subscribe_field.dart';
import 'tab_session.dart';

/// What can drop down under the top bar, one at a time.
enum Sheet {
  /// Search (Ctrl+P).
  search,

  /// The command palette (Ctrl+Shift+P).
  commands,
}

/// The tabs in the top bar.
enum LarderPage {
  home('Home'),
  blogs('Blogs'),
  continuing('Continue'),

  /// Not a tab: reached from the "Settings" link at the right of the bar.
  settings('Settings');

  const LarderPage(this.title);
  final String title;
}

class AppState extends ChangeNotifier {
  AppState({
    required this.library,
    required this.window,
    required this.pictures,
    Settings settings = const Settings(),
    this.settingsFile,
    this.sessionFile,
    this.instance,
    DesktopThemeWatcher? desktop,
  }) : _settings = settings,
       desktop = desktop ?? DesktopThemeWatcher.none() {
    library
      ..checkEvery = settings.checkEvery
      ..homeReach = settings.lists.homeReach;
    subscribeFocus.addListener(_subscribeFocusChanged);
  }

  final Library library;
  final AppWindow window;
  final PictureCache pictures;

  /// The COSMIC desktop's theme, which the look and the window's corners
  /// follow.
  final DesktopThemeWatcher desktop;

  /// What the settings page changes.
  Settings get settings => _settings;
  Settings _settings;

  Appearance get appearance => _settings.appearance;

  /// Where settings are saved, or null not to save them (tests).
  final File? settingsFile;

  /// The folder holding the library and settings, when there is one.
  String? get dataFolder => settingsFile?.parent.path;

  /// Applies and saves [settings]: the look at once, frosted glass in the
  /// window, how often blogs are checked from the next check.
  Future<void> changeSettings(Settings settings) async {
    final frostChanged = settings.appearance.frost != _settings.appearance.frost;
    _settings = settings;
    library
      ..checkEvery = settings.checkEvery
      ..homeReach = settings.lists.homeReach;
    if (!settings.behaviour.fadeTopBar) _chromeHidden = false;
    notifyListeners();
    if (frostChanged) await window.setFrost(settings.appearance.frost);
    try {
      await _settingsWriter?.write(settings.toJsonText());
    } on FileSystemException catch (error) {
      // The change still holds until Larder closes.
      debugPrint('the settings could not be saved: $error');
    }
  }

  late final _settingsWriter = settingsFile == null ? null : WholeFile(settingsFile!);
  late final _sessionWriter = sessionFile == null ? null : WholeFile(sessionFile!);

  /// Done once the open tabs, as they are now, are saved.
  Future<void> get tabsSaved => _sessionWriter?.settled ?? Future.value();

  /// The claim to be the one Larder running, given up on quitting so the
  /// next launch starts fresh instead of finding a dead socket.
  final SingleInstance? instance;

  /// The post showing, the active tab's, or null for a page.
  Post? get reading => _reading;
  Post? _reading;

  /// Posts open as tabs, in the order of the strip in the top bar. Only the
  /// active one has a reader: switching away saves your place and the time
  /// you spent, as closing did, and coming back picks up there.
  List<Post> get tabs => List.unmodifiable(_tabs);
  final _tabs = <Post>[];

  /// Tabs opened in the background and not looked at yet: they count as
  /// opened (for the ranker) only once you switch to them.
  final _notLookedAt = <int>{};

  /// Where the open tabs are saved, to come back when Larder next starts, or
  /// null not to save them (tests).
  final File? sessionFile;

  /// Whether the top bar and scrollbar have faded out (while reading, with
  /// the setting for it, once you scroll down; moving the mouse or scrolling
  /// up brings them back).
  bool get chromeHidden => _chromeHidden;
  bool _chromeHidden = false;

  /// Whether the pointer is on the top bar, which then does not fade: a page
  /// still gliding from a flick would take the tabs away as you reach for one.
  bool pointerOnTopBar = false;

  /// The tab showing (or, under a blog's page, the tab it was opened from).
  LarderPage get page => _page;
  LarderPage _page = LarderPage.home;

  /// The blog whose own page is open over the tab, or null.
  int? get blogPage => _blogPage;
  int? _blogPage;

  /// What is open under the top bar, or null.
  Sheet? get sheet => _sheet;
  Sheet? _sheet;

  /// Every command, with its keys: [onKey] and the palette read this.
  late final List<Command> commands = buildCommands(this);

  /// Gives the window its frost and corners. Called before it first shows.
  Future<void> dressWindow() async {
    await window.connect();
    await window.setFrost(appearance.frost);
    await _roundCornersLikeDesktop();
  }

  /// Starts what goes on while Larder is open: following the desktop's theme
  /// and checking the blogs.
  void start() {
    desktop
      ..addListener(_roundCornersLikeDesktop)
      ..watch();
    library.startRefreshing();
    unawaited(pictures.prune());
  }

  /// Rounds the window's corners as COSMIC rounds its apps' windows, when it
  /// says how.
  Future<void> _roundCornersLikeDesktop() async {
    final radii = desktop.theme.cornerRadii;
    if (radii != null) await window.setCornerRadius(radii.window);
  }

  /// Shows a page in place of a blog's page or a tab (which stays open).
  void show(LarderPage page) {
    if (page == _page && _reading == null && _blogPage == null) return;
    _page = page;
    _reading = null;
    _blogPage = null;
    _chromeHidden = false;
    _arrived();
    _saveSession();
    notifyListeners();
  }

  void openBlog(int blogId) {
    _blogPage = blogId;
    _reading = null;
    _sheet = null;
    _chromeHidden = false;
    _saveSession();
    notifyListeners();
  }

  void closeBlog() {
    if (_blogPage == null) return;
    _blogPage = null;
    _arrived();
    notifyListeners();
  }

  /// Opens [post] in a tab (after the active one), or switches to its tab
  /// if it has one. [inBackground] opens the tab without switching to it.
  void openPost(Post post, {bool inBackground = false}) {
    var tab = _tabs.where((open) => open.id == post.id).firstOrNull;
    if (tab == null) {
      tab = post;
      final active = _reading == null ? -1 : _tabs.indexWhere((open) => open.id == _reading!.id);
      _tabs.insert(active < 0 ? _tabs.length : active + 1, post);
      _notLookedAt.add(post.id);
      if (inBackground) library.markQueued(post);
    }
    _sheet = null;
    if (!inBackground) _activate(tab);
    _saveSession();
    notifyListeners();
  }

  /// Whether the post showing was put back as Larder started, rather than
  /// opened by you: it is not being read until you do something.
  bool get readingRestored => _readingRestored;
  bool _readingRestored = false;

  void _activate(Post post) {
    _reading = post;
    _readingRestored = false;
    _readingSaved = library.isSaved(post);
    _chromeHidden = false;
    if (_notLookedAt.remove(post.id)) {
      library.markOpened(post, read: _settings.behaviour.markRead == MarkRead.onOpen);
    }
  }

  /// Closes the active tab (Esc in the reader, Ctrl+W).
  void closePost() {
    final post = _reading;
    if (post != null) closeTab(post);
  }

  /// Closes [post]'s tab. If it was showing, the tab to its right shows
  /// instead (or to its left), or with no tabs left, the page under them.
  void closeTab(Post post) {
    final at = _tabs.indexWhere((open) => open.id == post.id);
    if (at < 0) return;
    _tabs.removeAt(at);
    _notLookedAt.remove(post.id);
    if (_reading?.id == post.id) {
      if (_tabs.isEmpty) {
        _reading = null;
        _chromeHidden = false;
        _arrived();
      } else {
        _activate(_tabs[math.min(at, _tabs.length - 1)]);
      }
    }
    _saveSession();
    notifyListeners();
  }

  /// Steps [by] through the page and the tabs, wrapping around (Ctrl+Tab,
  /// Ctrl+Shift+Tab). The page counts as the first.
  void stepTabs(int by) {
    if (_tabs.isEmpty) return;
    final views = <Post?>[null, ..._tabs];
    final now = views.indexWhere((view) => view?.id == _reading?.id);
    final next = views[(now + by) % views.length];
    if (next == null) {
      _reading = null;
      _chromeHidden = false;
      _arrived();
    } else {
      _activate(next);
    }
    _saveSession();
    notifyListeners();
  }

  /// Shows the page under the tabs, leaving them open.
  void showPage() {
    if (_reading == null) return;
    _reading = null;
    _chromeHidden = false;
    _arrived();
    _saveSession();
    notifyListeners();
  }

  /// Stops following [blogId], leaving its page and closing its posts' tabs
  /// first, as the posts go with it.
  void unsubscribe(int blogId) => unsubscribeAll({blogId});

  /// Stops following each of [blogIds], as [unsubscribe] does.
  void unsubscribeAll(Set<int> blogIds) {
    for (final post in [..._tabs]) {
      if (blogIds.contains(post.blogId)) closeTab(post);
    }
    if (blogIds.contains(_blogPage)) closeBlog();
    library.unsubscribeAll(blogIds);
  }

  /// Opens the tabs saved when Larder last closed, and shows the one that
  /// was showing, unless the setting says to start with none. Nothing is recorded as opened: you had opened them then.
  void restoreTabs() {
    final file = sessionFile;
    if (file == null || !_settings.behaviour.reopenTabs) return;
    final text = readTextOrNull(file);
    if (text == null) return;
    final session = TabSession.fromJsonText(text);
    _tabs
      ..clear()
      ..addAll(library.store.postsWithIds(session.open));
    final open = {for (final post in _tabs) post.id};
    _notLookedAt
      ..clear()
      ..addAll(session.notLookedAt.where(open.contains));
    final active = _tabs.where((post) => post.id == session.active).firstOrNull;
    if (active != null) {
      _activate(active);
      _readingRestored = true;
    }
    notifyListeners();
  }

  /// Saves the open tabs; [active] in place of the one showing (quitting
  /// takes the reader away first).
  Future<void> _saveSession({Post? active}) async {
    final writer = _sessionWriter;
    if (writer == null) return;
    final session = TabSession(
      open: [for (final post in _tabs) post.id],
      active: (active ?? _reading)?.id,
      notLookedAt: _notLookedAt.toList(),
    );
    try {
      await writer.write(session.toJsonText());
    } on FileSystemException catch (error) {
      debugPrint('the open tabs could not be saved: $error');
    }
  }

  /// Coming back to the window after using another: to Home, if it shows.
  void windowReturned() => _arrived();

  /// Coming back to a page: Home may take its order again, if it is old.
  void _arrived() {
    if (_page == LarderPage.home && _blogPage == null && _reading == null) {
      library.retakeHomeOrderIfOld();
    }
  }

  /// Closes the app. A post being read is left first, so it saves where you
  /// were and how long you read: closing the window skips that otherwise.
  Future<void> quit() async {
    final active = _reading;
    if (active != null) {
      // Leave the post without closing its tab, which comes back next time.
      _reading = null;
      notifyListeners();
      // The frame that takes the reader away saves its session. A window
      // that is minimized may not draw one, so not forever.
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
    }
    await _saveSession(active: active);
    await instance?.close();
    await window.close();
  }

  void hideChrome() {
    if (_chromeHidden || _reading == null || !_settings.behaviour.fadeTopBar) return;
    if (pointerOnTopBar) return;
    _chromeHidden = true;
    notifyListeners();
  }

  void showChrome() {
    if (!_chromeHidden) return;
    _chromeHidden = false;
    notifyListeners();
  }

  /// Checks every blog because you asked, even one being left alone for a
  /// while after failing.
  void checkBlogsNow() => unawaited(library.refresh(asked: true));

  /// Shows Home with the posts that have come since Larder started.
  void showNewPosts() {
    library.showNewPosts();
    show(LarderPage.home);
  }

  /// An address a `larder://subscribe` link brought, waiting for the
  /// subscribe field to look it up (it sets this back to null when it does).
  final linkedAddress = ValueNotifier<Uri?>(null);

  /// Larder was started again while running, by its launcher or a
  /// `larder://` link: the window you have comes forward.
  void launchedAgain(Launch launch) {
    handleArguments(launch.arguments);
    unawaited(window.present(activationToken: launch.activationToken));
  }

  /// Acts on what Larder was started with: a `larder://subscribe` link puts
  /// its address in the subscribe field, which looks it up. Anything else is
  /// ignored.
  void handleArguments(List<String> arguments) {
    for (final argument in arguments) {
      final address = subscribeAddress(argument);
      if (address != null) linkedAddress.value = address;
    }
  }

  /// The subscribe field in the top bar, which Ctrl+L focuses.
  final subscribeFocus = FocusNode(debugLabel: 'subscribe');

  /// What the last address given to the subscribe field came to, shown under
  /// the bar until a click elsewhere, or null.
  final subscribeNote = ValueNotifier<SubscribeNote?>(null);

  /// Puts the subscribe note away, unless it is still looking.
  void dismissSubscribeNote() {
    if (subscribeNote.value?.busy ?? false) return;
    subscribeNote.value = null;
  }

  /// Whether you are at the subscribe field, which may otherwise be folded
  /// away to leave room for tabs (see top_bar.dart).
  bool get subscribing => _subscribing;
  bool _subscribing = false;

  void _subscribeFocusChanged() {
    if (subscribeFocus.hasFocus == _subscribing) return;
    _subscribing = subscribeFocus.hasFocus;
    notifyListeners();
  }

  /// Moves the keyboard to the subscribe field (Ctrl+L), unfolding it.
  void openSubscribe() {
    _subscribing = true;
    _sheet = null;
    showChrome();
    notifyListeners();
    subscribeFocus.requestFocus();
  }

  void openSheet(Sheet sheet) {
    _sheet = sheet;
    notifyListeners();
  }

  void closeSheet() {
    if (_sheet == null) return;
    _sheet = null;
    notifyListeners();
  }

  /// Whether the post being read is saved for later.
  bool get readingSaved => _readingSaved;
  bool _readingSaved = false;

  /// Saves the post being read for later, or unsaves it (Ctrl+S).
  void toggleSaved() {
    final post = _reading;
    if (post == null) return;
    _readingSaved = !_readingSaved;
    library.setSaved(post, _readingSaved);
    notifyListeners();
  }

  /// Keys the focused widget did not handle: a command's keys run it (see
  /// commands.dart), and Esc closes the top layer that the page itself did
  /// not: the sheet, else a blog's page.
  KeyEventResult onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_sheet != null) {
        closeSheet();
      } else if (_blogPage != null) {
        closeBlog();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    final command = commandFor(commands, event);
    if (command == null) return KeyEventResult.ignored;
    command.run();
    return KeyEventResult.handled;
  }
}
