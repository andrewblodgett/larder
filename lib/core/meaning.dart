/// What a post is about, as numbers: an embedding of its title and one of its
/// body, each a unit vector of 384 numbers from the model (lib/core/bert.dart),
/// such that posts about the same thing point in similar directions.
///
/// The body is cut into passages of at most [passageTokens] tokens, along
/// paragraph lines where it can be. Only the first [passagesPerPost] are
/// embedded: at about a second each (PLAN.md §5), a whole long post would take
/// half a minute, and the opening passages carry most of what a post is about.
/// Their vectors are averaged and scaled back to length 1.
library;

import 'dart:io';
import 'dart:math' show sqrt;
import 'dart:typed_data';

import 'bert.dart';
import 'safetensors.dart';
import 'text.dart';
import 'wordpiece.dart';

/// The longest passage, in tokens, counting [CLS] and [SEP]. Attention's cost
/// grows with the square of the length, so shorter passages are cheaper per
/// word.
const passageTokens = 256;

/// How many passages of a post's body are embedded.
const passagesPerPost = 4;

/// The model and its tokenizer, from the folder tool/build_search_model.dart
/// writes.
class Embedder {
  Embedder(this.tokenizer, this.encoder, {required this.name, this.queryPrefix = ''});

  factory Embedder.load(String folder) {
    final file = Safetensors.read(File('$folder/model.safetensors').readAsBytesSync());
    return Embedder(
      WordPiece.fromVocabFile(File('$folder/vocab.txt').readAsStringSync()),
      BertEncoder.fromSafetensors(file),
      name: nameOf(file),
      queryPrefix: file.metadata['query_prefix'] ?? '',
    );
  }

  /// True when [folder] holds a model.
  static bool isIn(String folder) =>
      File('$folder/model.safetensors').existsSync() && File('$folder/vocab.txt').existsSync();

  /// What vectors from this model are stored under, so that a different model
  /// embeds everything again rather than mixing two incomparable spaces.
  static String nameOf(Safetensors file) => file.metadata['source'] ?? 'unnamed model';

  final WordPiece tokenizer;
  final BertEncoder encoder;
  final String name;

  /// What the model wants before a search's text, if anything, to tell a
  /// short question from a passage.
  final String queryPrefix;

  /// The title's vector, and the body's (null when the post has no text).
  PostVectors embedPost(String title, String html) {
    final passages = splitIntoPassages(tokenizer, plainText(html));
    final body = [for (final ids in passages.take(passagesPerPost)) encoder.embed(ids)];
    return PostVectors(title: _embedLine(title), body: body.isEmpty ? null : meanDirection(body));
  }

  /// The vector of a search, to compare with posts' vectors.
  Float32List embedQuery(String query) => _embedLine('$queryPrefix$query');

  Float32List _embedLine(String text) {
    final ids = tokenizer.tokenize(text);
    final room = encoder.maxTokens - 2;
    return encoder.embed([
      tokenizer.start,
      ...ids.length > room ? ids.sublist(0, room) : ids,
      tokenizer.end,
    ]);
  }
}

class PostVectors {
  const PostVectors({required this.title, required this.body});

  final Float32List title;
  final Float32List? body;
}

/// The text cut into passages of at most [maxTokens] token ids each, [CLS] and
/// [SEP] included: whole lines packed together, and a line longer than that
/// cut into pieces.
List<List<int>> splitIntoPassages(
  WordPiece tokenizer,
  String text, {
  int maxTokens = passageTokens,
}) {
  final room = maxTokens - 2;
  final passages = <List<int>>[];
  var ids = <int>[];

  void finish() {
    if (ids.isNotEmpty) passages.add([tokenizer.start, ...ids, tokenizer.end]);
    ids = [];
  }

  for (final line in text.split('\n')) {
    final tokens = tokenizer.tokenize(line);
    if (tokens.isEmpty) continue;
    if (ids.length + tokens.length > room) finish();
    if (tokens.length <= room) {
      ids.addAll(tokens);
      continue;
    }
    for (var from = 0; from < tokens.length; from += room) {
      ids = tokens.sublist(from, (from + room).clamp(0, tokens.length));
      if (from + room < tokens.length) finish();
    }
  }
  finish();
  return passages;
}

/// The mean of [vectors], scaled to length 1 (all zeros stays all zeros).
Float32List meanDirection(List<Float32List> vectors) {
  final sum = Float32List(vectors.first.length);
  for (final vector in vectors) {
    for (var i = 0; i < sum.length; i++) {
      sum[i] += vector[i];
    }
  }
  var length = 0.0;
  for (final x in sum) {
    length += x * x;
  }
  if (length == 0) return sum;
  final scale = 1 / sqrt(length);
  for (var i = 0; i < sum.length; i++) {
    sum[i] *= scale;
  }
  return sum;
}
