import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/appearance.dart';
import 'package:larder/core/settings.dart';

void main() {
  test('settings survive being saved and read back', () {
    const settings = Settings(
      appearance: Appearance(
        look: LookSettings(source: LookSource.oneTheme, theme: 'paper', glass: false),
        textFont: systemFont,
        textSize: 22,
      ),
      checkEvery: Duration(hours: 3),
    );
    final again = Settings.fromJsonText(settings.toJsonText());
    expect(again.appearance.toJson(), settings.appearance.toJson());
    expect(again.checkEvery, const Duration(hours: 3));
  });

  test('every kind of setting survives, enums by name', () {
    const settings = Settings(
      appearance: Appearance(
        look: LookSettings(
          source: LookSource.lightOrDark,
          lightTheme: 'linen',
          accent: 'teal',
          interfaceFont: 'Inter',
          interfaceSize: 17,
          density: Density.spacious,
        ),
        textFont: 'EB Garamond',
        paragraphSpacing: 1.5,
        letterSpacing: 0.01,
        headingScale: 1.3,
        justify: true,
        widePictures: true,
        dimPictures: false,
        footnotes: Footnotes.atEnd,
      ),
      lists: Lists(
        postsPerBlog: 5,
        readOnBlogs: false,
        paywalled: false,
        homeLength: 20,
        homeReachDays: 14,
        suggestions: false,
      ),
      behaviour: Behaviour(
        fadeTopBar: true,
        markRead: MarkRead.afterReading,
        linksToPosts: LinksToPosts.browser,
        reopenTabs: false,
      ),
    );
    final again = Settings.fromJsonText(settings.toJsonText());
    expect(again.appearance.toJson(), settings.appearance.toJson());
    expect(again.lists.toJson(), settings.lists.toJson());
    expect(again.behaviour.toJson(), settings.behaviour.toJson());
    expect(again.appearance.look.lightTheme, 'linen');
  });

  test('an older file, without the newer sections, gets their defaults', () {
    final old = Settings.fromJsonText(
      '{"appearance": {"theme": "paper"}, "checkEveryMinutes": 60}',
    );
    expect(old.appearance.look.theme, 'paper');
    expect(old.lists.postsPerBlog, 3);
    expect(old.behaviour.markRead, MarkRead.onOpen);
    expect(
      Settings.fromJsonText('{"behaviour": {"markRead": "someday"}}').behaviour.markRead,
      MarkRead.onOpen,
    );
  });

  test("the look from before it could be COSMIC's is kept, but COSMIC's comes first", () {
    final look = Settings.fromJsonText('''
      {"appearance": {"theme": "forest", "accent": "teal", "frost": false, "frostOpacity": 0.7,
       "interfaceFont": "Inter", "interfaceSize": 17, "density": "roomy"}}''').appearance.look;
    expect(look.source, LookSource.cosmic);
    expect(look.theme, 'forest');
    expect(look.accent, 'teal');
    expect(look.glass, isFalse);
    expect(look.glassOpacity, 0.7);
    expect(look.interfaceFont, 'Inter');
    expect(look.interfaceSize, 17);
    expect(look.density, Density.spacious);
  });

  test('the top bar stays unless set to fade since that became a choice to make', () {
    expect(const Settings().behaviour.fadeTopBar, isFalse);
    // Older files all say this: it was the default, saved with the rest.
    final old = Settings.fromJsonText('{"behaviour": {"fadeTopBar": true}}');
    expect(old.behaviour.fadeTopBar, isFalse);
  });

  test('a broken or hand-edited file falls back value by value', () {
    expect(Settings.fromJsonText('not json').checkEvery, const Settings().checkEvery);
    expect(Settings.fromJsonText('[1, 2]').appearance.look.theme, const Appearance().look.theme);
    final odd = Settings.fromJsonText('''
      {"appearance": {"theme": "neon", "textSize": 99, "lineHeight": 1.8, "frost": "yes"},
       "checkEveryMinutes": 7}''');
    expect(odd.appearance.look.theme, const Appearance().look.theme);
    expect(odd.appearance.textSize, const Appearance().textSize);
    expect(odd.appearance.lineHeight, 1.8, reason: 'the good values are kept');
    expect(odd.appearance.look.glass, isTrue);
    expect(odd.checkEvery, const Settings().checkEvery);
  });
}
