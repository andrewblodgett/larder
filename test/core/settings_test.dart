import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/appearance.dart';
import 'package:larder/core/settings.dart';

void main() {
  test('settings survive being saved and read back', () {
    const settings = Settings(
      appearance: Appearance(theme: 'paper', textFont: systemFont, textSize: 22, frost: false),
      checkEvery: Duration(hours: 3),
    );
    final again = Settings.fromJsonText(settings.toJsonText());
    expect(again.appearance.toJson(), settings.appearance.toJson());
    expect(again.checkEvery, const Duration(hours: 3));
  });

  test('a broken or hand-edited file falls back value by value', () {
    expect(Settings.fromJsonText('not json').checkEvery, const Settings().checkEvery);
    expect(Settings.fromJsonText('[1, 2]').appearance.theme, const Appearance().theme);
    final odd = Settings.fromJsonText('''
      {"appearance": {"theme": "neon", "textSize": 99, "lineHeight": 1.8, "frost": "yes"},
       "checkEveryMinutes": 7}''');
    expect(odd.appearance.theme, const Appearance().theme);
    expect(odd.appearance.textSize, const Appearance().textSize);
    expect(odd.appearance.lineHeight, 1.8, reason: 'the good values are kept');
    expect(odd.appearance.frost, isTrue);
    expect(odd.checkEvery, const Settings().checkEvery);
  });
}
