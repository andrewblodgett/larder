// Moving between pages: page tabs, a blog's page over a page, posts open in
// tabs over either, and Esc stepping back one layer at a time.

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/settings.dart';
import 'package:larder/core/store.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/platform/single_instance.dart';
import 'package:larder/ui/app_state.dart';
import 'package:larder/ui/library.dart';
import 'package:larder/ui/tab_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory pictures;
  late AppState app;
  late int blogId;

  setUp(() {
    pictures = Directory.systemTemp.createTempSync('larder_test_pictures');
    final store = Store.inMemory();
    blogId = store.addBlog(
      Uri.parse('https://alice.example/feed'),
      ParsedFeed(
        title: 'Alice',
        siteUrl: null,
        posts: [
          ParsedPost(
            guid: 'a',
            title: 'A post',
            url: Uri.parse('https://alice.example/a'),
            published: DateTime.utc(2026, 12, 1),
            html: '<p>Hello.</p>',
          ),
        ],
      ),
    );
    app = AppState(
      library: Library(store),
      window: AppWindow(),
      pictures: PictureCache(pictures.path),
    );
  });

  tearDown(() {
    app.library.dispose();
    pictures.deleteSync(recursive: true);
  });

  KeyEventResult press(LogicalKeyboardKey key) => app.onKey(
    KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.escape,
      logicalKey: key,
      timeStamp: Duration.zero,
    ),
  );

  Post thePost() => app.library.store.postsOf(blogId).single;

  test('Home is where the app starts', () {
    expect(app.page, LarderPage.home);
    expect(app.blogPage, isNull);
    expect(app.reading, isNull);
  });

  test('a blog page opens over the tab it came from, and Esc goes back to it', () {
    app.show(LarderPage.blogs);
    app.openBlog(blogId);
    expect(app.page, LarderPage.blogs);
    expect(app.blogPage, blogId);
    expect(press(LogicalKeyboardKey.escape), KeyEventResult.handled);
    expect(app.blogPage, isNull);
    expect(app.page, LarderPage.blogs);
  });

  test('closing a post opened from a blog page goes back to the blog page', () {
    app.openBlog(blogId);
    app.openPost(thePost());
    app.closePost();
    expect(app.blogPage, blogId);
  });

  test('opening a post marks it read', () {
    expect(thePost().read, isFalse);
    app.openPost(thePost());
    expect(thePost().read, isTrue);
  });

  test('choosing a tab leaves the post and the blog page', () {
    app.openBlog(blogId);
    app.openPost(thePost());
    app.show(LarderPage.home);
    expect(app.reading, isNull);
    expect(app.blogPage, isNull);
  });

  test('Esc with nothing to close is left alone', () {
    expect(press(LogicalKeyboardKey.escape), KeyEventResult.ignored);
  });

  test('a larder:// link hands its address to the subscribe field; anything else is ignored', () {
    app.handleArguments(['--some-flag', 'larder://subscribe?url=ftp%3A%2F%2Fx.example']);
    expect(app.linkedAddress.value, isNull);

    app.handleArguments(['larder://subscribe?url=https%3A%2F%2Fbob.example%2Fpost']);
    expect(app.linkedAddress.value, Uri.parse('https://bob.example/post'));
  });

  test('starting Larder again brings its window forward, with the launch as proof', () async {
    final calls = <(String, Object?)>[];
    const channel = MethodChannel('cosmic_kit/window');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    app.launchedAgain(const Launch([], activationToken: 'token-1'));
    await Future<void>.delayed(Duration.zero);
    expect(calls, [('present', 'token-1')]);
  });

  group('commands', () {
    List<String> available() => [
      for (final command in app.commands)
        if (command.isAvailable) command.title,
    ];

    test('no two commands share keys', () {
      final labels = [
        for (final command in app.commands)
          if (command.keys case final keys?) keys.label,
      ];
      expect(labels.toSet(), hasLength(labels.length));
    });

    test('the post commands are offered only while reading', () {
      expect(available(), isNot(contains('Close this post')));
      app.openPost(thePost());
      expect(available(), containsAll(['Close this post', 'Open this post in the browser']));
    });

    test('saving the post being read puts it on Continue, and again takes it off', () {
      final post = thePost();
      app.openPost(post);
      expect(app.readingSaved, isFalse);
      app.toggleSaved();
      expect(app.readingSaved, isTrue);
      expect([for (final p in app.library.saved) p.id], [post.id]);
      app.toggleSaved();
      expect(app.library.saved, isEmpty);
    });
  });

  test('changing settings applies them and saves them beside the library', () async {
    final folder = Directory.systemTemp.createTempSync('larder_settings');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/settings.json');
    final withFile = AppState(
      library: app.library,
      window: AppWindow(),
      pictures: PictureCache(pictures.path),
      settingsFile: file,
    );
    await withFile.changeSettings(
      withFile.settings.copyWith(
        appearance: withFile.appearance.copyWith(look: const LookSettings(theme: 'paper')),
        checkEvery: const Duration(hours: 1),
      ),
    );
    expect(withFile.appearance.look.theme, 'paper');
    expect(app.library.checkEvery, const Duration(hours: 1));
    expect(Settings.fromJsonText(file.readAsStringSync()).appearance.look.theme, 'paper');
    expect(withFile.dataFolder, folder.path);

    final copy = app.library.backUp('${folder.path}/backups');
    final backup = Store.open(copy);
    addTearDown(backup.close);
    expect(backup.blogs().single.title, 'Alice');
  });

  group('post tabs', () {
    late List<Post> posts;

    setUp(() {
      final bob = app.library.store.addBlog(
        Uri.parse('https://bob.example/feed'),
        ParsedFeed(
          title: 'Bob',
          siteUrl: null,
          posts: [
            for (final n in [1, 2, 3])
              ParsedPost(
                guid: 'b$n',
                title: 'Post $n',
                url: Uri.parse('https://bob.example/$n'),
                published: DateTime.utc(2026, 12, n),
                html: '<p>Number $n.</p>',
              ),
          ],
        ),
      );
      posts = app.library.store.postsOf(bob)..sort((a, b) => a.title.compareTo(b.title));
    });

    List<String> titles() => [for (final post in app.tabs) post.title];

    test('opening an open post switches to its tab instead of opening another', () {
      app.openPost(posts[0]);
      app.openPost(posts[1]);
      app.openPost(posts[0]);
      expect(titles(), ['Post 1', 'Post 2']);
      expect(app.reading?.id, posts[0].id);
    });

    test('a new tab opens just after the one showing', () {
      app.openPost(posts[0]);
      app.openPost(posts[1]);
      app.openPost(posts[0]);
      app.openPost(posts[2]);
      expect(titles(), ['Post 1', 'Post 3', 'Post 2']);
    });

    test('closing the tab showing shows its right neighbour, else its left, else the page', () {
      for (final post in posts) {
        app.openPost(post);
      }
      app.openPost(posts[1]);
      app.closePost();
      expect(app.reading?.id, posts[2].id);
      app.closePost();
      expect(app.reading?.id, posts[0].id);
      app.closePost();
      expect(app.reading, isNull);
      expect(app.page, LarderPage.home);
    });

    test('closing a tab behind leaves the one showing alone', () {
      app.openPost(posts[0]);
      app.openPost(posts[1]);
      app.closeTab(posts[0]);
      expect(app.reading?.id, posts[1].id);
      expect(titles(), ['Post 2']);
    });

    test('a page shows over the tabs without closing them', () {
      app.openPost(posts[0]);
      app.show(LarderPage.blogs);
      expect(app.reading, isNull);
      expect(titles(), ['Post 1']);
    });

    test('Ctrl+Tab steps through the page and the tabs, wrapping around', () {
      app.openPost(posts[0]);
      app.openPost(posts[1]);
      app.stepTabs(1);
      expect(app.reading, isNull);
      app.stepTabs(1);
      expect(app.reading?.id, posts[0].id);
      app.stepTabs(-1);
      expect(app.reading, isNull);
    });

    test('a tab opened behind counts as opened only once it is shown', () {
      app.openPost(posts[0], inBackground: true);
      expect(app.reading, isNull);
      expect(titles(), ['Post 1']);
      bool read() => app.library.store.postsWithIds([posts[0].id]).single.read;
      expect(read(), isFalse);
      app.openPost(posts[0]);
      expect(read(), isTrue);
    });

    test('a tab opened behind is noted as put aside; one opened in front is not', () {
      app.openPost(posts[0], inBackground: true);
      app.openPost(posts[1]);
      final history = {for (final h in app.library.store.histories()) h.postId: h};
      expect(history[posts[0].id]!.firstQueued, isNotNull);
      expect(history[posts[0].id]!.firstOpen, isNull);
      expect(history[posts[1].id]!.firstQueued, isNull);
    });

    test('the tabs are saved and come back, without counting as opened again', () async {
      final folder = Directory.systemTemp.createTempSync('larder_session');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/session.json');
      AppState withFile() => AppState(
        library: app.library,
        window: AppWindow(),
        pictures: PictureCache(pictures.path),
        sessionFile: file,
      );
      final before = withFile();
      before.openPost(posts[0]);
      before.openPost(posts[1], inBackground: true);
      await before.tabsSaved;
      final saved = TabSession.fromJsonText(file.readAsStringSync());
      expect(saved.open, [posts[0].id, posts[1].id]);
      expect(saved.active, posts[0].id);
      expect(saved.notLookedAt, [posts[1].id]);

      final after = withFile()..restoreTabs();
      expect([for (final post in after.tabs) post.id], [posts[0].id, posts[1].id]);
      expect(after.reading?.id, posts[0].id);
      expect(after.readingRestored, isTrue);
      after.openPost(posts[1]);
      expect(after.readingRestored, isFalse);
      expect(app.library.store.postsWithIds([posts[1].id]).single.read, isTrue);
      await after.tabsSaved; // before the folder goes
    });

    test('with "read means read for 10 seconds", opening alone leaves a post unread', () async {
      await app.changeSettings(
        const Settings(behaviour: Behaviour(markRead: MarkRead.afterReading)),
      );
      app.openPost(posts[0]);
      expect(app.library.store.postsWithIds([posts[0].id]).single.read, isFalse);
      app.library.markRead(posts[0]);
      expect(app.library.store.postsWithIds([posts[0].id]).single.read, isTrue);
    });

    test('the top bar fades only when set to, and not from under the pointer', () async {
      app.openPost(posts[0]);
      app.hideChrome();
      expect(app.chromeHidden, isFalse);

      await app.changeSettings(const Settings(behaviour: Behaviour(fadeTopBar: true)));
      app.pointerOnTopBar = true;
      app.hideChrome();
      expect(app.chromeHidden, isFalse);
      app.pointerOnTopBar = false;
      app.hideChrome();
      expect(app.chromeHidden, isTrue);
    });

    test('set to start with no tabs, the saved ones are left closed', () async {
      final folder = Directory.systemTemp.createTempSync('larder_session');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/session.json')
        ..writeAsStringSync(TabSession(open: [posts[0].id], active: posts[0].id).toJsonText());
      final fresh = AppState(
        library: app.library,
        window: AppWindow(),
        pictures: PictureCache(pictures.path),
        settings: const Settings(behaviour: Behaviour(reopenTabs: false)),
        sessionFile: file,
      )..restoreTabs();
      expect(fresh.tabs, isEmpty);
    });

    test("unsubscribing closes the blog's tabs, its posts going with it", () {
      app.openPost(thePost());
      app.openPost(posts[0]);
      app.unsubscribe(posts[0].blogId);
      expect([for (final post in app.tabs) post.id], [thePost().id]);
      expect(app.reading?.id, thePost().id);
    });

    test('a damaged session file means no tabs', () {
      expect(TabSession.fromJsonText('{not json').open, isEmpty);
      expect(TabSession.fromJsonText('[1, 2]').open, isEmpty);
      expect(TabSession.fromJsonText('{"open": [1, "x", 3]}').open, [1, 3]);
    });
  });
}
