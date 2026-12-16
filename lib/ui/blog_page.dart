/// One blog's own page: every post it has published since you followed it
/// (and whatever its feed held then), newest first, with its level, its
/// site, why it cannot be checked if it cannot, and unsubscribing.
///
/// Later (milestone 5) each post here also shows its predicted stars, and a
/// post the ranker pushed down says why.
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import '../platform/places.dart';
import 'app_state.dart';
import 'blogs_page.dart' show lastPosted;
import 'column.dart';
import 'level_choice.dart';
import 'look.dart';
import 'post_row.dart';
import 'widgets.dart';

class BlogPage extends StatelessWidget {
  const BlogPage({super.key, required this.app, required this.blogId});

  final AppState app;
  final int blogId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final store = app.library.store;
      final blog = store.blog(blogId);
      // Unsubscribed (here or elsewhere): nothing left to show.
      if (blog == null) return const SizedBox.shrink();
      final posts = store.postsOf(blogId);
      final look = Look.of(context);
      final header = Padding(
        padding: const EdgeInsets.only(bottom: 28),
        child: _Header(
          blog: blog,
          onLevel: (level) => app.library.setLevel(blog.id, level),
          onUnsubscribe: () => app.unsubscribe(blog.id),
        ),
      );
      // The header, then each post; built as they scroll into view.
      return ColumnPage.list(
        itemCount: 1 + (posts.isEmpty ? 1 : posts.length),
        itemBuilder: (context, index) {
          if (index == 0) return header;
          if (posts.isEmpty) return Text('No posts yet.', style: look.type.caption);
          final post = posts[index - 1];
          return PostRow(
            post: post,
            minutes: app.library.readTime.minutes(post),
            note: app.library.noteFor(post),
            onOpen: () => app.openPost(post),
            onOpenBehind: () => app.openPost(post, inBackground: true),
          );
        },
      );
    },
  );
}

class _Header extends StatefulWidget {
  const _Header({required this.blog, required this.onLevel, required this.onUnsubscribe});

  final Blog blog;
  final ValueChanged<Level> onLevel;
  final VoidCallback onUnsubscribe;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  /// Unsubscribing has no undo, so the first click only asks.
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final blog = widget.blog;
    final site = blog.siteUrl;
    final quiet = look.type.caption.copyWith(color: look.colors.faint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(blog.title, style: look.type.heading),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(lastPosted(blog), style: look.type.caption),
            if (site != null) TextLink('Website', style: quiet, onTap: () => openInBrowser(site)),
            MouseRegion(
              onExit: (_) => setState(() => _confirming = false),
              child: TextLink(
                _confirming ? 'Click again to unsubscribe' : 'Unsubscribe',
                style: _confirming ? quiet.copyWith(color: look.colors.ink) : quiet,
                onTap: _confirming
                    ? widget.onUnsubscribe
                    : () => setState(() => _confirming = true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LevelChoice(level: blog.level, onChanged: widget.onLevel),
        if (blog.error != null) ...[
          const SizedBox(height: 10),
          Text('Could not check it: ${blog.error}', style: quiet),
        ],
      ],
    );
  }
}
