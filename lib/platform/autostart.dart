/// Starting Larder when you log in, the freedesktop way: a .desktop file in
/// ~/.config/autostart (or under $XDG_CONFIG_HOME), which COSMIC, GNOME, KDE
/// and the rest read at login. Whether Larder starts is whether the file is
/// there, so it is not kept in settings.json as well.
library;

import 'dart:io';

File _autostartFile() {
  final env = Platform.environment;
  final base = env['XDG_CONFIG_HOME'] ?? '${env['HOME']}/.config';
  return File('$base/autostart/larder.desktop');
}

bool startsAtLogin() => _autostartFile().existsSync();

/// Starts Larder at login from now on, or stops it. Throws a
/// [FileSystemException] if the file cannot be written or removed.
void setStartsAtLogin(bool start) {
  final file = _autostartFile();
  if (!start) {
    if (file.existsSync()) file.deleteSync();
    return;
  }
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('''
[Desktop Entry]
Type=Application
Name=Larder
Comment=Read the blogs you follow
Exec="${Platform.resolvedExecutable}"
Terminal=false
X-GNOME-Autostart-enabled=true
''');
}
