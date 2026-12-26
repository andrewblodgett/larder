import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/platform/single_instance.dart';

void main() {
  late Directory folder;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('larder_socket');
    path = '${folder.path}/larder.sock';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('the first claims; a later one hands its arguments over', () async {
    final received = Completer<Launch>();
    final first = await SingleInstance.claim(path, const [], onLaunch: received.complete);
    expect(first, isNotNull);
    final second = await SingleInstance.claim(
      path,
      const ['larder://subscribe?url=https%3A%2F%2Fexample.com'],
      activationToken: 'token-1',
      onLaunch: (_) => fail('the second should not listen'),
    );
    expect(second, isNull);
    final launch = await received.future.timeout(const Duration(seconds: 5));
    expect(launch.arguments, ['larder://subscribe?url=https%3A%2F%2Fexample.com']);
    expect(launch.activationToken, 'token-1');
    await first!.close();
    expect(File(path).existsSync(), isFalse);
  });

  test('a socket file left by a crash does not stop the next start', () async {
    // A crash leaves the file with nobody listening.
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    await server.close();
    if (!File(path).existsSync()) {
      File(path).writeAsStringSync('');
    }
    final instance = await SingleInstance.claim(path, const [], onLaunch: (_) {});
    expect(instance, isNotNull);
    await instance!.close();
  });
}
