import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/fetch.dart';
import 'package:larder/core/public_web.dart';

import 'fake_web.dart';

void main() {
  test('addresses on the public internet are told from those that are not', () {
    bool public(String address) => isPublicAddress(InternetAddress(address));
    for (final address in ['1.1.1.1', '172.32.0.1', '192.30.255.113', '2606:4700::1111']) {
      expect(public(address), isTrue, reason: address);
    }
    for (final address in [
      '0.0.0.0',
      '10.0.0.1',
      '100.64.0.1',
      '127.0.0.1',
      '169.254.169.254',
      '172.16.0.1',
      '192.168.1.1',
      '224.0.0.1',
      '::',
      '::1',
      '::ffff:192.168.1.1',
      '2002:c0a8:0101::1',
      'fd00::1',
      'fe80::1',
    ]) {
      expect(public(address), isFalse, reason: address);
    }
  });

  group('a client kept to some machines', () {
    late FakeWeb outside;
    late FakeWeb inside;

    /// [outside]'s address, by a name for this computer that the client may
    /// connect to; [inside] is at one that it may not.
    late Fetcher fetcher;

    setUp(() async {
      outside = await FakeWeb.start();
      inside = await FakeWeb.start(at: InternetAddress('127.0.0.2'));
      inside.pages['/'] = ('text/html', 'secret');
      inside.pages['/feed'] = ('application/rss+xml', rssFeed('Router', const []));
      fetcher = Fetcher(
        client: publicOnlyClient(isAllowed: (address) => address.address == '127.0.0.1'),
      );
    });

    tearDown(() async {
      fetcher.close();
      await outside.close();
      await inside.close();
    });

    Matcher refuses() => throwsA(
      isA<FetchError>().having((e) => e.message, 'message', contains('not on the public internet')),
    );

    test('gets pages from the ones it may', () async {
      outside.pages['/'] = ('text/html', 'hello');
      expect((await fetcher.get(outside.url('/'))).body, 'hello');
    });

    test('sends nothing to another, straight or by a redirect', () async {
      await expectLater(fetcher.get(inside.url('/')), refuses());
      outside.redirects['/moved'] = (302, inside.url('/').toString());
      await expectLater(fetcher.get(outside.url('/moved')), refuses());
      expect(inside.requests, isEmpty);
    });

    test('nor for a feed that a page says is there', () async {
      outside.pages['/'] = (
        'text/html',
        '<link rel="alternate" type="application/rss+xml" href="${inside.url('/feed')}">',
      );
      await expectLater(
        discoverFeed(fetcher, '${outside.url('/')}'),
        throwsA(isA<DiscoveryError>()),
      );
      expect(inside.requests, isEmpty);
    });
  });

  test('the client as used refuses this computer', () async {
    final web = await FakeWeb.start();
    final fetcher = Fetcher(client: publicOnlyClient());
    await expectLater(fetcher.get(web.url('/')), throwsA(isA<FetchError>()));
    expect(web.requests, isEmpty);
    fetcher.close();
    await web.close();
  });
}
