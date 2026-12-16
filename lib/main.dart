/// Larder: a calm feed reader for the blogs you follow.
library;

import 'package:flutter/widgets.dart';

import 'core/store.dart';
import 'platform/picture_cache.dart';
import 'platform/places.dart';
import 'platform/window.dart';
import 'ui/app.dart';
import 'ui/app_state.dart';
import 'ui/library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store.open('${dataFolder()}/larder.db');
  final app = AppState(
    library: Library(store, modelFolder: modelFolder()),
    window: AppWindow(),
    pictures: PictureCache.standard(),
  );
  app.window.onCloseRequested = app.quit;
  runApp(LarderApp(app: app));
  await app.start();
}
