/// Reading the dates feeds give, and writing dates the way the interface shows them.
///
/// RSS uses RFC 822 dates ("Tue, 16 Dec 2026 09:30:00 +0000"); Atom uses RFC 3339
/// ("2026-12-16T09:30:00Z"). Feeds in the wild bend both: missing weekdays,
/// single-digit days, two-digit years, named zones, no seconds. The parser here
/// accepts all of that and returns null for anything it cannot read, rather
/// than guessing.
library;

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// Hours east of UTC for the zone names RFC 822 allows, plus a few common ones.
const _zones = {
  'ut': 0, 'utc': 0, 'gmt': 0, 'z': 0, //
  'est': -5, 'edt': -4, 'cst': -6, 'cdt': -5, 'mst': -7, 'mdt': -6, 'pst': -8, 'pdt': -7,
  'cet': 1, 'cest': 2, 'bst': 1,
};

final _rfc822 = RegExp(
  r'^(?:[a-z]+,?\s+)?(\d{1,2})\s+([a-z]+)\.?\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(.*)$',
  caseSensitive: false,
);

/// A feed's date, in UTC, or null if it cannot be read.
DateTime? parseFeedDate(String? text) {
  if (text == null) return null;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  // RFC 3339 / ISO 8601, which Dart reads natively (and which some RSS feeds use).
  final iso = DateTime.tryParse(trimmed);
  if (iso != null) return iso.toUtc();
  return _parseRfc822(trimmed);
}

DateTime? _parseRfc822(String text) {
  final match = _rfc822.firstMatch(text);
  if (match == null) return null;
  final month = _months[match[2]!.substring(0, 3).toLowerCase()];
  if (month == null) return null;
  var year = int.parse(match[3]!);
  if (year < 100) year += year < 70 ? 2000 : 1900;
  final offset = _zoneOffset(match[7]!.trim());
  if (offset == null) return null;
  final local = DateTime.utc(
    year,
    month,
    int.parse(match[1]!),
    int.parse(match[4]!),
    int.parse(match[5]!),
    int.parse(match[6] ?? '0'),
  );
  return local.subtract(offset);
}

/// "+0530", "-08:00", "GMT", or nothing (taken as UTC).
Duration? _zoneOffset(String zone) {
  if (zone.isEmpty) return Duration.zero;
  final named = _zones[zone.toLowerCase()];
  if (named != null) return Duration(hours: named);
  final numeric = RegExp(r'^([+-])(\d{2}):?(\d{2})$').firstMatch(zone);
  if (numeric == null) return null;
  final minutes = int.parse(numeric[2]!) * 60 + int.parse(numeric[3]!);
  return Duration(minutes: numeric[1] == '-' ? -minutes : minutes);
}

/// How long ago [time] was, the way the interface says it: "just now", "5 min
/// ago", "3 h ago", "yesterday", "4 days ago", "3 weeks ago", "Mar 2025". The
/// "ago" keeps it from reading as a length of time, such as a read time.
String ago(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final gap = current.difference(time);
  if (gap.inMinutes < 1) return 'just now';
  if (gap.inHours < 1) return '${gap.inMinutes} min ago';
  if (gap.inDays < 1) return '${gap.inHours} h ago';
  if (gap.inDays < 2) return 'yesterday';
  if (gap.inDays < 14) return '${gap.inDays} days ago';
  if (gap.inDays < 60) return '${gap.inDays ~/ 7} weeks ago';
  final local = time.toLocal();
  final month = _months.keys.elementAt(local.month - 1);
  return '${month[0].toUpperCase()}${month.substring(1)} ${local.year}';
}
