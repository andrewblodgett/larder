// Moving between pages: tabs, a blog's page over a tab, a post over either,
// and Esc stepping back one layer at a time.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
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
}
