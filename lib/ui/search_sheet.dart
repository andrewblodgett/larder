/// Search (Ctrl+P), as one picker: blogs whose names start the way you type,
/// then posts with your words in them, then, once typing pauses, posts
/// closest in meaning to what you typed (when this build has the model).
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';
import 'picker.dart';

/// How many blogs the search lists at most, above the posts.
const _blogRows = 5;

/// One thing search found.
sealed class Found {
  const Found();
}

class FoundBlog extends Found {
  const FoundBlog(this.blog);

  final Blog blog;

  @override
  bool operator ==(Object other) => other is FoundBlog && other.blog.id == blog.id;

  @override
  int get hashCode => Object.hash(FoundBlog, blog.id);
}

class FoundPost extends Found {
  const FoundPost(this.post);

  final Post post;

  @override
  bool operator ==(Object other) => other is FoundPost && other.post.id == post.id;

  @override
  int get hashCode => Object.hash(FoundPost, post.id);
}

class SearchSheet extends StatelessWidget {
  const SearchSheet({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final library = app.library;
    return Picker<Found>(
      hint: 'Search: a blog’s name, words from a post, or what it is about',
      itemsFor: (query) => [
        for (final blog in library.searchBlogs(query).take(_blogRows))
          PickerItem(FoundBlog(blog), blog.title, detail: 'blog'),
        for (final found in library.searchText(query))
          PickerItem(
            FoundPost(found.post),
            found.post.title,
            detail: found.post.blogTitle,
            preview: found.snippet,
            spans: found.spans,
          ),
      ],
      laterItemsFor: (query) async => [
        for (final post in await library.searchMeaning(query))
          PickerItem(
            FoundPost(post),
            post.title,
            detail: post.blogTitle,
            preview: 'close in meaning',
          ),
      ],
      onPick: (found) {
        app.closeSheet();
        switch (found) {
          case FoundBlog(:final blog):
            app.openBlog(blog.id);
          case FoundPost(:final post):
            app.openPost(post);
        }
      },
      onDismiss: app.closeSheet,
      empty: 'Nothing found yet.',
    );
  }
}
