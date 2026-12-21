/// Fetching the pictures in posts, and keeping them on disk so a post you
/// come back to shows its pictures at once, even offline.
///
/// Pictures load in reading order, a few at a time, rather than all at once:
/// the first ones you will see arrive first.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;

import '../core/fetch.dart' show maxBytes, requestTimeout, userAgent;

/// How many pictures download at once.
const _parallel = 4;

/// How much the cache may hold, in bytes. Past that, [PictureCache.prune]
/// removes the pictures shown longest ago.
const cacheLimit = 500 * 1024 * 1024;

/// How old a half-written download must be before pruning removes it: a
/// younger one may still be arriving.
const _abandoned = Duration(hours: 1);

class PictureData {
  PictureData(this.bytes, {required this.svg}) : seeThrough = svg || _hasAlpha(bytes);

  final Uint8List bytes;

  /// SVG is drawn by a different widget from every other format.
  final bool svg;

  /// Whether parts of it may be see-through: an SVG, or a PNG, GIF or WebP
  /// that says it has transparency. Such a picture was usually drawn for a
  /// white page (a diagram, or a formula in black), and on a dark theme needs
  /// a light ground under it to be seen.
  final bool seeThrough;
}

/// Whether a PNG, GIF or WebP's header says it has transparency, read from
/// the header alone, without decoding the picture.
bool _hasAlpha(Uint8List bytes) {
  bool startsWith(List<int> signature, [int at = 0]) =>
      bytes.length >= at + signature.length &&
      [for (var i = 0; i < signature.length; i++) bytes[at + i] == signature[i]]
          .every((same) => same);
  String ascii(int at, int length) =>
      bytes.length >= at + length ? String.fromCharCodes(bytes.sublist(at, at + length)) : '';

  if (startsWith(const [0x89, 0x50, 0x4E, 0x47])) {
    // The color type: 4 is grey with alpha, 6 is color with alpha. Others
    // may still have a transparent color, in a tRNS chunk before the data.
    if (bytes.length > 25 && (bytes[25] == 4 || bytes[25] == 6)) return true;
    var at = 8;
    while (at + 8 <= bytes.length) {
      final length = ByteData.sublistView(bytes, at, at + 4).getUint32(0);
      final type = ascii(at + 4, 4);
      if (type == 'tRNS') return true;
      if (type == 'IDAT' || type == 'IEND') return false;
      at += 12 + length;
    }
    return false;
  }
  if (ascii(0, 3) == 'GIF') {
    // A graphic control extension with its transparency flag set, which
    // comes before the first frame (so near the start).
    final end = bytes.length < 65536 ? bytes.length : 65536;
    for (var i = 0; i + 3 < end; i++) {
      if (bytes[i] == 0x21 && bytes[i + 1] == 0xF9 && bytes[i + 2] == 0x04) {
        if (bytes[i + 3] & 1 == 1) return true;
      }
    }
    return false;
  }
  if (ascii(0, 4) == 'RIFF' && ascii(8, 4) == 'WEBP') {
    final chunk = ascii(12, 4);
    if (chunk == 'VP8X') return bytes.length > 20 && bytes[20] & 0x10 != 0;
    if (chunk == 'VP8L') {
      return bytes.length > 24 &&
          ByteData.sublistView(bytes, 21, 25).getUint32(0, Endian.little) & (1 << 28) != 0;
    }
  }
  return false;
}

class PictureError implements Exception {
  const PictureError(this.message);
  final String message;

  @override
  String toString() => message;
}

class PictureCache {
  PictureCache(this.folder) {
    Directory(folder).createSync(recursive: true);
  }

  /// ~/.cache/larder/pictures (or under $XDG_CACHE_HOME).
  factory PictureCache.standard() {
    final env = Platform.environment;
    final base = env['XDG_CACHE_HOME'] ?? '${env['HOME']}/.cache';
    return PictureCache('$base/larder/pictures');
  }

  final String folder;
  final _client = HttpClient()
    ..userAgent = userAgent
    ..connectionTimeout = const Duration(seconds: 10);

  final _loading = <Uri, Future<PictureData>>{};
  final _waiting = Queue<Completer<void>>();
  int _running = 0;

  Future<PictureData> load(Uri url) => _loading.putIfAbsent(url, () async {
    try {
      return await _load(url);
    } finally {
      // Kept only while loading: once on disk, it is quick to read again.
      // A block body, so the removed future (perhaps failed) is not returned
      // into the delayed one and reported a second time as unhandled.
      unawaited(
        Future<void>.delayed(Duration.zero, () {
          _loading.remove(url);
        }),
      );
    }
  });

  Future<PictureData> _load(Uri url) async {
    final file = File('$folder/${sha1.convert(utf8.encode('$url'))}');
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      unawaited(_markShown(file));
      return PictureData(bytes, svg: _isSvg(bytes));
    }
    await _turn();
    try {
      final bytes = await _download(url).timeout(requestTimeout * 2);
      // Written beside, then renamed, so a half-written file is never read.
      final temp = File('${file.path}.part');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
      return PictureData(bytes, svg: _isSvg(bytes));
    } on TimeoutException {
      throw const PictureError('timed out');
    } on SocketException {
      throw const PictureError('could not connect');
    } on HttpException catch (error) {
      throw PictureError(error.message);
    } on TlsException {
      throw const PictureError('could not connect securely');
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }

  /// Waits until fewer than [_parallel] downloads are running.
  Future<void> _turn() async {
    if (_running >= _parallel) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running++;
  }

  Future<Uint8List> _download(Uri url) async {
    if (url.scheme != 'http' && url.scheme != 'https') {
      throw PictureError('cannot load ${url.scheme} pictures');
    }
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'image/webp,image/png,image/svg+xml,image/*;q=0.8',
    );
    final response = await request.close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw PictureError('the server answered ${response.statusCode}');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > maxBytes) throw const PictureError('too large');
    }
    return builder.takeBytes();
  }

  /// A picture's file was last changed when it was last shown, so pruning
  /// can tell the ones you still look at from the ones you never will again.
  Future<void> _markShown(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } on FileSystemException {
      // Pruning may then take it a little early: it is downloaded again.
    }
  }

  /// Removes the pictures shown longest ago until the cache holds at most
  /// [limit] bytes, and any download abandoned halfway. Run once at startup.
  Future<void> prune({int limit = cacheLimit, DateTime? now}) async {
    final abandonedBefore = (now ?? DateTime.now()).subtract(_abandoned);
    final kept = <(File, FileStat)>[];
    try {
      await for (final entry in Directory(folder).list()) {
        if (entry is! File) continue;
        final stat = await entry.stat();
        if (!entry.path.endsWith('.part')) {
          kept.add((entry, stat));
        } else if (stat.modified.isBefore(abandonedBefore)) {
          await _delete(entry);
        }
      }
    } on FileSystemException {
      return; // the folder went away: nothing to prune
    }
    var total = kept.fold(0, (sum, file) => sum + file.$2.size);
    kept.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (file, stat) in kept) {
      if (total <= limit) break;
      if (await _delete(file)) total -= stat.size;
    }
  }

  Future<bool> _delete(File file) async {
    try {
      await file.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  void close() => _client.close(force: true);
}

/// Whether [bytes] are SVG: XML whose first element is `<svg>`, after any
/// prolog, comments or doctype.
bool _isSvg(Uint8List bytes) {
  final head = latin1.decode(bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes);
  return RegExp(
    r'^\s*(<\?xml[^>]*>\s*)?(<!--.*?-->\s*|<!DOCTYPE[^>]*>\s*)*<svg',
    dotAll: true,
  ).hasMatch(head);
}
