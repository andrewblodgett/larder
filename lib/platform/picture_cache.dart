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

class PictureData {
  const PictureData(this.bytes, {required this.svg});

  final Uint8List bytes;

  /// SVG is drawn by a different widget from every other format.
  final bool svg;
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
