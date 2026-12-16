/// A small file that is always replaced whole: written beside and moved over,
/// so a crash never leaves half of it, and one write at a time, so two quick
/// changes cannot trip over the same file beside it.
library;

import 'dart:io';

/// [file]'s text, or null if it is missing or cannot be read as UTF-8 text
/// (a disk error, or something other than Larder wrote it).
String? readTextOrNull(File file) {
  try {
    return file.readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

class WholeFile {
  WholeFile(this.file);

  final File file;

  Future<void> _writing = Future.value();

  /// Replaces the file's text with [text], after any write still going.
  /// Writes finish in the order they were asked for.
  /// A write that fails throws to its caller but does not stop later ones.
  Future<void> write(String text) {
    final done = _writing.then((_) async {
      final beside = File('${file.path}.new');
      await beside.writeAsString(text, flush: true);
      await beside.rename(file.path);
    });
    _writing = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// Done once every write asked for so far is.
  Future<void> get settled => _writing;
}
