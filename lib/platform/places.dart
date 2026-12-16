/// Where Larder keeps its files, and opening links in the browser.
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

/// Opens [folder] in your file manager.
Future<void> openFolder(String folder) async {
  try {
    await Process.start('xdg-open', [folder], mode: ProcessStartMode.detached);
  } on ProcessException {
    // No xdg-open: nothing sensible to do.
  }
}

/// Opens [url] in your default browser (or, for a mailto: link, your mail app).
Future<void> openInBrowser(Uri url) async {
  if (!['http', 'https', 'mailto'].contains(url.scheme)) return;
  try {
    await Process.start('xdg-open', ['$url'], mode: ProcessStartMode.detached);
  } on ProcessException {
    // No xdg-open (not a desktop session): nothing sensible to do.
  }
}
