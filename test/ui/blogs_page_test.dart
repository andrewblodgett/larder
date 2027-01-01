import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/linked_sites.dart';
import 'package:larder/core/store.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/ui/app.dart';
import 'package:larder/ui/app_state.dart';
import 'package:larder/ui/library.dart';

void main() {
  late AppState app;

  /// Shows Blogs with one blog, a post of which links to two others found.
  Future<void> show(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pictures = Directory.systemTemp.createTempSync('larder_pictures');
    addTearDown(() => pictures.deleteSync(recursive: true));
    final store = Store.inMemory();
    final alice = store.addBlog(
      Uri.parse('https://alice.example/feed'),
      ParsedFeed(
        title: 'Alice',
        siteUrl: null,
        posts: [
          ParsedPost(
            guid: 'a',
            title: 'An essay',
            url: null,
            published: DateTime.now(),
            html: '<a href="https://bob.example/">Bob</a> <a href="https://carol.example/">C</a>',
          ),
        ],
      ),
    );
    final essay = store.postsOf(alice).single.id;
    store.saveSiteLinks(linkedSites(store.likedPosts({essay: 0.8}), followed: const {}));
    for (final (name, expected) in [('Bob', 0.8), ('Carol', 0.6)]) {
      final site = '${name.toLowerCase()}.example';
      store.saveSite(
        site,
        SiteOutcome.found,
        at: DateTime.now(),
        found: SuggestedBlog(
          site: site,
          // Nothing answers on this port, so subscribing fails at once.
          feedUrl: Uri.parse('http://localhost:1/$site'),
          siteUrl: Uri.parse('https://$site/'),
          title: name,
          expected: expected,
          postsPerWeek: 1,
          bestPost: '$name’s best post',
        ),
      );
    }
    app = AppState(
      library: Library(store),
      window: AppWindow(),
      pictures: PictureCache(pictures.path),
    );
    await tester.pumpWidget(LarderApp(app: app));
    app.show(LarderPage.blogs);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    app.library.dispose();
  }

  testWidgets('a line on Blogs opens to suggestions and why; one turned down goes', (tester) async {
    await show(tester);
    expect(find.textContaining('Linked from'), findsNothing);
    await tester.tap(find.text('2 blogs you might like'));
    await tester.pumpAndSettle();
    expect(find.text('Linked from “An essay” on Alice.'), findsNWidgets(2));
    expect(find.text('You may like its “Bob’s best post”.'), findsOneWidget);
    await tester.tap(find.text('Not for me').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Bob’s best post'), findsNothing);
    expect(find.textContaining('Carol’s best post'), findsOneWidget);
    await tester.tap(find.text('Hide suggestions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Carol’s best post'), findsNothing);
    expect(find.text('A blog you might like'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a suggestion that cannot be subscribed to says so, and stays', (tester) async {
    await show(tester);
    await tester.tap(find.text('2 blogs you might like'));
    await tester.pumpAndSettle();
    final subscribe = find.widgetWithText(Button, 'Subscribe');
    await tester.runAsync(() async {
      await tester.tap(subscribe.last);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('localhost'), findsOneWidget);
    expect(subscribe, findsWidgets);
    await close(tester);
  });
}
