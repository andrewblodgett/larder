import 'dart:convert';
import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/settings.dart';
import 'package:larder/core/store.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/ui/app.dart';
import 'package:larder/ui/app_state.dart';
import 'package:larder/ui/home_page.dart';
import 'package:larder/ui/library.dart';
import 'package:larder/ui/tab_strip.dart';

void main() {
  late Store store;
  late AppState app;
  late List<Post> posts;
  final mouse = TestPointer(1, PointerDeviceKind.mouse);

  /// Shows Larder in a window [width] wide, with [count] long posts to open.
  Future<void> show(
    WidgetTester tester, {
    double width = 1200,
    int count = 3,
    Settings settings = const Settings(),
  }) async {
    tester.view
      ..physicalSize = Size(width, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pictures = Directory.systemTemp.createTempSync('larder_pictures');
    addTearDown(() => pictures.deleteSync(recursive: true));
    store = Store.inMemory();
    final blog = store.addBlog(
      Uri.parse('https://a.example/feed'),
      ParsedFeed(
        title: 'A',
        siteUrl: null,
        posts: [
          for (var i = 0; i < count; i++)
            ParsedPost(
              guid: '$i',
              title: 'Post $i',
              url: null,
              published: DateTime.now().subtract(Duration(hours: i)),
              html: '<p>${'word ' * 300}</p>' * 20,
            ),
        ],
      ),
    );
    posts = store.postsOf(blog);
    app = AppState(
      library: Library(store),
      window: AppWindow(),
      pictures: PictureCache(pictures.path),
      settings: settings,
    );
    await tester.pumpWidget(LarderApp(app: app));
  }

  /// Loads Larder's own fonts: the test font is so wide that the pages' names
  /// alone would fill a narrow window.
  Future<void> loadFonts(WidgetTester tester) => tester.runAsync(() async {
    final families = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in families.cast<Map<String, Object?>>()) {
      final loader = FontLoader(family['family']! as String);
      for (final font in (family['fonts']! as List).cast<Map<String, Object?>>()) {
        loader.addFont(rootBundle.load(font['asset']! as String));
      }
      await loader.load();
    }
  });

  /// Waits for the post to be read on its isolate and drawn.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  }

  Future<void> scroll(WidgetTester tester, double by) async {
    await tester.sendEventToBinding(mouse.hover(const Offset(300, 400)));
    await tester.sendEventToBinding(mouse.scroll(Offset(0, by)));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    app.library.dispose();
  }

  Finder tabs() => find.descendant(of: find.byType(TabStrip), matching: find.byType(Text));
  Finder closers() => find.descendant(
    of: find.byType(TabStrip),
    matching: find.byWidgetPredicate(
      (widget) => widget is CosmicIconView && widget.icon == CosmicIcon.close,
    ),
  );

  testWidgets('partway down a post, the tabs are there to switch and to close', (tester) async {
    await show(tester);
    app
      ..openPost(posts[0])
      ..openPost(posts[1], inBackground: true);
    await settle(tester);
    await scroll(tester, 900);
    expect(app.chromeHidden, isFalse);

    await tester.tap(find.descendant(of: find.byType(TabStrip), matching: find.text('Post 1')));
    await settle(tester);
    expect(app.reading!.id, posts[1].id);

    await scroll(tester, 900);
    await tester.tap(closers().last);
    await settle(tester);
    expect([for (final post in app.tabs) post.id], [posts[0].id]);
    await close(tester);
  });

  for (final width in [520.0, 800.0, 1200.0]) {
    testWidgets('with many tabs in a window $width wide, the one showing keeps its ×', (
      tester,
    ) async {
      await loadFonts(tester);
      await show(tester, width: width, count: 9);
      for (final post in posts) {
        app.openPost(post);
      }
      await settle(tester);
      // Anything overflowing the bar would fail the test by itself.
      final strip = tester.getRect(find.byType(TabStrip));
      final showing = closers().at(app.tabs.indexWhere((post) => post.id == app.reading!.id));
      final cross = tester.getRect(showing);
      expect(cross.left, greaterThanOrEqualTo(strip.left));
      expect(cross.right, lessThanOrEqualTo(strip.right));
      expect(tabs(), findsNWidgets(9));
      await close(tester);
    });
  }

  testWidgets('set to fade, the bar goes as you read on and returns as you scroll up', (
    tester,
  ) async {
    await show(tester, settings: const Settings(behaviour: Behaviour(fadeTopBar: true)));
    app.openPost(posts[0]);
    await settle(tester);
    await scroll(tester, 900);
    expect(app.chromeHidden, isTrue);
    await scroll(tester, -100);
    expect(app.chromeHidden, isFalse);
    await close(tester);
  });

  testWidgets('the subscribe field folds away for tabs, and Subscribe unfolds it', (tester) async {
    await show(tester);
    expect(find.byType(EditableText), findsOneWidget);
    app.openPost(posts[0]);
    await settle(tester);
    expect(find.byType(EditableText), findsNothing);
    app.openSubscribe();
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsOneWidget);
    expect(app.subscribeFocus.hasFocus, isTrue);
    await close(tester);
  });

  group('Home', () {
    int seen() => store.histories().where((post) => post.impressions.isNotEmpty).length;

    testWidgets('a row counts as seen after a moment in view, once you are there', (tester) async {
      await show(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      expect(seen(), 0, reason: 'nobody has touched the window');

      await tester.sendEventToBinding(mouse.hover(const Offset(300, 400)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(seen(), 0, reason: 'only half a second');
      await tester.pump(const Duration(milliseconds: 600));
      expect(seen(), 3);
      await close(tester);
    });

    testWidgets('posts that come while you are there wait for a click', (tester) async {
      await show(tester);
      await tester.pumpAndSettle();
      await tester.sendEventToBinding(mouse.hover(const Offset(300, 400)));
      final late = ParsedPost(
        guid: 'late',
        title: 'Late post',
        url: null,
        published: DateTime.now(),
        html: '<p>Hello.</p>',
      );
      store.savePosts(posts.first.blogId, [late]);
      // The check of the blogs as Larder starts, which finds nobody home.
      await tester.runAsync(() async {
        app.start();
        while (app.library.refreshing || !app.library.newPostsWaiting) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pump();
      expect(find.text('Late post'), findsNothing);
      await tester.tap(find.text('Show new posts'));
      await tester.pump();
      expect(find.text('Late post'), findsOneWidget);
      expect(find.text('Show new posts'), findsNothing);
      await close(tester);
    });

    testWidgets('Home says where it ends, and the way to every other post', (tester) async {
      await show(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining("That's all for today"), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(HomePage), matching: find.text('Blogs')));
      await tester.pump();
      expect(app.page, LarderPage.blogs);
      await close(tester);
    });

    testWidgets('leaving within the moment, nothing was seen', (tester) async {
      await show(tester);
      await tester.pumpAndSettle();
      await tester.sendEventToBinding(mouse.hover(const Offset(300, 400)));
      await tester.pump(const Duration(milliseconds: 500));
      app.show(LarderPage.blogs);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(seen(), 0);
      await close(tester);
    });
  });
}
