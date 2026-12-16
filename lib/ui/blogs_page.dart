/// Blogs: every blog you follow, each with its newest posts (PLAN.md §4).
///
/// Pinned blogs first, then the rest by when they last posted, and Quiet ones
/// together at the end, so a glance shows what each blog has been up to.
/// Pointing at a blog's name shows its level to change; clicking the name
/// opens its page, with every post it has published. A blog whose refresh
/// keeps failing says so in one faint line (the whole reason is on its page).
library;

import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/store.dart';
import 'app_state.dart';
import 'column.dart';
import 'level_choice.dart';
import 'look.dart';
import 'post_row.dart';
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
      final ordered = blogsInOrder(library.blogs);
      final loud = [
        for (final blog in ordered)
          if (blog.level != Level.quiet) blog,
      ];
      final quiet = [
        for (final blog in ordered)
          if (blog.level == Level.quiet) blog,
      ];
      final lists = app.settings.lists;
      Widget group(Blog blog) => _BlogGroup(
        key: ValueKey(blog.id),
        blog: blog,
        posts: [
          for (final post in library.latest[blog.id] ?? const <Post>[])
            if ((lists.readOnBlogs || !post.read) && (lists.paywalled || !post.paywalled)) post,
        ].take(lists.postsPerBlog).toList(),
        app: app,
      );
      final quietNote = Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 18),
        child: Text(
          'Quiet: off Home, except for a post Larder is sure you will like.',
          style: look.type.small,
        ),
      );
      // Built as they scroll into view: with hundreds of blogs, most are
      // off screen.
      final items = <Widget Function()>[
        for (final blog in loud) () => group(blog),
        if (quiet.isNotEmpty) () => quietNote,
        for (final blog in quiet) () => group(blog),
      ];
      return ColumnPage.list(
        itemCount: items.length,
        itemBuilder: (context, index) => items[index](),
      );
    },
  );
}

/// Pinned blogs first, then by their newest post (blogs with none last,
/// alphabetically).
List<Blog> blogsInOrder(List<Blog> blogs) {
  int pinned(Blog blog) => blog.level == Level.pinned ? 0 : 1;
  return [...blogs]..sort((a, b) {
    final byLevel = pinned(a).compareTo(pinned(b));
    if (byLevel != 0) return byLevel;
    final (la, lb) = (a.lastPost, b.lastPost);
    if (la == null && lb == null) return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (la == null) return 1;
    if (lb == null) return -1;
    return lb.compareTo(la);
  });
}

/// "last posted 3 days ago", or that it has not.
String lastPosted(Blog blog) {
  final last = blog.lastPost;
  return last == null ? 'no posts yet' : 'last posted ${ago(last)}';
}

/// One blog: its name (and, while pointed at, its level to change), then its
/// newest posts.
class _BlogGroup extends StatefulWidget {
  const _BlogGroup({super.key, required this.blog, required this.posts, required this.app});

  final Blog blog;
  final List<Post> posts;
  final AppState app;

  @override
  State<_BlogGroup> createState() => _BlogGroupState();
}

class _BlogGroupState extends State<_BlogGroup> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final blog = widget.blog;
    final app = widget.app;
    // The choice of level shows only while you point at the blog or are on
    // it with the keyboard, to keep the page quiet.
    final choosing = _hovered || _focused;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Clickable(
                    onTap: () => app.openBlog(blog.id),
                    builder: (context, hovered, focused) => CapsText(
                      blog.title,
                      style: look.type.caps.copyWith(
                        color: hovered || focused ? look.colors.ink : look.colors.detail,
                      ),
                    ),
                  ),
                  if (blog.level == Level.pinned && !choosing)
                    Text('   ·  pinned', style: look.type.small),
                  const Spacer(),
                  Visibility.maintain(
                    visible: choosing,
                    child: LevelChoice(
                      level: blog.level,
                      onChanged: (level) => app.library.setLevel(blog.id, level),
                    ),
                  ),
                ],
              ),
              if (blog.error != null)
                Text(
                  'Could not check it: ${blog.error}',
                  style: look.type.small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              const SizedBox(height: 4),
              if (widget.posts.isEmpty)
                Text(
                  app.settings.lists.readOnBlogs ? 'No posts yet.' : 'Nothing unread.',
                  style: look.type.small,
                ),
              for (final post in widget.posts)
                PostRow(
                  post: post,
                  minutes: app.library.readTime.minutes(post),
                  onOpen: () => app.openPost(post),
                  onOpenBehind: () => app.openPost(post, inBackground: true),
                ),
            ],
          ),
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
          Text('Larder', style: look.type.pageTitle),
          const SizedBox(height: 12),
          Text('Nothing here yet.', style: look.type.small),
          const SizedBox(height: 24),
          TextLink('Subscribe to a blog   Ctrl+L', onTap: app.openSubscribe),
        ],
      ),
    );
  }
}
