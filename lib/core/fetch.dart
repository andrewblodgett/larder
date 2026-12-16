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
  const FetchError(this.message);

  final String message;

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
      throw FetchError('could not connect (${error.osError?.message ?? error.message})');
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

    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) throw const FetchError('response too large');
    }
    return FetchResult(
      status: response.statusCode,
      url: finalUrl,
      body: _decode(bytes, response.headers.contentType),
      etag: response.headers.value(HttpHeaders.etagHeader),
      lastModified: response.headers.value(HttpHeaders.lastModifiedHeader),
      contentType: response.headers.contentType?.mimeType,
      movedPermanently: permanent,
    );
  }

  void close() => _client.close(force: true);
}

/// UTF-8 unless the server names another charset Dart knows. Malformed bytes
/// become U+FFFD rather than failing the whole feed.
String _decode(List<int> bytes, ContentType? type) {
  final charset = type?.charset?.toLowerCase();
  if (charset == 'iso-8859-1' || charset == 'latin1') return latin1.decode(bytes);
  return utf8.decode(bytes, allowMalformed: true);
}
