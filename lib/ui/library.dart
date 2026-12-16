/// The app's view of its data: the blogs you follow and their posts, kept
/// fresh. Pages listen to it and redraw when it changes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/buckets.dart';
import '../core/counts.dart';
import '../core/discovery.dart';
import '../core/embedding_workers.dart';
import '../core/features.dart';
import '../core/fetch.dart';
import '../core/home.dart';
import '../core/meaning.dart';
import '../core/ranker.dart';
import '../core/ranking.dart';
import '../core/read_time.dart';
import '../core/reasons.dart';
import '../core/refresh.dart';
import '../core/store.dart';
import '../core/value.dart';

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

/// Fits the ranker on another isolate: seconds of arithmetic with years of
/// reading. Top-level, so the closure holds only the data.
Future<Ranking?> _rankInBackground({
  required List<PostHistory> history,
  required List<PostFacts> posts,
  required ReadTimeModel readTime,
  required List<int> candidates,
  required DateTime now,
}) => Isolate.run(
  () => Ranking.fit(
    history: history,
    posts: posts,
    readTime: readTime,
    candidates: candidates,
    now: now,
  ),
);

/// Draws Picks on another isolate: every candidate is scored afresh under the
/// drawn weights, too many to do between frames.
Future<List<int>> _drawPicksInBackground(Ranking ranking, List<PostFacts> candidates, int seed) =>
    Isolate.run(() => ranking.picks(candidates, math.Random(seed)));

class Library extends ChangeNotifier {
  Library(this.store, {Fetcher? fetcher, this.modelFolder})
    : fetcher = fetcher ?? Fetcher(),
      _order = HomeOrder.take(store.blogs()),
      _readTime = switch (store.adoptedFit(readTimeFit)) {
        final String json => ReadTimeModel.fromJson(json),
        null => ReadTimeModel.prior(),
      } {
    _reload();
  }

  /// The names the models' fits are kept under.
  static const readTimeFit = 'read time', rankerFit = 'ranker';

  final Store store;
  final Fetcher fetcher;

  /// Where the embedding model is, if this build has one.
  final String? modelFolder;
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

  /// The posts Home shows for [blog]: its newest few, or for a Quiet blog
  /// only those that come through.
  List<Post> homePostsOf(Blog blog) {
    final posts = _latest[blog.id] ?? const <Post>[];
    final through = _order.throughQuiet[blog.id];
    if (blog.level != Level.quiet || through == null) return posts;
    return [
      for (final post in posts)
        if (through.contains(post.id)) post,
    ];
  }

  /// What the ranker learned, or null until it has enough to go on (Home is
  /// then newest first, and Picks hidden).
  Ranking? get ranking => _ranking;
  Ranking? _ranking;

  /// The posts on Picks, best first under this visit's draw.
  List<Post> get picks => _picks;
  List<Post> _picks = const [];
  List<int> _pickIds = const [];

  /// How long posts take you to read.
  ReadTimeModel get readTime => _readTime;
  ReadTimeModel _readTime;

  /// Whether the check of every blog that starts with the app has finished.
  bool _checkedAtStart = false;

  /// The read time and ranker fits that start with the app.
  Future<void>? _firstFit;

  bool get refreshing => _refreshing;
  bool _refreshing = false;

  /// Refresh now, then every [refreshEvery].
  void startRefreshing() {
    unawaited(countUncounted());
    unawaited(embedUnembedded());
    _firstFit = refitReadTime()
        .then((_) => refitRanking())
        .catchError((Object error) => debugPrint('fitting at start failed: $error'));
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
        // With the ranker's first fit, if it is not done yet.
        await _firstFit;
        // Still the same visit to Home: rows seen stay seen.
        _takeHomeOrder(newVisit: false);
      }
      _reload();
      unawaited(embedUnembedded());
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

