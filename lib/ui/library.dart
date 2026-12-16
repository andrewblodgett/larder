/// The app's view of its data: the blogs you follow and their posts, kept
/// fresh. Pages listen to it and redraw when it changes.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/discovery.dart';
import '../core/fetch.dart';
import '../core/refresh.dart';
import '../core/store.dart';

/// How often blogs are checked while the app is open.
const refreshEvery = Duration(minutes: 30);

class Library extends ChangeNotifier {
  Library(this.store, {Fetcher? fetcher}) : fetcher = fetcher ?? Fetcher() {
    _reload();
  }

  final Store store;
  final Fetcher fetcher;
  late final _refresher = Refresher(store, fetcher);
  Timer? _timer;

  List<Blog> get blogs => _blogs;
  List<Blog> _blogs = const [];

  List<Post> get posts => _posts;
  List<Post> _posts = const [];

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
      _reload();
    }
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
    _posts = store.recentPosts();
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
