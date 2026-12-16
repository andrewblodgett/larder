/// Every blog you follow, alphabetical, with when it last posted in place of
/// an unread count. A blog whose refresh keeps failing says why here, and
/// nowhere else.
///
/// Milestone 3 adds buckets and subscription levels; for now this is where a
/// blog is unsubscribed.
library;

import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/store.dart';
import '../platform/places.dart';
import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'posts_page.dart' show EmptyPage;
import 'widgets.dart';

class BlogsPage extends StatelessWidget {
  const BlogsPage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final blogs = app.library.blogs;
      if (blogs.isEmpty) return EmptyPage(app: app);
      return ColumnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final blog in blogs)
              _BlogRow(blog: blog, onUnsubscribe: () => app.library.unsubscribe(blog.id)),
          ],
        ),
      );
    },
  );
}

class _BlogRow extends StatefulWidget {
  const _BlogRow({required this.blog, required this.onUnsubscribe});

  final Blog blog;
  final VoidCallback onUnsubscribe;

  @override
  State<_BlogRow> createState() => _BlogRowState();
}

class _BlogRowState extends State<_BlogRow> {
  bool _hovered = false;

  /// Unsubscribing has no undo, so the first click only asks.
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final blog = widget.blog;
    final lastPost = blog.lastPost;
    final site = blog.siteUrl;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _confirming = false;
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextLink(
                    blog.title,
                    style: look.type.title,
                    onTap: site == null ? null : () => openInBrowser(site),
                  ),
                  Text(
                    lastPost == null ? 'no posts yet' : 'last posted ${ago(lastPost)}',
                    style: look.type.caption,
                  ),
                  if (blog.error != null)
                    Text(
                      'Could not check it: ${blog.error}',
                      style: look.type.caption.copyWith(color: look.colors.faint),
                    ),
                ],
              ),
            ),
            // Only shown while the pointer is on the row, to keep the list quiet.
            Opacity(
              opacity: _hovered ? 1 : 0,
              child: TextLink(
                _confirming ? 'Click again to unsubscribe' : 'Unsubscribe',
                style: look.type.caption.copyWith(color: _confirming ? look.colors.ink : null),
                onTap: _confirming
                    ? widget.onUnsubscribe
                    : () => setState(() => _confirming = true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