  /// Embeds posts not yet embedded with this build's model, newest first, a
  /// few at a time on the background workers (started the first time).
  /// Without a model it does nothing.
  Future<void> embedUnembedded() async {
    if (_embedding || _disposed) return;
    final workers = await _startWorkers();
    if (workers == null) return;
    _embedding = true;
    var embedded = 0;
    try {
      while (!_disposed) {
        final batch = store.unembeddedPosts(workers.modelName, limit: 8);
        if (batch.isEmpty) break;
        await Future.wait([
          for (final post in batch) _embedOne(workers, post.id, post.title, post.html),
        ]);
        embedded += batch.length;
      }
    } on WorkersStopped catch (error) {
      // Closed with the app, or a worker died: the posts left are tried
      // again next time Larder starts.
      if (!_disposed) debugPrint('embedding stopped: $error');
    } finally {
      _embedding = false;
    }
    // What posts are about changes the ranker's features: fit again with them.
    if (embedded > 0 && !_disposed) unawaited(refitRanking());
  }

  bool _embedding = false;

  Future<void> _embedOne(EmbeddingWorkers workers, int id, String title, String html) async {
    try {
      final vectors = await workers.embed(title, html);
      if (_disposed) return;
      store.saveEmbedding(id, workers.modelName, title: vectors.title, body: vectors.body);
    } on EmbeddingFailed catch (error) {
      if (_disposed) return;
      // Saved without vectors, so it is not tried again with this model.
      debugPrint('post $id: $error');
      store.saveEmbedding(id, workers.modelName);
    }
  }

  /// The workers, started the first time they are needed; null without a
  /// model, or if it would not load (said once, in the log).
  Future<EmbeddingWorkers?> _startWorkers() {
    final folder = modelFolder;
    if (folder == null || !Embedder.isIn(folder)) return Future.value(null);
    return _workers ??= EmbeddingWorkers.start(folder).then<EmbeddingWorkers?>(
      (workers) {
        if (_disposed) workers.close();
        _modelName = workers.modelName;
        return _disposed ? null : workers;
      },
      onError: (Object error) {
        debugPrint('the embedding model would not load: $error');
        return null;
      },
    );
  }

  Future<EmbeddingWorkers?>? _workers;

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

  /// Fits the ranker on everything you have done, in the background, and
  /// keeps the fit (and records it, with how it did on held-out posts). Called
  /// when the app starts, after posts are embedded, and when Home's order is
  /// retaken; a fit asked for while one runs follows it.
  Future<void> refitRanking() async {
    if (_disposed) return;
    if (_rankingFit != null) {
      _fitAgain = true;
      return _rankingFit;
    }
    _rankingFit = _fitRanking();
    try {
      await _rankingFit;
    } finally {
      _rankingFit = null;
    }
    if (_fitAgain && !_disposed) {
      _fitAgain = false;
      await refitRanking();
    }
  }

  Future<void>? _rankingFit;
  bool _fitAgain = false;

  /// When the ranker was last fitted.
  DateTime? _rankedAt;

  Future<void> _fitRanking() async {
    final model = (await _startWorkers())?.modelName;
    if (_disposed) return;
    final now = DateTime.now();
    final candidates = [
      for (final posts in store.latestPosts().values)
        for (final post in posts) post.id,
      ...store.unreadSince(now.subtract(picksSpan)),
    ];
    try {
      final ranking = await _rankInBackground(
        history: store.histories(),
        posts: store.postFacts(model: model),
        readTime: _readTime,
        candidates: candidates,
        now: now,
      );
      if (_disposed) return;
      final first = _ranking == null;
      _rankedAt = now;
      _ranking = ranking;
      if (ranking != null) {
        store.saveFit(rankerFit, ranking.ranker.describe(), heldOut: jsonEncode(ranking.report));
        // Picks appears with the first fit; it needs something to show.
        if (first) unawaited(_drawPicks(ranking, now));
      }
      notifyListeners();
    } catch (error, stack) {
      // A bug in the ranker should not take the app with it: Home goes on in
      // its last order.
      debugPrint('the ranker could not be fitted: $error\n$stack');
    }
  }

