import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/cosmic_theme.dart';

/// An accent file as COSMIC writes it, with [base] for each color.
String component(String base) =>
    '''
(
    base: $base,
    hover: $base,
    pressed: $base,
    on: "#000000FF",
)
''';

/// A corner_radii file for COSMIC's roundness setting.
String radii(double s, double xl) =>
    '''
(
    radius_0: (0.0, 0.0, 0.0, 0.0),
    radius_xs: (4.0, 4.0, 4.0, 4.0),
    radius_s: ($s, $s, $s, $s),
    radius_m: (16.0, 16.0, 16.0, 16.0),
    radius_l: (32.0, 32.0, 32.0, 32.0),
    radius_xl: ($xl, $xl, $xl, $xl),
)
''';

void main() {
  test('dark mode reads true or false, and nothing else', () {
    expect(parseCosmicBool('true\n'), isTrue);
    expect(parseCosmicBool('false'), isFalse);
    expect(parseCosmicBool(''), isNull);
  });

  test('the accent is read in either of the ways COSMIC writes colors', () {
    expect(parseCosmicAccent(component('"#63D0DFFF"')), 0x63D0DF);
    expect(parseCosmicAccent(component('"#63d0df"')), 0x63D0DF);
    const channels =
        '(\n        red: 0.3882353,\n        green: 0.8156863,\n'
        '        blue: 0.8745098,\n        alpha: 1.0,\n    )';
    expect(parseCosmicAccent(component(channels)), 0x63D0DF);
  });

  test('an accent file Larder cannot make sense of gives no accent', () {
    expect(parseCosmicAccent('garbage'), isNull);
    expect(parseCosmicAccent(component('Some(oops)')), isNull);
  });

  test("corners follow each of COSMIC's roundness styles", () {
    final round = parseCosmicCornerRadii(radii(8, 160))!;
    expect((round.window, round.button), (12.0, 160.0));
    final slightly = parseCosmicCornerRadii(radii(8, 8))!;
    expect((slightly.window, slightly.button), (12.0, 8.0));
    final square = parseCosmicCornerRadii(radii(2, 2))!;
    expect((square.window, square.button), (2.0, 2.0));
  });

  test('radii written with square brackets read the same', () {
    const text = '(radius_s: [8.0, 8.0, 8.0, 8.0], radius_xl: [160.0, 160.0, 160.0, 160.0])';
    expect(parseCosmicCornerRadii(text), const CornerRadii(small: 8, extraLarge: 160));
  });
}
