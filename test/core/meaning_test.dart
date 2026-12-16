import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/embedding_workers.dart';
import 'package:larder/core/meaning.dart';

import 'tiny_model.dart';

double _length(Float32List v) => sqrt(v.fold(0.0, (sum, x) => sum + x * x));

/// About [tokens] tokens of prose, one paragraph.
String _paragraph(int tokens, String word) => '<p>${List.filled(tokens, word).join(' ')}</p>\n';

void main() {
  late String folder;
  late Embedder embedder;
  setUpAll(() {
    folder = writeTinyModel();
    embedder = Embedder.load(folder);
  });
  tearDownAll(() => Directory(folder).deleteSync(recursive: true));

  test('knows when a folder holds a model, and names it', () {
    expect(Embedder.isIn(folder), isTrue);
    expect(Embedder.isIn('${folder}x'), isFalse);
    expect(embedder.name, 'tiny test model');
  });

  test('passages stay within the limit, lines packed together', () {
    final text = [for (var i = 0; i < 40; i++) 'the cat and the dog'].join('\n');
    final passages = splitIntoPassages(embedder.tokenizer, text, maxTokens: 32);
    expect(passages.every((p) => p.length <= 32), isTrue);
    expect(passages.every((p) => p.first == embedder.tokenizer.start), isTrue);
    expect(passages.every((p) => p.last == embedder.tokenizer.end), isTrue);
    // 200 tokens, 5 to a line, 30 to a passage at most: 6 lines a passage.
    expect(passages, hasLength(7));
  });

  test('a line longer than a passage is cut into pieces', () {
    final passages = splitIntoPassages(
      embedder.tokenizer,
      List.filled(70, 'cat').join(' '),
      maxTokens: 32,
    );
    expect([for (final p in passages) p.length - 2], [30, 30, 10]);
  });

  test('a post gets unit vectors for its title and body', () {
    final vectors = embedder.embedPost('The garden', '<p>A tomato is in the garden.</p>');
    expect(_length(vectors.title), closeTo(1, 1e-5));
    expect(_length(vectors.body!), closeTo(1, 1e-5));
  });

  test('a post without text has no body vector', () {
    expect(embedder.embedPost('Untitled', '<img src="a.png">').body, isNull);
  });

  test('only the first passages of the body count', () {
    final opening = [
      for (var i = 0; i < passagesPerPost; i++) _paragraph(250, i.isEven ? 'cat' : 'dog'),
    ].join();
    final short = embedder.embedPost('t', opening).body!;
    final long = embedder.embedPost('t', opening + _paragraph(250, 'prime')).body!;
    expect(long, short);
    final different = embedder.embedPost('t', _paragraph(250, 'prime')).body!;
    expect(different, isNot(short));
  });

  test('meanDirection is the normalized mean', () {
    final mean = meanDirection([
      Float32List.fromList([1, 0]),
      Float32List.fromList([0, 1]),
    ]);
    expect(mean[0], closeTo(sqrt1_2, 1e-6));
    expect(mean[1], closeTo(sqrt1_2, 1e-6));
    expect(meanDirection([Float32List(2)]), [0, 0]);
  });

  group('workers', () {
    test('embed the same as the embedder, two at a time', () async {
      final workers = await EmbeddingWorkers.start(folder);
      addTearDown(workers.close);
      expect(workers.modelName, 'tiny test model');
      final posts = [for (var i = 0; i < 5; i++) ('Post $i', _paragraph(20 + i, 'math'))];
      final results = await Future.wait([for (final (t, h) in posts) workers.embed(t, h)]);
      for (var i = 0; i < posts.length; i++) {
        final expected = embedder.embedPost(posts[i].$1, posts[i].$2);
        expect(results[i].title, expected.title);
        expect(results[i].body, expected.body);
      }
    });

    test('embed a search ahead of the posts waiting', () async {
      final workers = await EmbeddingWorkers.start(folder, count: 1);
      addTearDown(workers.close);
      final order = <String>[];
      final posts = [
        for (var i = 0; i < 3; i++)
          workers.embed('$i', _paragraph(100, 'cat')).then((_) => order.add('post $i')),
      ];
      final query = workers.embedQuery('cats').then((vector) {
        order.add('query');
        return vector;
      });
      await Future.wait([...posts, query]);
      expect(await query, embedder.embedQuery('cats'));
      expect(order.indexOf('query'), lessThan(order.indexOf('post 2')));
    });

    test('fail to start without a model', () {
      expect(EmbeddingWorkers.start('${folder}missing'), throwsStateError);
    });

    test('closing fails the posts still waiting', () async {
      final workers = await EmbeddingWorkers.start(folder, count: 1);
      final first = workers.embed('a', _paragraph(250, 'cat'));
      final second = workers.embed('b', _paragraph(250, 'dog'));
      workers.close();
      await expectLater(first, throwsA(isA<WorkersStopped>()));
      await expectLater(second, throwsA(isA<WorkersStopped>()));
      await expectLater(workers.embed('c', ''), throwsA(isA<WorkersStopped>()));
    });
  });
}
