// The background work Library does with the data: embedding posts.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/store.dart';
import 'package:larder/ui/library.dart';

import '../core/tiny_model.dart';

void main() {
  late String model;
  setUpAll(() => model = writeTinyModel());
  tearDownAll(() => Directory(model).deleteSync(recursive: true));

  Store storeWithPosts(int count) => Store.inMemory()
    ..addBlog(
      Uri.parse('https://alice.example/feed'),
      ParsedFeed(
        title: 'Alice',
        siteUrl: null,
        posts: [
          for (var i = 0; i < count; i++)
            ParsedPost(
              guid: '$i',
              title: 'Post $i',
              url: null,
              published: DateTime.utc(2026, 12, 1 + i),
              html: '<p>The cat and the dog, $i.</p>',
            ),
        ],
      ),
    );

  test('embeds every post, more than one batch of them', () async {
    final store = storeWithPosts(11);
    final library = Library(store, modelFolder: model);
    addTearDown(library.dispose);
    await library.embedUnembedded();
    expect(store.unembeddedPosts('tiny test model'), isEmpty);
    expect(store.embeddings('tiny test model'), hasLength(11));
  });

  test('without a model, does nothing', () async {
    final store = storeWithPosts(2);
    final library = Library(store, modelFolder: '$model-missing');
    addTearDown(library.dispose);
    await library.embedUnembedded();
    expect(store.embeddings('tiny test model'), isEmpty);
  });

  test('closing while embedding stops cleanly', () async {
    final store = storeWithPosts(30);
    final library = Library(store, modelFolder: model);
    final embedding = library.embedUnembedded();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    library.dispose();
    await embedding;
  });

  test('with enough history: ranks, draws Picks, and notes unread posts', () async {
    final now = DateTime.now();
    final store = Store.inMemory();
    for (var blog = 0; blog < 3; blog++) {
      store.addBlog(
        Uri.parse('https://blog$blog.example/feed'),
        ParsedFeed(
          title: 'Blog $blog',
          siteUrl: null,
          posts: [
            for (var i = 0; i < 25; i++)
              ParsedPost(
                guid: '$i',
                title: 'Post $blog-$i about the ${blog == 0 ? 'cat' : 'dog'}',
                url: null,
                published: now.subtract(Duration(days: 40 - i)),
                html: '<p>The ${blog == 0 ? 'cat' : 'dog'} and the garden, part $i.</p>',
              ),
          ],
        ),
        now: now.subtract(const Duration(days: 41)),
      );
    }
    // Blog 0 you read through; the others you pass over. The newest post of
    // each is left unread.
    for (final blog in store.blogs()) {
      for (final post in store.postsOf(blog.id).skip(1)) {
        final at = post.published.add(const Duration(hours: 1));
        store.recordImpression(post.id, 0, at: at);
        if (blog.title == 'Blog 0') {
          store
            ..recordOpen(post.id, at: at.add(const Duration(minutes: 1)))
            ..recordDepth(post.id, 1, at: at)
            ..recordDwell(post.id, const Duration(minutes: 1), at: at);
        }
      }
    }
    final library = Library(store, modelFolder: model);
    addTearDown(library.dispose);
    await library.embedUnembedded();
    await library.refitRanking();
    expect(library.ranking, isNotNull);
    expect(store.adoptedFit(Library.rankerFit), isNotNull);

    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (library.picks.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // Blog 0's one unread post; the others' you pass over, so none of theirs.
    expect([for (final post in library.picks) post.blogTitle], ['Blog 0']);

    final unread = store.postsOf(store.blogs().first.id).first;
    expect(library.noteFor(unread), startsWith('≈ '));
    final read = store.postsOf(store.blogs().first.id).last;
    expect(library.noteFor(read), isNull);
  });
}
