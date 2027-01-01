// Home, as a page to click on.

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/store.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/ui/app.dart';
import 'package:larder/ui/app_state.dart';
import 'package:larder/ui/library.dart';
import 'package:larder/ui/post_row.dart';
import 'package:larder/ui/turn_down_button.dart';

void main() {
  testWidgets('thumbs down: the next post takes the place, and nothing opens', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pictures = Directory.systemTemp.createTempSync('larder_pictures');
    addTearDown(() => pictures.deleteSync(recursive: true));
    final store = Store.inMemory()
      ..addBlog(
        Uri.parse('https://a.example/feed'),
        ParsedFeed(
          title: 'A',
          siteUrl: null,
          posts: [
            for (var i = 0; i < 14; i++)
              ParsedPost(
                guid: '$i',
                title: 'Post $i',
                url: null,
                published: DateTime.now().subtract(Duration(hours: i)),
                html: '<p>Hello.</p>',
              ),
          ],
        ),
      );
    final app = AppState(
      library: Library(store),
      window: AppWindow(),
      pictures: PictureCache(pictures.path),
    );
    await tester.pumpWidget(LarderApp(app: app));
    List<String> titles() => [
      for (final row in tester.widgetList<PostRow>(find.byType(PostRow))) row.post.title,
    ];
    expect(titles(), [for (var i = 0; i < 12; i++) 'Post $i']);

    await tester.tap(find.byType(TurnDownButton).at(3));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
    expect(titles()[3], 'Post 12');
    expect(titles(), hasLength(12));
    expect(app.reading, isNull);

    await tester.pumpWidget(const SizedBox());
    app.library.dispose();
  });
}
