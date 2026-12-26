/// Opening links and folders in the desktop's own apps for them.
library;

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';

/// Opens [folder] in your file manager.
Future<void> openFolder(String folder) => _open(Uri.directory(folder));

/// Opens [url] in your default browser (or, for a mailto: link, your mail app).
Future<void> openInBrowser(Uri url) async {
  if (!['http', 'https', 'mailto'].contains(url.scheme)) return;
  await _open(url);
}

/// Asks the runner first, since only it can bring the browser to the front
/// (see AppWindow.openUri). xdg-open is the fallback: it opens the page, but
/// on Wayland the browser may stay behind Larder.
Future<void> _open(Uri uri) async {
  if (await AppWindow.openUri('$uri')) return;
  try {
    await Process.start('xdg-open', ['$uri'], mode: ProcessStartMode.detached);
  } on ProcessException {
    // No xdg-open (not a desktop session): nothing sensible to do.
  }
}
