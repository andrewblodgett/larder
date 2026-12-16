/// Every blog you follow, grouped by how much of it you read (see
/// core/buckets.dart) and alphabetical within each group, with when it last
/// posted in place of an unread count, and its level. Pointing at a blog
/// shows the levels to choose from; clicking its name opens its page. A blog
/// whose refresh keeps failing says so in one faint line (the whole reason is
/// on its page).
library;

import 'package:flutter/widgets.dart';

import '../core/buckets.dart';
import '../core/dates.dart';
import '../core/store.dart';
import 'app_state.dart';
import 'column.dart';
import 'home_page.dart' show EmptyPage;
import 'level_choice.dart';
import 'look.dart';
import 'typography.dart';
import 'widgets.dart';

class BlogsPage extends StatelessWidget {
  const BlogsPage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final library = app.library;
      if (library.blogs.isEmpty) return EmptyPage(app: app);
      final look = Look.of(context);
      final groups = {
        for (final bucket in ReadingBucket.values)
          bucket: [
            for (final blog in library.blogs)
              if (library.buckets[blog.id] == bucket) blog,
          ],
      };
      return ColumnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: bucket, value: blogs) in groups.entries)
              if (blogs.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 4),
                  child: CapsText(bucket.title, style: look.type.caps),
                ),
                for (final blog in blogs)
                  _BlogRow(
                    key: ValueKey(blog.id),
                    blog: blog,
                    onOpen: () => app.openBlog(blog.id),
                    onLevel: (level) => library.setLevel(blog.id, level),
                  ),
                const SizedBox(height: 18),
              ],
          ],
        ),
      );
    },
  );
}

/// "last posted 3 days ago", or that it has not.
String lastPosted(Blog blog) {
  final last = blog.lastPost;
  return last == null ? 'no posts yet' : 'last posted ${ago(last)}';
}

class _BlogRow extends StatefulWidget {
  const _BlogRow({super.key, required this.blog, required this.onOpen, required this.onLevel});

  final Blog blog;
  final VoidCallback onOpen;
  final ValueChanged<Level> onLevel;

  @override
  State<_BlogRow> createState() => _BlogRowState();
}

class _BlogRowState extends State<_BlogRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final blog = widget.blog;
    final level = blog.level == Level.normal ? '' : '  ·  ${levelName(blog.level)}';
    // The choice of level shows only while you point at the row or are on it
    // with the keyboard, to keep the list quiet.
    final choosing = _hovered || _focused;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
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
                      style: look.type.title.copyWith(color: look.colors.ink),
                      onTap: widget.onOpen,
                    ),
                    Text('${lastPosted(blog)}$level', style: look.type.caption),
                    if (blog.error != null)
                      Text(
                        'Could not check it: ${blog.error}',
                        style: look.type.caption.copyWith(color: look.colors.faint),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Visibility.maintain(
                  visible: choosing,
                  child: LevelChoice(level: blog.level, onChanged: widget.onLevel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
