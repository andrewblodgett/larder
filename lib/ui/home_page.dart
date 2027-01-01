/// Home: one short list a day of unread posts from every blog you follow, the
/// one you are most likely to want first (see core/home.dart). Before the
/// ranker has enough to go on, newest first. Each post says which blog it is
/// from and why it is there; clicking it reads it. A post you have opened stays where it is,
/// dimmed, until the next day, and the list says where it ends. One you turn
/// down gives its place to another.
///
/// It also notes which rows you have seen, and in which place (an
/// "impression"), so the ranker can tell a post you passed over from one you
/// never saw (PLAN.md §5, "Seen but never opened"). A row counts once it has
/// been in view for a moment, not as it flies past, and not before you have
/// moved the mouse over Home: Larder may have opened by itself, at login.
library;

import 'dart:async';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';
import 'column.dart';
import 'empty_page.dart';
import 'post_row.dart';
import 'turn_down_button.dart';

/// How long a row must be in view to count as seen.
const seenAfter = Duration(seconds: 1);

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

  /// Coming back to the window: start the day if it is a new one, and look
  /// again, as rows may have arrived while it was away.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        app.windowReturned();
        _look();
      },
    );
  }

  @override
  void dispose() {
    _looking?.cancel();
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

  /// Runs while the rows in view wait to count as seen.
  Timer? _looking;

  void _attend() {
    if (app.library.homeInUse) return;
    app.library.homeInUse = true;
    _look();
  }

  /// Notes the rows in view as seen, if they still are after [seenAfter].
  /// Called whenever what is in view may have changed, which starts the wait
  /// again.
  void _look() {
    _looking?.cancel();
    if (!mounted || !app.library.homeInUse) return;
    final before = {for (final (:post, place: _) in _inView()) post.id};
    if (before.isEmpty) return;
    _looking = Timer(seenAfter, () {
      if (!mounted) return;
      for (final (:post, :place) in _inView()) {
        if (before.contains(post.id)) app.library.markSeen(post, place);
      }
    });
  }

  /// The rows at least half in the window, with their places; none while
  /// Home is covered or the window is not in front.
  List<({Post post, int place})> _inView() {
    if (_covered || !_windowFocused) return const [];
    final viewport = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.attached) return const [];
    final window = viewport.localToGlobal(Offset.zero) & viewport.size;
    final rows = <({Post post, int place})>[];
    for (final (place, post) in _rows.indexed) {
      final row = _rowKeys[post.id]?.currentContext?.findRenderObject() as RenderBox?;
      if (row == null || !row.attached) continue;
      final box = row.localToGlobal(Offset.zero) & row.size;
      final inside = box.intersect(window);
      if (inside.height >= box.height / 2) rows.add((post: post, place: place));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final library = app.library;
      if (library.blogs.isEmpty) return EmptyPage(app: app);
      final paywalled = app.settings.lists.paywalled;
      _rows = [
        for (final post in library.home)
          if (paywalled || !post.paywalled) post,
      ];
      if (_rows.isEmpty) return _NothingOnHome(reach: app.settings.lists.homeReach);
      final onPage = {for (final post in _rows) post.id};
      _rowKeys.removeWhere((id, _) => !onPage.contains(id));
      // Look once this layout is on screen.
      WidgetsBinding.instance.addPostFrameCallback((_) => _look());
      return NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          _attend(); // scrolled with the keyboard, perhaps
          _look();
          return false;
        },
        child: Listener(
          key: _viewportKey,
          behavior: HitTestBehavior.translucent,
          onPointerHover: (_) => _attend(),
          onPointerDown: (_) => _attend(),
          onPointerSignal: (_) => _attend(),
          onPointerPanZoomStart: (_) => _attend(),
          child: ColumnPage(
            key: ValueKey(library.homeOrderNumber),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final post in _rows)
                  Opacity(
                    key: _rowKeys.putIfAbsent(post.id, GlobalKey.new),
                    opacity: library.isLeavingHome(post) ? 0.4 : 1,
                    child: PostRow(
                      post: post,
                      from: post.blogTitle,
                      reason: library.homeReasonFor(post),
                      minutes: library.readTime.minutes(post),
                      onOpen: () => app.openPost(post),
                      onOpenBehind: () => app.openPost(post, inBackground: true),
                      // A post you have read, you can rate.
                      trailing: post.read
                          ? const SizedBox(width: TurnDownButton.size)
                          : TurnDownButton(onTap: () => library.turnDown(post)),
                    ),
                  ),
                _EndOfHome(onBlogs: () => app.show(LarderPage.blogs)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The line under Home's last post: you are done.
class _EndOfHome extends StatelessWidget {
  const _EndOfHome({required this.onBlogs});

  /// Goes to the Blogs page.
  final VoidCallback onBlogs;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final small = look.type.small;
    // The size of the sentence it ends, and a color that sets it apart.
    final link = small.copyWith(color: look.isCosmic ? look.colors.accentText : look.colors.ink);
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Wrap(
        children: [
          Text("That's all for today. Every post is on ", style: small),
          TextLink('Blogs', style: link, onTap: onBlogs),
        ],
      ),
    );
  }
}

/// Home with nothing unread from as far back as it looks ([reach], a
/// setting).
class _NothingOnHome extends StatelessWidget {
  const _NothingOnHome({required this.reach});

  final Duration reach;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Text(
        'Nothing unread from the last ${reach.inDays} days. Every blog is on the Blogs page.',
        style: look.type.small,
      ),
    );
  }
}
