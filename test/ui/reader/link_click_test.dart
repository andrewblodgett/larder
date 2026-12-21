// Links in a post sit inside a SelectableRegion, where text selection takes a
// press over once the mouse moves 2 pixels. A link clicked with a slight
// wobble used to do nothing. And the reader rebuilds whenever anything
// changes, which replaced a link's recognizer while it was being clicked.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/appearance.dart';
import 'package:larder/core/document.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/ui/look.dart';
import 'package:larder/ui/reader/inlines.dart';
import 'package:larder/ui/reader/scope.dart';
import 'package:larder/ui/widgets.dart';

void main() {
  /// Post-like text with [link] in it, selectable as in the reader.
  Future<void> pumpSelectable(WidgetTester tester, Widget content) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => SelectableRegion(
              selectionControls: emptyTextSelectionControls,
              child: Center(child: content),
            ),
          ),
        ],
      ),
    ),
  );

  /// Presses at [at], moves [drift] pixels right, and lets go.
  Future<void> click(
    WidgetTester tester,
    Offset at, {
    required double drift,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final pointer = await tester.startGesture(at, kind: kind);
    await tester.pump(const Duration(milliseconds: 30));
    await pointer.moveBy(Offset(drift, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await pointer.up();
    await tester.pumpAndSettle();
  }

  group('a link in selectable text', () {
    late int taps;
    late ClickRecognizer recognizer;

    setUp(() {
      taps = 0;
      recognizer = ClickRecognizer()..onTap = () => taps++;
    });
    tearDown(() => recognizer.dispose());

    Future<Offset> pumpLink(WidgetTester tester) async {
      await pumpSelectable(
        tester,
        Text.rich(
          TextSpan(
            text: 'Before ',
            children: [TextSpan(text: 'the link text', recognizer: recognizer)],
          ),
        ),
      );
      return tester.getCenter(find.byType(Text)) + const Offset(30, 0);
    }

    for (final drift in [0.0, 4.0, 12.0]) {
      testWidgets('follows a click that moves $drift px', (tester) async {
        await click(tester, await pumpLink(tester), drift: drift);
        expect(taps, 1);
      });
    }

    testWidgets('leaves a drag alone, so text can still be selected', (tester) async {
      await click(tester, await pumpLink(tester), drift: 40);
      expect(taps, 0);
    });

    testWidgets('follows a touch with a little movement, as before', (tester) async {
      await click(tester, await pumpLink(tester), drift: 4, kind: PointerDeviceKind.touch);
      expect(taps, 1);
    });
  });

  testWidgets('a Clickable (a linked picture) follows a wobbly click too', (tester) async {
    var taps = 0;
    await pumpSelectable(
      tester,
      Clickable(
        onTap: () => taps++,
        builder: (context, hovered, focused) => const SizedBox(width: 200, height: 100),
      ),
    );
    await click(tester, tester.getCenter(find.byType(SizedBox)), drift: 6);
    expect(taps, 1);
  });

  testWidgets('a link in a post still follows a click when the page rebuilds mid-press', (
    tester,
  ) async {
    final followed = <Uri>[];
    final rebuild = ValueNotifier(0);
    addTearDown(rebuild.dispose);
    final folder = Directory.systemTemp.createTempSync('larder_pictures');
    addTearDown(() => folder.deleteSync(recursive: true));
    final pictures = PictureCache(folder.path);
    addTearDown(pictures.close);
    final link = Link(Uri.parse('https://elsewhere.example/'));
    await pumpSelectable(
      tester,
      LookScope(
        look: Look(const Appearance()),
        child: ValueListenableBuilder<int>(
          valueListenable: rebuild,
          // Each value makes the scope anew, as the reader's every build does.
          builder: (context, _, _) => ReaderScope(
            document: const Document(blocks: [], footnotes: {}, anchors: {}),
            body: const TextStyle(fontSize: 18),
            pictures: pictures,
            onLink: (link) => followed.add(link.url),
            onHoverLink: (_) {},
            onFootnote: (_, _, {required pin}) {},
            onLeaveFootnote: () {},
            onPicture: (_) {},
            child: RichInlines([
              const TextRun('Read '),
              TextRun('this other post', link: link),
            ], style: const TextStyle(fontSize: 18)),
          ),
        ),
      ),
    );
    final at = tester.getCenter(find.byType(RichInlines)) + const Offset(40, 0);
    final mouse = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await tester.pump();
    rebuild.value++; // the reader redraws while the button is down
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(followed, [link.url]);
  });
}
