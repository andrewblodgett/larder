/// The desktop app's parts in one place (the library, the window, which page
/// is showing) and the keys that act on them.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/larder_link.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../platform/picture_cache.dart';
import '../platform/single_instance.dart';
import '../platform/window.dart';
import 'commands.dart';
import 'library.dart';
import 'subscribe_field.dart';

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

  /// Shown once the ranker has enough to go on.
  picks('Picks'),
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
    this.instance,
  }) : _settings = settings {
    library.checkEvery = settings.checkEvery;
  }

  final Library library;
  final AppWindow window;
  final PictureCache pictures;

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
    library.checkEvery = settings.checkEvery;
    notifyListeners();
    if (frostChanged) await window.setFrost(settings.appearance.frost);
    final file = settingsFile;
    if (file != null) {
      // Written beside and moved over, so a crash never leaves half a file.
      final temporary = File('${file.path}.new');
      await temporary.writeAsString(settings.toJsonText(), flush: true);
      await temporary.rename(file.path);
    }
  }

  /// The claim to be the one Larder running, given up on quitting so the
  /// next launch starts fresh instead of finding a dead socket.
  final SingleInstance? instance;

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

  /// What is open under the top bar, or null.
  Sheet? get sheet => _sheet;
  Sheet? _sheet;

  /// Every command, with its keys: [onKey] and the palette read this.
  late final List<Command> commands = buildCommands(this);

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
    _sheet = null;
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
    _readingSaved = library.isSaved(post);
    _sheet = null;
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
    await instance?.close();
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

  /// An address a `larder://subscribe` link brought, waiting for the
  /// subscribe field to look it up (it sets this back to null when it does).
  final linkedAddress = ValueNotifier<Uri?>(null);

  /// Acts on what Larder was started with, or what a later launch handed
  /// over: a `larder://subscribe` link puts its address in the subscribe
  /// field, which looks it up, and brings the window forward. Anything else
  /// is ignored.
  void handleArguments(List<String> arguments) {
    for (final argument in arguments) {
      final address = subscribeAddress(argument);
      if (address == null) continue;
      linkedAddress.value = address;
      unawaited(window.present());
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

  /// Moves the keyboard to the subscribe field (Ctrl+L).
  void openSubscribe() {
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
