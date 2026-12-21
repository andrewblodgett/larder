/// Larder: a calm feed reader for the blogs you follow.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';

import 'core/settings.dart';
import 'core/store.dart';
import 'platform/desktop_theme.dart';
import 'platform/picture_cache.dart';
import 'platform/places.dart';
import 'platform/single_instance.dart';
import 'platform/whole_file.dart';
import 'platform/window.dart';
import 'ui/app.dart';
import 'ui/app_state.dart';
import 'ui/library.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  // A Larder already running takes the arguments (a larder:// link) instead.
  // Ones that arrive before this Larder is ready wait until it is.
  AppState? app;
  final early = <String>[];
  final instance = await SingleInstance.claim(
    socketPath(dataFolder()),
    arguments,
    onArguments: (later) => app == null ? early.addAll(later) : app.handleArguments(later),
  );
  if (instance == null) exit(0);
  final store = Store.open('${dataFolder()}/larder.db');
  final settingsFile = File('${dataFolder()}/settings.json');
  final ready = AppState(
    library: Library(store, modelFolder: modelFolder()),
    window: AppWindow(),
    pictures: PictureCache.standard(),
    desktop: DesktopThemeWatcher.standard(),
    instance: instance,
    settings: switch (readTextOrNull(settingsFile)) {
      final String text => Settings.fromJsonText(text),
      null => const Settings(),
    },
    settingsFile: settingsFile,
    sessionFile: File('${dataFolder()}/session.json'),
  )..restoreTabs();
  ready.window.onCloseRequested = ready.quit;
  runApp(LarderApp(app: ready));
  await ready.start();
  ready.handleArguments([...arguments, ...early]);
  app = ready;
}
