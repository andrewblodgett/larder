/// A small web server on localhost that plays the part of blogs, so discovery
/// and refreshing can be tested without the internet.
library;

import 'dart:io';

class FakeWeb {
  FakeWeb._(this._server) {
    _server.listen(_answer);
  }

  /// A server [at] one of this computer's addresses, the usual one if null.
  static Future<FakeWeb> start({InternetAddress? at}) async =>
      FakeWeb._(await HttpServer.bind(at ?? InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// What each path serves: (content type, body).
  final pages = <String, (String, String)>{};

  /// Paths that redirect elsewhere: (status, target path or address).
  final redirects = <String, (int, String)>{};

  /// The ETag served with every page, if set; a request that sends it back
  /// gets 304.
  String? etag;

  /// Every path asked for, in order.
  final requests = <String>[];

  String get origin {
    final address = _server.address;
    final host = address == InternetAddress.loopbackIPv4 ? 'localhost' : address.address;
    return 'http://$host:${_server.port}';
  }

  Uri url(String path) => Uri.parse('$origin$path');

  void _answer(HttpRequest request) {
    final path = request.uri.path;
    requests.add(path);
    final response = request.response;
    final redirect = redirects[path];
    if (redirect != null) {
      response
        ..statusCode = redirect.$1
        ..headers.set(HttpHeaders.locationHeader, '${Uri.parse(origin).resolve(redirect.$2)}')
        ..close();
      return;
    }
    final page = pages[path];
    if (page == null) {
      response
        ..statusCode = 404
        ..close();
      return;
    }
    if (etag != null && request.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
      response
        ..statusCode = 304
        ..close();
      return;
    }
    response.headers.contentType = ContentType.parse('${page.$1}; charset=utf-8');
    if (etag != null) response.headers.set(HttpHeaders.etagHeader, etag!);
    response
      ..write(page.$2)
      ..close();
  }

  Future<void> close() => _server.close(force: true);
}

String rssFeed(String title, List<(String guid, String title, String date)> items) =>
    '''<?xml version="1.0"?><rss version="2.0"><channel><title>$title</title>
<link>/</link>
${items.map((i) => '<item><guid>${i.$1}</guid><title>${i.$2}</title><link>/${i.$1}</link>'
        '<pubDate>${i.$3}</pubDate><description>&lt;p&gt;Words for ${i.$2}.&lt;/p&gt;</description></item>').join('\n')}
</channel></rss>''';
