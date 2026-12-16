/// Home: every blog you follow, each with its newest few posts (PLAN.md §4).
///
/// Blogs are in Home's order (see core/home.dart): pinned first, then by the
/// ranker's score (by when they last posted, until it has enough to go on),
/// held still while you look. Quiet blogs are not here, except for a post the
/// ranker expects you to like a lot.
/// Clicking a post reads it; clicking a blog's name opens its page.
///
/// It also notes which rows you have seen, and in which place (an
/// "impression"), so the ranker can tell a post you passed over from one you
/// never saw (PLAN.md §5, "Seen but never opened").
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'post_row.dart';
import 'typography.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.app});

  final AppState app;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// The window onto the page, to tell which rows are in it.
  final _viewportKey = GlobalKey();

  /// Each post row on the page, in order, by post id.
  final _rowKeys = <int, GlobalKey>{};

  /// The posts on the page, top to bottom: a row's place is its index here.
  var _rows = <Post>[];

  AppState get app => widget.app;

  /// Coming back to the window: look again, as rows may have arrived while
  /// it was away.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _noteSeen);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Whether the window has focus. Rows in a window behind others, or
  /// minimized, are not being seen.
  bool get _windowFocused {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// Whether a post or a blog's page is over Home, hiding it.
  bool get _covered => app.reading != null || app.blogPage != null;

  /// Notes the rows at least half in the window as seen.
  void _noteSeen() {
    if (!mounted || _covered || !_windowFocused) return;
    final viewport = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.attached) return;
    final window = viewport.localToGlobal(Offset.zero) & viewport.size;
    for (final (place, post) in _rows.indexed) {
      final row = _rowKeys[post.id]?.currentContext?.findRenderObject() as RenderBox?;
      if (row == null || !row.attached) continue;
      final box = row.localToGlobal(Offset.zero) & row.size;
      final inside = box.intersect(window);
      if (inside.height >= box.height / 2) app.library.markSeen(post, place);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final library = app.library;
      if (library.blogs.isEmpty) return EmptyPage(app: app);
      final shown = [
        for (final blog in library.home)
          if (library.homePostsOf(blog) case final posts when posts.isNotEmpty) (blog, posts),
      ];
      if (shown.isEmpty) return const _NothingOnHome();
      _rows = [for (final (_, posts) in shown) ...posts];
      final onPage = {for (final post in _rows) post.id};
      _rowKeys.removeWhere((id, _) => !onPage.contains(id));
      // Look once this layout is on screen.
      WidgetsBinding.instance.addPostFrameCallback((_) => _noteSeen());
      return NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          _noteSeen();
          return false;
        },
        child: KeyedSubtree(
          key: _viewportKey,
          child: ColumnPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (blog, posts) in shown)
                  _BlogGroup(
                    blog: blog,
                    posts: posts,
                    rowKey: (post) => _rowKeys.putIfAbsent(post.id, GlobalKey.new),
                    onOpenBlog: () => app.openBlog(blog.id),
                    onOpenPost: app.openPost,
                    minutes: library.readTime.minutes,
                  ),
              ],
            ),
          ),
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
    required this.rowKey,
    required this.onOpenBlog,
    required this.onOpenPost,
    required this.minutes,
  });

  final Blog blog;
  final List<Post> posts;

  /// The key for a post's row, by which Home finds it on screen.
  final Key Function(Post) rowKey;
  final VoidCallback onOpenBlog;
  final ValueChanged<Post> onOpenPost;

  /// The read time estimate of a post, in minutes.
  final int Function(Post) minutes;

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
          for (final post in posts)
            PostRow(
              key: rowKey(post),
              post: post,
              minutes: minutes(post),
              onOpen: () => onOpenPost(post),
            ),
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
