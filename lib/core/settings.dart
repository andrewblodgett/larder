/// Everything the settings page changes, saved as settings.json beside the
/// library: how Larder looks, and how often it checks blogs.
library;

import 'dart:convert';

import 'appearance.dart';

/// How often Larder can be set to check every blog.
const checkIntervals = [
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 3),
  Duration(hours: 6),
];

class Settings {
  const Settings({
    this.appearance = const Appearance(),
    this.checkEvery = const Duration(minutes: 30),
  });

  /// From settings.json's text. Anything unreadable keeps its default.
  factory Settings.fromJsonText(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return const Settings();
    }
    if (json is! Map<String, Object?>) return const Settings();
    final appearance = json['appearance'];
    final minutes = json['checkEveryMinutes'];
    final every = minutes is int ? Duration(minutes: minutes) : null;
    return Settings(
      appearance: appearance is Map<String, Object?>
          ? Appearance.fromJson(appearance)
          : const Appearance(),
      checkEvery: checkIntervals.contains(every) ? every! : const Settings().checkEvery,
    );
  }

  String toJsonText() =>
      const JsonEncoder.withIndent('  ')
          .convert({'appearance': appearance.toJson(), 'checkEveryMinutes': checkEvery.inMinutes});

  final Appearance appearance;
  final Duration checkEvery;

  Settings copyWith({Appearance? appearance, Duration? checkEvery}) => Settings(
    appearance: appearance ?? this.appearance,
    checkEvery: checkEvery ?? this.checkEvery,
  );
}
