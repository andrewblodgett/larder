import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/cosmic_theme.dart';
import 'package:larder/platform/desktop_theme.dart';

void main() {
  late Directory root;
  late String config, system;

  void put(String base, String id, int version, String key, String text) {
    File('$base/cosmic/$id/v$version/$key')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('larder_desktop');
    config = '${root.path}/config';
    system = '${root.path}/share';
  });

  tearDown(() => root.deleteSync(recursive: true));

  DesktopThemeWatcher watcher() => DesktopThemeWatcher(configHome: config, dataDirs: [system]);

  test('without COSMIC, nothing is known', () {
    expect(watcher().theme, DesktopTheme.unknown);
  });

  test("the user's settings win over the system's, from the newest version", () {
    put(system, 'com.system76.CosmicTheme.Mode', 1, 'is_dark', 'true');
    put(system, 'com.system76.CosmicTheme.Light', 1, 'accent', '(base: "#111111FF")');
    put(
      system,
      'com.system76.CosmicTheme.Light',
      1,
      'corner_radii',
      '(radius_s: (8.0), radius_xl: (160.0))',
    );
    put(config, 'com.system76.CosmicTheme.Mode', 1, 'is_dark', 'false');
    put(config, 'com.system76.CosmicTheme.Light', 1, 'accent', '(base: "#222222FF")');
    put(config, 'com.system76.CosmicTheme.Light', 2, 'accent', '(base: "#333333FF")');

    final theme = watcher().theme;
    expect(theme.dark, isFalse);
    expect(theme.accent, 0x333333);
    // Never changed by the user: the system's default.
    expect(theme.cornerRadii, const CornerRadii(small: 8, extraLarge: 160));
  });

  test('a change in COSMIC is noticed', () async {
    put(config, 'com.system76.CosmicTheme.Mode', 1, 'is_dark', 'true');
    put(config, 'com.system76.CosmicTheme.Dark', 1, 'accent', '(base: "#111111FF")');
    final desktop = watcher()..watch();
    addTearDown(desktop.dispose);
    expect(desktop.theme.accent, 0x111111);

    final changed = Completer<void>();
    desktop.addListener(() {
      if (!changed.isCompleted) changed.complete();
    });
    put(config, 'com.system76.CosmicTheme.Dark', 1, 'accent', '(base: "#444444FF")');
    await changed.future.timeout(const Duration(seconds: 5));
    expect(desktop.theme.accent, 0x444444);
  });

  test('a setting changed for the first time, making its folder, is noticed', () async {
    Directory('$config/cosmic').createSync(recursive: true);
    final desktop = watcher()..watch();
    addTearDown(desktop.dispose);
    expect(desktop.theme.dark, isNull);

    final changed = Completer<void>();
    desktop.addListener(() {
      if (desktop.theme.dark == false && !changed.isCompleted) changed.complete();
    });
    put(config, 'com.system76.CosmicTheme.Mode', 1, 'is_dark', 'false');
    await changed.future.timeout(const Duration(seconds: 5));
  });
}
