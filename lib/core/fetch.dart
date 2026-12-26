/// Getting pages and feeds over HTTP, politely.
///
/// Every request is a conditional GET when we have seen the URL before: the
/// server answers 304 Not Modified with no body if nothing changed, which is
/// most of the time. Responses are capped in size and time, so one broken
/// server cannot hold up a refresh.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const userAgent = 'Larder/0.1 (personal feed reader; +https://github.com/andrewblodgett/larder)';

/// Nothing a blog serves should be bigger than this.
const maxBytes = 15 * 1024 * 1024;

const requestTimeout = Duration(seconds: 20);

class FetchResult {
  const FetchResult({
    required this.status,
    required this.url,
    this.body = '',
    this.etag,
    this.lastModified,
    this.contentType,
    this.movedPermanently = false,
  });

  final int status;

  /// Where the response came from, after redirects.
  final Uri url;
  final String body;
  final String? etag;
  final String? lastModified;
  final String? contentType;

  /// Whether every redirect on the way to [url] was permanent (301 or 308), so
  /// the old address should be forgotten. A temporary redirect is not followed
  /// for good.
  final bool movedPermanently;

  bool get notModified => status == HttpStatus.notModified;
  bool get ok => status >= 200 && status < 300;
}

class FetchError implements Exception {
  const FetchError(this.message, {this.unreachable = false});

  final String message;

  /// Whether no connection was made at all, which may be this computer being
  /// offline rather than anything wrong with the blog.
  final bool unreachable;

  @override
  String toString() => message;
}

/// Fetches text over HTTP. One instance is shared by the whole app.
class Fetcher {
  Fetcher({HttpClient? client})
    : _client = client ?? HttpClient()
        ..userAgent = userAgent
        ..connectionTimeout = const Duration(seconds: 10)
        ..autoUncompress = true;

  final HttpClient _client;

  /// GETs [url]. With [etag] or [lastModified] from an earlier response, a
  /// server that has nothing new answers 304 with no body.
  Future<FetchResult> get(Uri url, {String? etag, String? lastModified}) async {
    try {
      return await _get(url, etag: etag, lastModified: lastModified).timeout(requestTimeout);
    } on TimeoutException {
      throw const FetchError('timed out');
    } on SocketException catch (error) {
      throw FetchError(
        'could not connect (${error.osError?.message ?? error.message})',
        unreachable: true,
      );
    } on HandshakeException {
      throw const FetchError('secure connection failed');
    } on HttpException catch (error) {
      throw FetchError(error.message);
    }
  }

  Future<FetchResult> _get(Uri url, {String? etag, String? lastModified}) async {
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/rss+xml, application/atom+xml, application/xml;q=0.9, text/html;q=0.8, */*;q=0.5',
    );
    if (etag != null) request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
    if (lastModified != null) request.headers.set(HttpHeaders.ifModifiedSinceHeader, lastModified);
    final response = await request.close();
    var finalUrl = url;
    for (final hop in response.redirects) {
      finalUrl = finalUrl.resolveUri(hop.location);
    }
    final permanent =
        response.redirects.isNotEmpty &&
        response.redirects.every((hop) => hop.statusCode == 301 || hop.statusCode == 308);

    // A BytesBuilder keeps a byte per byte, where a List<int> takes eight.
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) throw const FetchError('response too large');
    }
    return FetchResult(
      status: response.statusCode,
      url: finalUrl,
      body: decodeBody(bytes.takeBytes(), response.headers.contentType?.charset),
      etag: response.headers.value(HttpHeaders.etagHeader),
      lastModified: response.headers.value(HttpHeaders.lastModifiedHeader),
      contentType: response.headers.contentType?.mimeType,
      movedPermanently: permanent,
    );
  }

  void close() => _client.close(force: true);
}

/// Charsets with one byte per character. Latin-1's bytes are their own code
/// points; Windows-1252, which servers often send while calling it Latin-1,
/// differs only in 0x80 to 0x9F (curly quotes, dashes, the euro sign), so it
/// is read the same way with those mapped (see [_windows1252High]).
const _singleByte = {'iso-8859-1', 'latin1', 'windows-1252', 'cp1252', 'us-ascii', 'ascii'};

/// UTF-8 unless the server names a single-byte [charset]. Malformed bytes
/// become U+FFFD rather than failing the whole feed.
String decodeBody(List<int> bytes, String? charset) {
  if (!_singleByte.contains(charset?.toLowerCase())) {
    return utf8.decode(bytes, allowMalformed: true);
  }
  return String.fromCharCodes([
    for (final byte in bytes) byte >= 0x80 && byte <= 0x9F ? _windows1252High[byte - 0x80] : byte,
  ]);
}

/// What Windows-1252 puts at 0x80 to 0x9F; its five unused bytes stay as
/// they are.
const _windows1252High = [
  0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F, //
  0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178, //
];
