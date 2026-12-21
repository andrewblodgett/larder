// A picture shown full-window must always have a way back: a click anywhere,
// even one that wobbles (the zooming underneath takes part in gestures and
// used to win those), or the Close link. A drag still moves the picture.

import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/appearance.dart';
import 'package:larder/core/document.dart';
import 'package:larder/platform/picture_cache.dart';
import 'package:larder/ui/look.dart';
import 'package:larder/ui/reader/picture.dart';

void main() {
  late int closed;

  Future<void> show(WidgetTester tester) async {
    closed = 0;
    final svg = Uint8List.fromList(
      '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>'.codeUnits,
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LookScope(
          look: Look(const Appearance()),
          child: FullPicture(
            picture: Picture(url: Uri.parse('https://blog.example/a.svg')),
            data: PictureData(svg, svg: true),
            onClose: () => closed++,
          ),
        ),
      ),
    );
  }

  Future<void> press(WidgetTester tester, Offset at, double drift) async {
    final pointer = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 30));
    await pointer.moveBy(Offset(drift, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await pointer.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a click closes it, even one that wobbles', (tester) async {
    await show(tester);
    await press(tester, const Offset(200, 300), 0);
    expect(closed, 1);
    await press(tester, const Offset(200, 300), 5);
    expect(closed, 2);
  });

  testWidgets('a drag does not close it', (tester) async {
    await show(tester);
    await press(tester, const Offset(200, 300), 60);
    expect(closed, 0);
  });

  testWidgets('Close closes it', (tester) async {
    await show(tester);
    await tester.tap(find.text('Close (Esc)'));
    await tester.pumpAndSettle();
    expect(closed, 1, reason: 'once, not again by the click under it');
  });
}
