/// Milestone 1's page: the newest posts from every blog, in one plain list.
///
/// This is a stand-in. The 2nd law forbids a flat list of everything as the
/// home screen, and milestone 3 replaces it with Home (blogs, each with its
/// last few posts). Until the reader exists (milestone 2), a post opens in
/// your browser.
library;

import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/store.dart';
import '../platform/places.dart';
import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'widgets.dart';

class PostsPage extends StatelessWidget {
  const PostsPage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final posts = app.library.posts;
      if (posts.isEmpty) return EmptyPage(app: app);
      return ColumnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final post in posts) PostRow(post: post)],
        ),
      );
    },
  );
}

class PostRow extends StatelessWidget {
  const PostRow({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final url = post.url;
    return Clickable(
      onTap: url == null ? null : () => openInBrowser(url),
      builder: (context, hovered, focused) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              post.title,
              style: look.type.title.copyWith(
                decoration: hovered || focused ? TextDecoration.underline : null,
                decorationColor: look.colors.detail,
              ),
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: post.blogTitle),
                  TextSpan(
                    text: '   ${ago(post.published)}',
                    style: TextStyle(color: look.colors.faint),
                  ),
                ],
              ),
              style: look.type.caption,
            ),
          ],
        ),
      ),
    );
  }
}

/// What a library with no blogs in it shows: how to add one.
class EmptyPage extends StatelessWidget {
  const EmptyPage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Larder', style: look.type.display),
          const SizedBox(height: 12),
          Text('Nothing here yet.', style: look.type.caption),
          const SizedBox(height: 24),
          TextLink('Subscribe to a blog   Ctrl+L', onTap: app.openSubscribe),
        ],
      ),
    );
  }
}
