/// Where Larder keeps its files.
library;

import 'dart:io';

/// ~/.local/share/larder (or under $XDG_DATA_HOME), made if missing.
String dataFolder() {
  final env = Platform.environment;
  final base = env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share';
  final folder = Directory('$base/larder')..createSync(recursive: true);
  return folder.path;
}

/// The embedding model, installed next to the app as data/search-model
/// (tool/build_search_model.dart). It may be missing, in a build made without
/// it: Larder then ranks without looking at what posts are about.
String modelFolder() => '${File(Platform.resolvedExecutable).parent.path}/data/search-model';
