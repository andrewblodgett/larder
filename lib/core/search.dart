/// Finding posts by the words in them and by what they are about (PLAN.md
/// §6): turning what you type into an SQLite full-text query, the matches it
/// finds back into text with the matching words marked, and the posts whose
/// vectors lie closest to a search's.
library;

import 'dart:typed_data';

/// Where a match begins and ends in a piece of text: [start] inclusive,
/// [end] exclusive, as String.substring takes them.
typedef Span = (int start, int end);

/// What SQLite puts around each matching word in a snippet. Control
/// characters, so they can never be confused with a post's own text.
const matchStart = '\u0002', matchEnd = '\u0003';

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// The full-text query for [typed]: every word must appear, and the last may
/// be unfinished ("feed rea" finds "feed reader"). Null when nothing typed
/// is a word.
///
/// Each word is quoted, so nothing typed is read as the query language's
/// own syntax (AND, NEAR, a stray quote, a column name before a colon).
String? textQuery(String typed) {
  final words = [for (final match in _word.allMatches(typed)) match[0]!];
  if (words.isEmpty) return null;
  final quoted = [for (final word in words) '"$word"'];
  return '${quoted.join(' ')}*';
}

/// A snippet as SQLite gives it, with [matchStart] and [matchEnd] around the
/// matches, as plain text and where its matches are. Runs of white space are
/// closed up, since a snippet is shown on one line.
(String, List<Span>) unmark(String snippet) {
  final text = StringBuffer();
  final spans = <Span>[];
  int? start;
  var lastWasSpace = true; // so leading space is dropped
  for (final character in snippet.split('')) {
    if (character == matchStart) {
      start = text.length;
    } else if (character == matchEnd) {
      if (start != null && text.length > start) spans.add((start, text.length));
      start = null;
    } else if (character.trim().isEmpty) {
      if (!lastWasSpace) text.write(' ');
      lastWasSpace = true;
    } else {
      text.write(character);
      lastWasSpace = false;
    }
  }
  return (text.toString().trimRight(), spans);
}

/// Whether a blog called [title] is what [typed] starts to name: some word
/// of the title begins with each word typed, in order ("sla" and "star co"
/// both find "Slate Star Codex", "co star" does not).
bool namesBlog(String title, String typed) {
  final want = [for (final match in _word.allMatches(typed.toLowerCase())) match[0]!];
  if (want.isEmpty) return false;
  final have = [for (final match in _word.allMatches(title.toLowerCase())) match[0]!];
  var at = 0;
  for (final word in want) {
    while (at < have.length && !have[at].startsWith(word)) {
      at++;
    }
    if (at == have.length) return false;
    at++;
  }
  return true;
}

/// Posts' vectors laid end to end, to find those closest in meaning to a
/// search. Every vector is a unit vector, so closeness is their dot product
/// (the cosine of the angle between them).
class MeaningIndex {
  MeaningIndex(Map<int, Float32List> vectors)
    : _ids = vectors.keys.toList(),
      _width = vectors.isEmpty ? 0 : vectors.values.first.length,
      _flat = Float32List(vectors.isEmpty ? 0 : vectors.length * vectors.values.first.length) {
    var at = 0;
    for (final vector in vectors.values) {
      _flat.setAll(at, vector);
      at += _width;
    }
  }

  final List<int> _ids;
  final int _width;
  final Float32List _flat;

  int get length => _ids.length;

  /// The ids of the [limit] posts closest to [query], closest first.
  List<int> nearest(Float32List query, {required int limit}) {
    if (query.length != _width) return const [];
    final scores = Float64List(_ids.length);
    for (var row = 0; row < _ids.length; row++) {
      final offset = row * _width;
      var dot = 0.0;
      for (var i = 0; i < _width; i++) {
        dot += _flat[offset + i] * query[i];
      }
      scores[row] = dot;
    }
    final rows = List.generate(_ids.length, (row) => row)
      ..sort((a, b) => scores[b].compareTo(scores[a]));
    return [for (final row in rows.take(limit)) _ids[row]];
  }
}
