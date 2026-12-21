/// Following the COSMIC desktop's theme as it changes: its files are read at
/// startup and again whenever COSMIC writes them (see core/cosmic_theme.dart
/// for what they hold).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/cosmic_theme.dart';

const _modeId = 'com.system76.CosmicTheme.Mode';
const _darkId = 'com.system76.CosmicTheme.Dark';
const _lightId = 'com.system76.CosmicTheme.Light';

/// How long after a change to wait for the rest: COSMIC writes a theme as
/// several files, one after another.
const _settle = Duration(milliseconds: 150);

class DesktopThemeWatcher extends ChangeNotifier {
  /// Reads from [configHome]/cosmic, falling back to [dataDirs]/cosmic for
  /// what the user has not changed.
  DesktopThemeWatcher({required this.configHome, required this.dataDirs}) {
    _theme = _read();
  }

  /// The user's config folder and the system's data folders, from the
  /// environment as the XDG spec defines them.
  factory DesktopThemeWatcher.standard() {
    final env = Platform.environment;
    final configHome = env['XDG_CONFIG_HOME'] ?? '${env['HOME']}/.config';
    final dataDirs = (env['XDG_DATA_DIRS'] ?? '').split(':').where((dir) => dir.isNotEmpty);
    return DesktopThemeWatcher(
      configHome: configHome,
      dataDirs: dataDirs.isEmpty ? const ['/usr/local/share', '/usr/share'] : dataDirs.toList(),
    );
  }

  /// One that knows nothing and never changes (tests, or not on Linux).
  DesktopThemeWatcher.none() : configHome = null, dataDirs = const [];

  final String? configHome;
  final List<String> dataDirs;

  DesktopTheme get theme => _theme;
  DesktopTheme _theme = DesktopTheme.unknown;

  /// The folders being watched: COSMIC's config folder, each theme config
  /// in it, and each version of those, by path.
  final _watching = <String, StreamSubscription<FileSystemEvent>>{};
  Timer? _settling;

  /// Starts noticing changes. Without COSMIC's config folder (another
  /// desktop) there is nothing to watch.
  void watch() {
    if (configHome == null) return;
    _watchFolders();
  }

  /// Watches every folder a theme setting can be written in. Folders, not a
  /// recursive watch, which is not dependable on Linux; so a change also
  /// watches any folder that has appeared since (COSMIC makes a config's
  /// folder the first time you change it).
  void _watchFolders() {
    final cosmic = Directory('$configHome/cosmic');
    if (!cosmic.existsSync()) return;
    final folders = [cosmic.path];
    for (final id in [_modeId, _darkId, _lightId]) {
      final config = Directory('${cosmic.path}/$id');
      if (!config.existsSync()) continue;
      folders.add(config.path);
      for (final version in _versions(config)) {
        folders.add('${config.path}/v$version');
      }
    }
    for (final folder in folders) {
      _watching[folder] ??= Directory(folder).watch().listen(
        (_) => _changed(),
        onError: (Object error) => debugPrint('watching $folder: $error'),
      );
    }
  }

  void _changed() {
    _settling?.cancel();
    _settling = Timer(_settle, () {
      _watchFolders();
      final theme = _read();
      if (theme == _theme) return;
      _theme = theme;
      notifyListeners();
    });
  }

  DesktopTheme _read() {
    if (configHome == null) return DesktopTheme.unknown;
    final dark = switch (_file(_modeId, 'is_dark')) {
      final text? => parseCosmicBool(text),
      null => null,
    };
    // Each mode has its own theme; with the mode unknown, dark is COSMIC's
    // default.
    final themeId = dark ?? true ? _darkId : _lightId;
    return DesktopTheme(
      dark: dark,
      accent: switch (_file(themeId, 'accent')) {
        final text? => parseCosmicAccent(text),
        null => null,
      },
      cornerRadii: switch (_file(themeId, 'corner_radii')) {
        final text? => parseCosmicCornerRadii(text),
        null => null,
      },
    );
  }

  /// The text of setting [key] of config [id]: the user's, else the
  /// system's default, from the newest version there is. Null if none.
  String? _file(String id, String key) {
    for (final base in ['$configHome', ...dataDirs]) {
      final folder = Directory('$base/cosmic/$id');
      for (final version in _versions(folder)) {
        try {
          return File('${folder.path}/v$version/$key').readAsStringSync();
        } on FileSystemException {
          continue; // not in this version: try the one before
        }
      }
    }
    return null;
  }

  /// The versions under [folder] (its v1, v2… folders), newest first.
  List<int> _versions(Directory folder) {
    try {
      return [
        for (final entry in folder.listSync())
          if (RegExp(r'/v(\d+)$').firstMatch(entry.path) case final match?) int.parse(match[1]!),
      ]..sort((a, b) => b.compareTo(a));
    } on FileSystemException {
      return const [];
    }
  }

  @override
  void dispose() {
    _settling?.cancel();
    for (final watching in _watching.values) {
      unawaited(watching.cancel());
    }
    super.dispose();
  }
}