  /// Takes Home's order again if it is old. Called when you come back to
  /// Home, never while you are looking at it.
  void retakeHomeOrderIfOld() {
    if (!_order.olderThan(homeOrderLasts)) return;
    _takeHomeOrder();
    _reload();
    // For the next time: the fit takes a few seconds, and Home is not
    // reordered while you look at it.
    final rankedAt = _rankedAt;
    if (rankedAt == null || DateTime.now().difference(rankedAt) > homeOrderLasts) {
      unawaited(refitRanking());
    }
  }

  /// Takes Home's order from the ranker's blog scores (newest first without
  /// a ranker), and draws Picks again.
  void _takeHomeOrder({bool newVisit = true}) {
    final blogs = store.blogs();
    final ranking = _ranking;
    if (ranking == null) {
      _order = HomeOrder.take(blogs);
      _pickIds = const [];
    } else {
      final now = DateTime.now();
      final latest = store.latestPosts();
      final facts = _factsOf([
        for (final posts in latest.values)
          for (final post in posts) post.id,
      ]);
      final through = <int, Set<int>>{};
      final byId = {
        for (final posts in latest.values)
          for (final post in posts) post.id: post,
      };
      for (final id in ranking.throughQuiet(blogs, latest, facts)) {
        (through[byId[id]!.blogId] ??= {}).add(id);
      }
      _order = HomeOrder.take(
        blogs,
        scores: ranking.blogScores(latest, facts, now: now),
        throughQuiet: through,
        now: now,
      );
      unawaited(_drawPicks(ranking, now));
    }
    if (newVisit) _seenInThisOrder.clear();
  }

  Map<int, PostFacts> _factsOf(List<int> ids) => {
    for (final post in store.postFacts(model: _modelName, ids: ids)) post.id: post,
  };

  /// The model whose vectors the ranker reads, once the workers are up.
  String? _modelName;

  Future<void> _drawPicks(Ranking ranking, DateTime now) async {
    final candidates = store.postFacts(
      model: _modelName,
      ids: store.unreadSince(now.subtract(picksSpan)),
    );
    final ids = await _drawPicksInBackground(ranking, candidates, now.millisecondsSinceEpoch);
    if (_disposed) return;
    _pickIds = ids;
    _reload();
  }

  /// The blog page's note under an unread post: the stars the ranker
  /// expects, and why if one reason stands out. Null for a post you have
  /// opened, or before the ranker has enough to go on.
  String? noteFor(Post post) {
    final prediction = post.read ? null : predictionFor(post);
    if (prediction == null) return null;
    return note(
      prediction,
      closest: switch (prediction.closest) {
        final id? => _neighbour(id),
        null => null,
      },
    );
  }

  Neighbour? _neighbour(int postId) {
    final post = store.post(postId);
    if (post == null) return null;
    final stars = store.rating(postId);
    return Neighbour(
      title: post.title,
      source: stars != null
          ? ValueSource.rated
          : post.read
          ? ValueSource.read
          : ValueSource.skipped,
      stars: stars,
    );
  }

  /// What the ranker expects of [post], or null before it has enough to go
  /// on. For the blog page.
  Prediction? predictionFor(Post post) {
    final ranking = _ranking;
    if (ranking == null) return null;
    final cached = ranking.predictions[post.id];
    if (cached != null) return cached;
    final facts = store.postFacts(model: _modelName, ids: [post.id]).firstOrNull;
    return facts == null ? null : ranking.predict(facts);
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
    unawaited(embedUnembedded());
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
    _picks = store.postsWithIds(_pickIds);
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
    unawaited(_workers?.then((workers) => workers?.close()));
    fetcher.close();
    store.close();
    super.dispose();
  }
}
