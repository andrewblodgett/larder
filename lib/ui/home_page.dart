/// Home: every blog you follow, each with its newest few posts (PLAN.md §4).
///
/// Blogs are in Home's order (see core/home.dart): pinned first, then by when
/// they last posted, held still while you look. Quiet blogs are not here.
/// Clicking a post reads it; clicking a blog's name opens its page.
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'post_row.dart';
import 'typography.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final library = app.library;
      if (library.blogs.isEmpty) return EmptyPage(app: app);
      final shown = [
        for (final blog in library.home)
          if (library.latest[blog.id] case final posts? when posts.isNotEmpty) (blog, posts),
      ];
      if (shown.isEmpty) return const _NothingOnHome();
      return ColumnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (blog, posts) in shown)
              _BlogGroup(
                blog: blog,
                posts: posts,
                onOpenBlog: () => app.openBlog(blog.id),
                onOpenPost: app.openPost,
              ),
          ],
        ),
      );
    },
  );
}

/// One blog on Home: its name, then its newest posts.
class _BlogGroup extends StatelessWidget {
  const _BlogGroup({
    required this.blog,
    required this.posts,
    required this.onOpenBlog,
    required this.onOpenPost,
  });

  final Blog blog;
  final List<Post> posts;
  final VoidCallback onOpenBlog;
  final ValueChanged<Post> onOpenPost;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Clickable(
            onTap: onOpenBlog,
            builder: (context, hovered, focused) => CapsText(
              blog.title,
              style: look.type.caps.copyWith(
                color: hovered || focused ? look.colors.ink : look.colors.detail,
              ),
            ),
          ),
          const SizedBox(height: 4),
          for (final post in posts) PostRow(post: post, onOpen: () => onOpenPost(post)),
        ],
      ),
    );
  }
}

/// Home when every blog is Quiet or has not posted yet.
class _NothingOnHome extends StatelessWidget {
  const _NothingOnHome();

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Text(
        'Nothing to show here yet. Every blog is on the Blogs page.',
        style: look.type.caption,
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
