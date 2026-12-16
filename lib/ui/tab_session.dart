/// The open tabs as saved between runs (session.json beside the library).
library;

import 'dart:convert';

class TabSession {
  const TabSession({this.open = const [], this.active, this.notLookedAt = const []});

  /// From session.json's text. Anything unreadable means no tabs.
  factory TabSession.fromJsonText(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return const TabSession();
      List<int> ids(Object? list) => [
        if (list is List)
          for (final id in list)
            if (id is int) id,
      ];
      final active = json['active'];
      return TabSession(
        open: ids(json['open']),
        active: active is int ? active : null,
        notLookedAt: ids(json['notLookedAt']),
      );
    } on FormatException {
      return const TabSession();
    }
  }

  String toJsonText() => jsonEncode({'open': open, 'active': active, 'notLookedAt': notLookedAt});

  /// The posts open, by id, in the order of the strip.
  final List<int> open;

  /// The post showing, or null for a page.
  final int? active;

  /// Tabs opened in the background and not looked at yet.
  final List<int> notLookedAt;
}
