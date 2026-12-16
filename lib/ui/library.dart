/// The app's view of its data: the blogs you follow and their posts, kept
/// fresh. Pages listen to it and redraw when it changes.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../core/buckets.dart';
import '../core/counts.dart';
import '../core/discovery.dart';
import '../core/fetch.dart';
import '../core/home.dart';
import '../core/read_time.dart';
import '../core/refresh.dart';
import '../core/store.dart';

/// How often blogs are checked while the app is open.
const refreshEvery = Duration(minutes: 30);

/// How old Home's order may get before coming back to Home retakes it.
const homeOrderLasts = Duration(hours: 1);

/// Counts each post's content on another isolate. A top-level function, so the
/// closure sent there holds only the posts. A post the converter cannot read
/// counts as plain prose, so it is not tried again every time.
Future<Map<int, ContentCounts>> _countInBackground(List<({int id, String html, Uri? url})> posts) =>
    Isolate.run(
      () => {
        for (final post in posts)
          post.id:
              countSafely(post.html, post.url ?? Uri.parse('https://localhost/')) ??
              ContentCounts.none,
      },
    );

/// Fits the read time model on another isolate (it takes up to half a second
/// with years of reading). Top-level, so the closure holds only the data.
Future<ReadTimeModel> _fitInBackground(List<ReadingRecord> records, ReadTimeModel current) =>
    Isolate.run(() => ReadTimeModel.fit(records, current: current));

class Library extends ChangeNotifier {
  Library(this.store, {Fetcher? fetcher})
    : fetcher = fetcher ?? Fetcher(),
      _order = HomeOrder.take(store.blogs()),
      _readTime = switch (store.adoptedFit(readTimeFit)) {
        final String json => ReadTimeModel.fromJson(json),
        null => ReadTimeModel.prior(),
      } {
    _reload();
  }

  /// The name the read time model's fits are kept under.
  static const readTimeFit = 'read time';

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

  /// Each blog's group on the Blogs page, by blog id.
  Map<int, ReadingBucket> get buckets => _buckets;
  Map<int, ReadingBucket> _buckets = const {};

  /// Each blog's newest few posts, by blog id.
  Map<int, List<Post>> get latest => _latest;
  Map<int, List<Post>> _latest = const {};

  /// How long posts take you to read.
  ReadTimeModel get readTime => _readTime;
  ReadTimeModel _readTime;

  /// Whether the check of every blog that starts with the app has finished.
  bool _checkedAtStart = false;

  bool get refreshing => _refreshing;
  bool _refreshing = false;

  /// Refresh now, then every [refreshEvery].
  void startRefreshing() {
    unawaited(countUncounted());
    unawaited(refitReadTime());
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
        // Still the same visit to Home: rows seen stay seen.
        _takeHomeOrder(newVisit: false);
      }
      _reload();
    }
  }

  /// Counts the content of posts saved without counts (by subscribing, or by
  /// a version of Larder from before counting), a batch at a time.
  Future<void> countUncounted() async {
    if (_counting) return;
    _counting = true;
    try {
      while (true) {
        final batch = store.uncountedPosts(limit: 100);
        if (batch.isEmpty) break;
        final counts = await _countInBackground(batch);
        if (_disposed) return; // the store closed while counting
        store.saveCounts(counts);
      }
    } finally {
      _counting = false;
    }
    _reload();
  }

  bool _counting = false;

  /// Fits the read time model again if you have read a post through since
  /// the last fit. Called when the app starts and when you leave a post.
  Future<void> refitReadTime() async {
    if (_fitting || _disposed) return;
    final records = store.readingRecords();
    final readThrough = records.where((r) => r.depth >= readTimeThrough).length;
    if (readThrough == _readThroughAtFit) return;
    _fitting = true;
    try {
      final model = await _fitInBackground(records, _readTime);
      if (_disposed) return;
      _readTime = model;
      _readThroughAtFit = readThrough;
      store.saveFit(readTimeFit, model.toJson());
      notifyListeners();
    } finally {
      _fitting = false;
    }
  }

  bool _fitting = false;

  /// How many posts had been read through when the model was last fitted, so
  /// an unchanged count skips the fit. Unknown (null) until the first.
  int? _readThroughAtFit;

  /// Takes Home's order again if it is old. Called when you come back to
  /// Home, never while you are looking at it.
  void retakeHomeOrderIfOld() {
    if (!_order.olderThan(homeOrderLasts)) return;
    _takeHomeOrder();
    _reload();
  }

  void _takeHomeOrder({bool newVisit = true}) {
    _order = HomeOrder.take(store.blogs());
    if (newVisit) _seenInThisOrder.clear();
  }

  void setLevel(int blogId, Level level) {
    store.setLevel(blogId, level);
    _reload();
  }

  /// Records that [post]'s row was seen on Home, in [place] (0 at the top).
  /// Once per post for each visit (the app opening, or coming back to Home
  /// after its order was retaken): a post seen again in the same visit adds
  /// nothing new about how its place draws the eye.
  void markSeen(Post post, int place) {
    if (_disposed || !_seenInThisOrder.add(post.id)) return;
    store.recordImpression(post.id, place);
  }

  final _seenInThisOrder = <int>{};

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
    unawaited(countUncounted());
    return found.feed.title;
  }

  void unsubscribe(int blogId) {
    store.removeBlog(blogId);
    _reload();
  }

  void _reload() {
    // A refresh or count still under way when the app closed.
    if (_disposed) return;
    _blogs = store.blogs();
    _latest = store.latestPosts();
    final now = DateTime.now();
    final reading = store.readingByBlog(now.subtract(bucketWindow));
    _buckets = {
      for (final blog in _blogs)
        blog.id: bucketOf(
          published: reading[blog.id]?.published ?? 0,
          opened: reading[blog.id]?.opened ?? 0,
          followed: blog.followed,
          now: now,
        ),
    };
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    fetcher.close();
    store.close();
    super.dispose();
  }
}
