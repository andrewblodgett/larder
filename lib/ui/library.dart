/// The app's view of its data: the blogs you follow and their posts, kept
/// fresh. Pages listen to it and redraw when it changes.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/discovery.dart';
import '../core/fetch.dart';
import '../core/home.dart';
import '../core/refresh.dart';
import '../core/store.dart';

/// How often blogs are checked while the app is open.
const refreshEvery = Duration(minutes: 30);

/// How old Home's order may get before coming back to Home retakes it.
const homeOrderLasts = Duration(hours: 1);

class Library extends ChangeNotifier {
  Library(this.store, {Fetcher? fetcher})
    : fetcher = fetcher ?? Fetcher(),
      _order = HomeOrder.take(store.blogs()) {
    _reload();
  }

  final Store store;
  final Fetcher fetcher;
  late final _refresher = Refresher(store, fetcher);
  Timer? _timer;

  /// Every blog, alphabetical.
  List<Blog> get blogs => _blogs;
  List<Blog> _blogs = const [];

  /// The blogs on Home, in Home's order.
  List<Blog> get home => _order.arrange(_blogs);
  HomeOrder _order;

  /// Each blog's newest few posts, by blog id.
  Map<int, List<Post>> get latest => _latest;
  Map<int, List<Post>> _latest = const {};

  /// Whether the check of every blog that starts with the app has finished.
  bool _checkedAtStart = false;

  bool get refreshing => _refreshing;
  bool _refreshing = false;

  /// Refresh now, then every [refreshEvery].
  void startRefreshing() {
    unawaited(refresh());
    _timer ??= Timer.periodic(refreshEvery, (_) => refresh());
  }

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    notifyListeners();
    try {
      await _refresher.refreshAll(onProgress: _reload);
    } finally {
      _refreshing = false;
      // Home's order is taken again once, when the app has caught up on what
      // was posted while it was closed.
      if (!_checkedAtStart) {
        _checkedAtStart = true;
        _order = HomeOrder.take(store.blogs());
      }
      _reload();
    }
  }

  /// Takes Home's order again if it is old. Called when you come back to
  /// Home, never while you are looking at it.
  void retakeHomeOrderIfOld() {
    if (!_order.olderThan(homeOrderLasts)) return;
    _order = HomeOrder.take(store.blogs());
    _reload();
  }

  void setLevel(int blogId, Level level) {
    store.setLevel(blogId, level);
    _reload();
  }

  /// Records that [post] was opened, so it shows as read.
  void markOpened(Post post) {
    store.recordOpen(post.id);
    _reload();
  }

  /// Finds the feed behind [address] and follows it. Returns the blog's name.
  /// Throws [DiscoveryError] with a sentence to show if it cannot.
  Future<String> subscribe(String address) async {
    final found = await discoverFeed(fetcher, address);
    store.addBlog(found.feedUrl, found.feed, etag: found.etag, lastModified: found.lastModified);
    _reload();
    return found.feed.title;
  }

  void unsubscribe(int blogId) {
    store.removeBlog(blogId);
    _reload();
  }

  void _reload() {
    _blogs = store.blogs();
    _latest = store.latestPosts();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    fetcher.close();
    store.close();
    super.dispose();
  }
}
