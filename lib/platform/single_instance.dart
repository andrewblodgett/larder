/// One Larder at a time. The desktop starts a new process for every
/// `larder://` link (and every click on the launcher); the first one listens
/// on a Unix socket, and a later one hands its arguments over and exits, so
/// two copies never write the same database.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The socket's path: in $XDG_RUNTIME_DIR, which only you can read, or else
/// beside the database.
String socketPath(String dataFolder) {
  final runtime = Platform.environment['XDG_RUNTIME_DIR'];
  return runtime != null && Directory(runtime).existsSync()
      ? '$runtime/larder.sock'
      : '$dataFolder/larder.sock';
}

class SingleInstance {
  SingleInstance._(this._server, this._path);

  /// Hands [arguments] to a Larder already running at [path] and returns
  /// null, or, if none is, starts listening there and returns the instance,
  /// which calls [onArguments] with what later launches send.
  static Future<SingleInstance?> claim(
    String path,
    List<String> arguments, {
    required void Function(List<String>) onArguments,
  }) async {
    final address = InternetAddress(path, type: InternetAddressType.unix);
    try {
      final socket = await Socket.connect(address, 0, timeout: const Duration(seconds: 2));
      socket.write(jsonEncode(arguments));
      await socket.flush();
      await socket.close();
      return null;
    } on SocketException {
      // Nobody is listening. A socket file left by a Larder that crashed
      // would stop the bind, and nothing answers on it: remove it.
      final stale = File(path);
      if (stale.existsSync()) stale.deleteSync();
    }
    final server = await ServerSocket.bind(address, 0);
    final instance = SingleInstance._(server, path);
    server.listen((client) async {
      try {
        final text = await utf8.decoder.bind(client).join();
        final message = jsonDecode(text);
        if (message is List) onArguments([for (final part in message) '$part']);
      } on FormatException {
        // Not from Larder: ignore it.
      } finally {
        client.destroy();
      }
    });
    return instance;
  }

  final ServerSocket _server;
  final String _path;

  Future<void> close() async {
    await _server.close();
    final file = File(_path);
    if (file.existsSync()) file.deleteSync();
  }
}
