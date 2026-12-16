/// A model shaped like the real one but tiny, from random numbers, written to
/// a folder the way tool/build_search_model.dart writes the real one. Tests
/// need no download, and its vectors are as deterministic as the real
/// model's, which is all the code around it can tell.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:larder/core/safetensors.dart';

const _width = 16;
const _inner = 32;
const _layers = 2;
const _positions = 512;

/// The words the tiny vocabulary spells; anything else becomes letters.
const _words = [
  'the',
  'a',
  'of',
  'and',
  'to',
  'in',
  'is',
  'cat',
  'dog',
  'math',
  'proof',
  'garden',
  'tomato',
  'links',
  'for',
  'open',
  'thread',
  'matrix',
  'prime',
];

/// Writes the model into a new temporary folder and returns its path.
String writeTinyModel({String source = 'tiny test model', int seed = 1}) {
  final vocabulary = [
    '[PAD]',
    '[UNK]',
    '[CLS]',
    '[SEP]',
    '[MASK]',
    '.',
    ',',
    ..._words,
    for (var c = 97; c <= 122; c++) String.fromCharCode(c),
    for (var c = 97; c <= 122; c++) '##${String.fromCharCode(c)}',
  ];
  final random = Random(seed);
  final tensors = <String, Tensor>{};
  void add(String name, List<int> shape) {
    final values = Float32List(shape.reduce((a, b) => a * b));
    for (var i = 0; i < values.length; i++) {
      values[i] = (random.nextDouble() - 0.5) * 0.5;
    }
    tensors[name] = Tensor(shape, values);
  }

  void linear(String name, int out, int into) {
    add('$name.weight', [out, into]);
    add('$name.bias', [out]);
  }

  void norm(String name) {
    tensors['$name.weight'] = Tensor([_width], Float32List(_width)..fillRange(0, _width, 1));
    tensors['$name.bias'] = Tensor([_width], Float32List(_width));
  }

  add('embeddings.word_embeddings.weight', [vocabulary.length, _width]);
  add('embeddings.position_embeddings.weight', [_positions, _width]);
  add('embeddings.token_type_embeddings.weight', [2, _width]);
  norm('embeddings.LayerNorm');
  for (var i = 0; i < _layers; i++) {
    final at = 'encoder.layer.$i';
    for (final part in ['query', 'key', 'value']) {
      linear('$at.attention.self.$part', _width, _width);
    }
    linear('$at.attention.output.dense', _width, _width);
    norm('$at.attention.output.LayerNorm');
    linear('$at.intermediate.dense', _inner, _width);
    linear('$at.output.dense', _width, _inner);
    norm('$at.output.LayerNorm');
  }
  final folder = Directory.systemTemp.createTempSync('larder-model-').path;
  File('$folder/model.safetensors').writeAsBytesSync(
    Safetensors(
      tensors,
      metadata: {'num_attention_heads': '2', 'pooling': 'mean', 'source': source},
    ).writeCompact(),
  );
  File('$folder/vocab.txt').writeAsStringSync(vocabulary.join('\n'));
  return folder;
}
