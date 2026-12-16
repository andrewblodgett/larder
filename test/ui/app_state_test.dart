// Moving between pages: tabs, a blog's page over a tab, a post over either,
// and Esc stepping back one layer at a time.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/settings.dart';
import 'package:larder/core/store.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/platform/window.dart';
import 'package:larder/ui/app_state.dart';
import 'package:larder/ui/library.dart';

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

    test('the post commands are offered only while reading, Picks only once ranked', () {
      expect(available(), isNot(contains('Close this post')));
      expect(available(), isNot(contains('Picks')));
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
        appearance: withFile.appearance.copyWith(theme: 'paper'),
        checkEvery: const Duration(hours: 1),
      ),
    );
    expect(withFile.appearance.theme, 'paper');
    expect(app.library.checkEvery, const Duration(hours: 1));
    expect(Settings.fromJsonText(file.readAsStringSync()).appearance.theme, 'paper');
    expect(withFile.dataFolder, folder.path);

    final copy = app.library.backUp('${folder.path}/backups');
    final backup = Store.open(copy);
    addTearDown(backup.close);
    expect(backup.blogs().single.title, 'Alice');
  });
}
