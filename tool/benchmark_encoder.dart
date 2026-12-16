// Times the embedding model on posts of typical lengths, to decide how much of
// each post Larder can afford to embed (PLAN.md, milestone 1).
//
//     dart compile exe tool/benchmark_encoder.dart -o build/benchmark_encoder
//     build/benchmark_encoder
//
// Run it compiled: `dart run` uses the JIT, which is several times slower than
// the app's release build for this kind of arithmetic.
//
// Speed depends only on the model's shape, not on its weights, so this builds
// a model shaped like gte-small (the journal's search model: 12 layers, width
// 384, 12 heads, 512 positions) from random numbers. No download needed.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:larder/core/bert.dart';
import 'package:larder/core/safetensors.dart';

const layers = 12;
const width = 384;
const inner = 1536;
const vocabulary = 30522;
const positions = 512;

/// Tokens per passage, the same cut the journal uses.
const passageTokens = 256;

/// WordPiece makes about 1.3 tokens per English word.
const tokensPerWord = 1.3;

void main() {
  final encoder = BertEncoder.fromSafetensors(_randomModel(Random(1)), heads: 12);
  final ids = [101, for (var i = 1; i < passageTokens - 1; i++) 1000 + i, 102];

  encoder.embed(ids); // warm up
  const runs = 5;
  final watch = Stopwatch()..start();
  for (var i = 0; i < runs; i++) {
    encoder.embed(ids);
  }
  final perPassage = watch.elapsedMicroseconds / runs / 1e6;
  final titleIds = ids.sublist(0, 16)..add(102);
  watch
    ..reset()
    ..start();
  for (var i = 0; i < runs; i++) {
    encoder.embed(titleIds);
  }
  final perTitle = watch.elapsedMicroseconds / runs / 1e6;

  stdout.writeln('One $passageTokens-token passage: ${perPassage.toStringAsFixed(2)} s');
  stdout.writeln('One title (17 tokens):     ${(perTitle * 1000).toStringAsFixed(0)} ms');
  for (final words in [500, 1500, 3000, 6000]) {
    final passages = (words * tokensPerWord / (passageTokens - 2)).ceil();
    stdout.writeln(
      '$words-word post: $passages passages, '
      '${(passages * perPassage).toStringAsFixed(1)} s on one core',
    );
  }
}

Safetensors _randomModel(Random random) {
  final tensors = <String, Tensor>{};
  void add(String name, List<int> shape) {
    final values = Float32List(shape.reduce((a, b) => a * b));
    for (var i = 0; i < values.length; i++) {
      values[i] = (random.nextDouble() - 0.5) * 0.04;
    }
    tensors[name] = Tensor(shape, values);
  }

  void linear(String name, int out, int into) {
    add('$name.weight', [out, into]);
    add('$name.bias', [out]);
  }

  void norm(String name) {
    tensors['$name.weight'] = Tensor([width], Float32List(width)..fillRange(0, width, 1));
    tensors['$name.bias'] = Tensor([width], Float32List(width));
  }

  add('embeddings.word_embeddings.weight', [vocabulary, width]);
  add('embeddings.position_embeddings.weight', [positions, width]);
  add('embeddings.token_type_embeddings.weight', [2, width]);
  norm('embeddings.LayerNorm');
  for (var i = 0; i < layers; i++) {
    final at = 'encoder.layer.$i';
    for (final part in ['query', 'key', 'value']) {
      linear('$at.attention.self.$part', width, width);
    }
    linear('$at.attention.output.dense', width, width);
    norm('$at.attention.output.LayerNorm');
    linear('$at.intermediate.dense', inner, width);
    linear('$at.output.dense', width, inner);
    norm('$at.output.LayerNorm');
  }
  return Safetensors(tensors, metadata: const {'pooling': 'mean'});
}
