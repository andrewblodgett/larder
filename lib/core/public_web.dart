/// Keeping to the public internet. Larder looks at the sites that posts link
/// to without being asked (suggestions.dart), and nothing a stranger publishes
/// may send it to your router or another machine on your network: not a link
/// in a post, nor a redirect, nor the address a page gives for its feed.
library;

import 'dart:io';

/// Whether [page]'s address could be on the public internet, as far as the
/// address itself tells: its host is a name, not a number, and not one that
/// means a local machine, and its port is the usual one. Where the name leads
/// only connecting to it can tell (see [publicOnlyClient]).
bool isPublicPage(Uri page) =>
    !page.hasPort && _publicName.hasMatch(page.host) && !_localName.hasMatch(page.host);

/// Ends in a word: an IP address, however it is written, ends in a number.
final _publicName = RegExp(r'\.[a-z][a-z0-9-]*$', caseSensitive: false);
final _localName = RegExp(r'\.(local|localhost|internal|lan|home|arpa)$', caseSensitive: false);

/// An HTTP client that sends requests only to machines on the public internet
/// ([isAllowed], but for tests). Every request is checked, those that follow a
/// redirect included, by the address it has connected to: a harmless-looking
/// name can belong to a machine on your network.
///
/// Through a proxy, which looks names up itself, only the name can be checked
/// ([isPublicPage]).
HttpClient publicOnlyClient({bool Function(InternetAddress address) isAllowed = isPublicAddress}) {
  Future<Socket> checked(Future<Socket> connecting) async {
    final socket = await connecting;
    if (isAllowed(socket.remoteAddress)) return socket;
    socket.destroy();
    throw const HttpException(_refusal);
  }

  return HttpClient()
    ..findProxy = (url) {
      final proxy = HttpClient.findProxyFromEnvironment(url);
      if (proxy != 'DIRECT' && !isPublicPage(url)) throw const HttpException(_refusal);
      return proxy;
    }
    ..connectionFactory = (url, proxyHost, proxyPort) async {
      if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
      final task = url.isScheme('https')
          ? await SecureSocket.startConnect(url.host, url.port)
          : await Socket.startConnect(url.host, url.port);
      return ConnectionTask.fromSocket(checked(task.socket), task.cancel);
    };
}

const _refusal = 'it is not on the public internet';

/// Whether [address] is one on the public internet, rather than this computer,
/// your network, or one set aside for some other use.
bool isPublicAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) return !_isReservedIPv4(bytes[0], bytes[1]);
  // IPv6's public addresses all start with the bits 001. Those at 2002: wrap
  // an IPv4 address, which could be any.
  return address.type == InternetAddressType.IPv6 &&
      bytes[0] >> 5 == 1 &&
      !(bytes[0] == 0x20 && bytes[1] == 0x02);
}

/// By the first two numbers of the address (RFC 6890).
bool _isReservedIPv4(int a, int b) => switch (a) {
  0 || 10 || 127 => true,
  100 => b >= 64 && b < 128,
  169 => b == 254,
  172 => b >= 16 && b < 32,
  192 => b == 168 || b == 0,
  198 => b == 18 || b == 19,
  _ => a >= 224,
};
