/// The app's view of its data: the blogs you follow and their posts, kept
/// fresh. Pages listen to it and redraw when it changes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/article.dart';
import '../core/counts.dart';
import '../core/discovery.dart';
import '../core/embedding_workers.dart';
import '../core/features.dart';
import '../core/fetch.dart';
import '../core/home.dart';
import '../core/linked_sites.dart';
import '../core/meaning.dart';
import '../core/opml.dart';
import '../core/ranker.dart';
import '../core/ranking.dart';
import '../core/read_time.dart';
import '../core/reasons.dart';
import '../core/refresh.dart';
import '../core/search.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/suggestions.dart';
import '../core/text.dart';
import '../core/value.dart';

/// How long a post you stopped partway through stays on Continue.
const continueLasts = Duration(days: 60);

/// How far back Larder fetches the whole text of posts whose feed sent only
/// their beginning: older ones you open are fetched as you open them.
const articlesFrom = Duration(days: 30);

/// How many pages are fetched at once, so as not to hammer one blog.
const articlesAtOnce = 3;

/// Whether [page] is on the same site as one of [blog]'s addresses (a
/// leading "www." aside).
bool _sameSite(Uri page, List<Uri> blog) {
  String bare(String host) => host.startsWith('www.') ? host.substring(4) : host;
  return blog.any((address) => bare(address.host) == bare(page.host));
}

/// Whether [page] is a web page, as its server says (or, saying nothing,
/// as it starts), rather than a PDF, a picture or a download.
bool _looksLikeHtml(FetchResult page) {
  final type = page.contentType;
  if (type != null) return type.contains('html');
  return page.body.trimLeft().startsWith('<');
}

/// The shortest search worth embedding: one or two letters mean nothing yet.
const meaningSearchFrom = 3;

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
Future<ReadTimeModel> _fitInBackground(List<ReadingRecord> records) =>
    Isolate.run(() => ReadTimeModel.fit(records));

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

/// Draws Home's order on another isolate: every unread post is scored afresh
/// under the drawn weights, too many to do between frames.
Future<List<int>> _drawHomeInBackground(
  Ranking ranking,
  List<PostFacts> posts,
  Map<int, Duration> ages,
  Map<int, PostHistory> histories,
  Map<int, double> postsPerWeek,
  Map<int, Level> levels,
  DateTime now, {
  required int length,
}) => Isolate.run(() {
  // The same draw all day, so taking the order again moves only what changed.
  final random = math.Random(homeDay(now).millisecondsSinceEpoch);
  final candidates = ranking.homeCandidates(posts, ages, histories, postsPerWeek, random, now: now);
  return arrangeHome(candidates, levels, length: length);
});

class Library extends ChangeNotifier {
  Library(
    this.store, {
    Fetcher? fetcher,
    this.modelFolder,
    this._lists = const Lists(),
    this.clock = DateTime.now,
    this._findBlog = findBlog,
  }) : fetcher = fetcher ?? Fetcher(),
       _readTime = switch (store.adoptedFit(readTimeFit)) {
         final String json => ReadTimeModel.fromJson(json),
         null => ReadTimeModel.prior(),
       } {
    final drawnAt = store.homeDrawnAt();
    if (drawnAt != null && homeDay(drawnAt) == homeDay(clock())) {
      _hasTodaysList = true;
      _homeTakenAt = drawnAt;
      _homeIds = store.homeOrder();
    } else {
      _takeHomeOrder();
    }
    _reload();
  }

  /// The names the models' fits are kept under.
  static const readTimeFit = 'read time', rankerFit = 'ranker';

  final Store store;
  final Fetcher fetcher;

  /// Where the embedding model is, if this build has one.
  final String? modelFolder;

  /// Tells the time (tests move it on a day).
  final DateTime Function() clock;
  late final _refresher = Refresher(store, fetcher);

  /// How a site's blog is found (tests have no web to find one on).
  final Future<NewBlog?> Function(Uri page) _findBlog;
  late final _suggestionFinder = SuggestionFinder(store, embed: _embedForJudging, find: _findBlog);
  Timer? _timer;

  /// Every blog, alphabetical.
  List<Blog> get blogs => _blogs;
  List<Blog> _blogs = const [];

  /// The posts on Home, in Home's order (see core/home.dart). A post you
  /// open stays in its place, dimmed, until the order is taken again.
  List<Post> get home => _home;
  List<Post> _home = const [];
  List<int> _homeIds = const [];

  /// Goes up each time Home takes a new order, which it then shows from the
  /// top.
  int get homeOrderNumber => _homeOrderNumber;
  int _homeOrderNumber = 0;

  /// Whether Home has the day's list. Until the blogs have been checked that
  /// day, what it would show of the posts it knows stands in for it.
  bool _hasTodaysList = false;

  /// Whether you have done anything on Home since Larder started, or since
  /// the day did. Until you do, the order can change once Larder has caught
  /// up; after that it would change under your hands, so it waits (see
  /// [newPostsWaiting]).
  bool homeInUse = false;

  /// The order Home would have if it were not in use, or null if it has it.
  List<int>? _nextHomeIds;

  /// Whether the day's list waits to be shown on Home, with posts not there yet
  /// ([showNewPosts]).
  bool get newPostsWaiting => _nextHomeIds?.any((id) => !_homeIds.contains(id)) ?? false;

  /// When Home's order was last taken.
  late DateTime _homeTakenAt;

  /// Each blog's newest few posts, by blog id.
  Map<int, List<Post>> get latest => _latest;
  Map<int, List<Post>> _latest = const {};

  /// Blogs you might want to follow, the best first (see core/suggestions.dart).
  List<SuggestedBlog> get suggestions => _suggestions;
  List<SuggestedBlog> _suggestions = const [];

  /// Continue: posts you started and stopped partway through (the most
  /// recently read first, with how far you got), and posts you saved.
  List<({Post post, double depth})> get started => _started;
  List<({Post post, double depth})> _started = const [];
  List<Post> get saved => _saved;
  List<Post> _saved = const [];

  bool isSaved(Post post) => store.isSaved(post.id);

  void setSaved(Post post, bool saved) {
    store.setSaved(post.id, saved);
    _reload();
  }

  /// About how many minutes are left of [post], [depth] of the way through.
  int minutesLeft(Post post, double depth) {
    final whole = _readTime.estimate(
      words: post.wordCount,
      counts: post.counts,
      blogId: post.blogId,
    );
    return math.max(1, (whole.inSeconds * (1 - depth) / 60).round());
  }

  /// What the ranker learned, or null until it has enough to go on (Home is
  /// then newest first).
  Ranking? get ranking => _ranking;
  Ranking? _ranking;

  /// How long posts take you to read.
  ReadTimeModel get readTime => _readTime;
  ReadTimeModel _readTime;

  /// The read time and ranker fits that start with the app, or with the day.
  Future<void>? _catchUpFit;

  bool get refreshing => _refreshing;
  bool _refreshing = false;

  /// What the lists show (a setting). Changing what Home has takes its order
  /// again.
  Lists _lists;
  set lists(Lists lists) {
    final changesHome =
        lists.homeLength != _lists.homeLength ||
        lists.homeReach != _lists.homeReach ||
        lists.paywalled != _lists.paywalled;
    final changesSuggestions = lists.suggestions != _lists.suggestions;
    _lists = lists;
    if (changesSuggestions) {
      _suggestionFinder.stopped = !lists.suggestions;
      unawaited(lookForSuggestions());
    }
    if (changesHome) _takeHomeOrder();
    if (changesHome || changesSuggestions) _reload();
  }

  /// How often every blog is checked, which the settings page sets. A change
  /// takes effect from the next check.
  Duration get checkEvery => _checkEvery;
  Duration _checkEvery = const Settings().checkEvery;
  set checkEvery(Duration every) {
    if (every == _checkEvery) return;
    _checkEvery = every;
    if (_timer != null) {
      _timer!.cancel();
      _timer = Timer.periodic(every, (_) => refresh());
    }
  }

  /// Refresh now, then every [checkEvery].
  void startRefreshing() {
    unawaited(countUncounted());
    unawaited(embedUnembedded());
    _catchUp();
    _timer ??= Timer.periodic(_checkEvery, (_) => refresh());
  }

  /// Fits the models to what you have read and checks the blogs, after which
  /// Home takes the day's list.
  void _catchUp() {
    _catchUpFit = refitReadTime()
        .then((_) => refitRanking())
        .catchError((Object error) => debugPrint('fitting to catch up failed: $error'));
    unawaited(refresh());
  }

  /// Checks the blogs. When you [asked] for it, that takes in those being left
  /// alone for a while after failing, and Home shows what is new at the end.
  Future<void> refresh({bool asked = false}) async {
    if (asked) _showWhenChecked = true;
    if (_refreshing) return;
    _refreshing = true;
    notifyListeners();
    final RefreshSummary summary;
    try {
      // Many blogs answer within moments of each other: the lists are read
      // again at most a few times a second, not once for every blog.
      summary = await _refresher.refreshAll(evenBackingOff: asked, onProgress: _reloadSoon);
    } finally {
      _refreshing = false;
    }
    if (_disposed) return;
    await _takeInWhatIsNew(offline: summary.offline);
    _reload();
    unawaited(embedUnembedded());
    unawaited(fetchArticles());
    if (!summary.offline) unawaited(lookForSuggestions());
  }

  /// Takes Home's order again after a check of the blogs, if that was the
  /// day's first or you asked for it. If it found the computer [offline], the
  /// day's list waits for the next check, as it would have nothing new.
  Future<void> _takeInWhatIsNew({required bool offline}) async {
    final isDaysFirst = !_hasTodaysList && !offline;
    if (!isDaysFirst && !_showWhenChecked) return;
    // With the ranker as just fitted, if that is not done yet.
    await _catchUpFit;
    if (_disposed) return;
    if (isDaysFirst) _hasTodaysList = true;
    _takeHomeOrder(waitIfInUse: !_showWhenChecked);
    _showWhenChecked = false;
  }

  /// Whether you asked for the check under way (or during it).
  bool _showWhenChecked = false;

  // --- whole articles ---

  /// Looks at the pages of recent posts whose feed sent only their beginning
  /// (see core/article.dart), a few at a time, and keeps the whole text where
  /// a page has it.
  Future<void> fetchArticles() async {
    if (_fetchingArticles || _disposed) return;
    _fetchingArticles = true;
    var found = false;
    try {
      while (!_disposed) {
        final since = clock().subtract(articlesFrom);
        final batch = store.unlookedPosts(since: since, limit: articlesAtOnce);
        if (batch.isEmpty) break;
        final results = await Future.wait([for (final post in batch) _lookAtPage(post)]);
        found = found || results.any((changed) => changed);
      }
    } finally {
      _fetchingArticles = false;
    }
    if (found && !_disposed) _articlesChanged();
  }

  bool _fetchingArticles = false;

  /// Looks at [post]'s page now, if that has not been done or did not work,
  /// for the reader to show the whole text. True when the text changed.
  Future<bool> fetchArticleNow(Post post) async {
    final state = store.articleState(post.id);
    if (state != null && state != ArticleState.failed) return false;
    final lookup = store.pageLookup(post.id);
    if (lookup == null) return false;
    final changed = await _lookAtPage(lookup);
    if (changed && !_disposed) _articlesChanged();
    return changed;
  }

  /// A post's text changed: count, embed and list it again.
  void _articlesChanged() {
    _reload();
    unawaited(countUncounted());
    unawaited(embedUnembedded());
  }

  /// Fetches [lookup]'s page and notes what came of it, always, so a post is
  /// never looked at twice in the background. True when the text changed
  /// or the post was found to be paywalled.
  Future<bool> _lookAtPage(PageLookup lookup) async {
    try {
      return await _tryPage(lookup);
    } on Object catch (error) {
      // A page the extractor choked on: noted, so it is not tried again in
      // the background, and opening the post tries once more.
      debugPrint('post ${lookup.postId}: looking at its page failed: $error');
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.failed);
      return false;
    }
  }

  Future<bool> _tryPage(PageLookup lookup) async {
    if (lookup.fetchLinks) return _tryLinkedPage(lookup);
    final feedHtml = lookup.feedHtml;
    if (!await Isolate.run(() => looksCutOff(feedHtml))) {
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.feed);
      return false;
    }
    if (!_sameSite(lookup.url, lookup.blogAddresses)) {
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.nothingMore);
      return false;
    }
    final FetchResult page;
    try {
      page = await fetcher.get(lookup.url);
    } on FetchError {
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.failed);
      return false;
    }
    if (_disposed) return false;
    if (!page.ok) {
      store.saveArticle(lookup.postId, ArticleState.failed);
      return false;
    }
    final (body, url, title) = (page.body, page.url, lookup.title);
    final article = await Isolate.run(
      () => extractArticle(body, url, feedHtml: feedHtml, title: title),
    );
    if (_disposed) return false;
    final state = switch (article.outcome) {
      ArticleOutcome.whole => ArticleState.whole,
      ArticleOutcome.paywalled => ArticleState.paywalled,
      ArticleOutcome.nothingMore => ArticleState.nothingMore,
    };
    store.saveArticle(lookup.postId, state, html: article.html);
    return article.html != null || state == ArticleState.paywalled;
  }

  /// [_tryPage] for an item of a link feed (Blog.fetchLinks): its text is
  /// the article on the page it links to, wherever that is, followed by
  /// what the feed said. True when the text changed.
  Future<bool> _tryLinkedPage(PageLookup lookup) async {
    final feedHtml = lookup.feedHtml;
    // An item with words of its own (on Hacker News, an "Ask HN") is read
    // as the feed has it.
    if (wordCount(feedHtml) >= linkedArticleWords) {
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.feed);
      return false;
    }
    final FetchResult page;
    try {
      page = await fetcher.get(lookup.url);
    } on FetchError {
      if (!_disposed) store.saveArticle(lookup.postId, ArticleState.failed);
      return false;
    }
    if (_disposed) return false;
    if (!page.ok || !_looksLikeHtml(page)) {
      // A PDF or a picture has no article to show: the link stays a link.
      store.saveArticle(lookup.postId, page.ok ? ArticleState.nothingMore : ArticleState.failed);
      return false;
    }
    final (body, url, title) = (page.body, page.url, lookup.title);
    final article = await Isolate.run(() => extractLinkedArticle(body, url, title: title));
    if (_disposed) return false;
    final html = article.html;
    if (html == null) {
      store.saveArticle(lookup.postId, ArticleState.nothingMore);
      return false;
    }
    store.saveArticle(lookup.postId, ArticleState.linked, html: linkedPostHtml(html, feedHtml));
    return true;
  }

  /// Turns fetching linked articles on or off for [blogId] (see
  /// Blog.fetchLinks), and if on, fetches them for its recent posts. Done
  /// once those are (or at once, if a look at pages was already under way:
  /// that one takes them in).
  Future<void> setFetchLinks(int blogId, bool fetchLinks) async {
    store.setFetchLinks(blogId, fetchLinks);
    _reload();
    if (fetchLinks) await fetchArticles();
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
    _embedding = true;
    var embedded = 0;
    try {
      final workers = await _startWorkers();
      if (workers == null) return;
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
      _meaningIndex = null;
    } on EmbeddingFailed catch (error) {
      if (_disposed) return;
      // Saved without vectors, so it is not tried again with this model.
      debugPrint('post $id: $error');
      store.saveEmbedding(id, workers.modelName);
    }
  }

  /// Once a day, looks for blogs you might want to follow, if that is on and
  /// the ranker has enough to judge them by.
  Future<void> lookForSuggestions() async {
    final ranking = _ranking;
    if (_lookingForSuggestions || _disposed || !_lists.suggestions || ranking == null) return;
    final now = clock();
    final last = _lookedForSuggestions;
    if (last != null && homeDay(last) == homeDay(now)) return;
    _lookingForSuggestions = true;
    try {
      await _suggestionFinder.look(ranking, model: _modelName, now: now);
      if (!_suggestionFinder.stopped) _lookedForSuggestions = now;
    } on WorkersStopped catch (error) {
      // As in embedUnembedded: the sites left wait for another day.
      if (!_disposed) debugPrint('looking for blogs to suggest stopped: $error');
    } finally {
      _lookingForSuggestions = false;
    }
    _reload();
  }

  bool _lookingForSuggestions = false;

  /// When that was last done since Larder started.
  DateTime? _lookedForSuggestions;

  /// What a post of a blog you do not follow is about, for the ranker to judge
  /// it by; null without a model, or for a post it fails on.
  Future<PostVectors?> _embedForJudging(String title, String html) async {
    try {
      return await (await _startWorkers())?.embed(title, html);
    } on EmbeddingFailed {
      return null;
    }
  }

  /// Stops suggesting [blog], for good.
  void dismissSuggestion(SuggestedBlog blog) {
    store.neverSuggest(blog.site, blog.feedUrl);
    _reload();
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
      final model = await _fitInBackground(records);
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

  /// Whether the ranker has been fitted since Larder started, even if it had
  /// too little to go on.
  bool _triedRanking = false;

  Future<void> _fitRanking() async {
    final model = (await _startWorkers())?.modelName;
    if (_disposed) return;
    final now = clock();
    final candidates = [
      for (final posts in store.latestPosts().values)
        for (final post in posts) post.id,
      ...store.unreadSince(now.subtract(_lists.homeReach)),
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
      _triedRanking = true;
      _ranking = ranking;
      if (ranking != null) {
        store.saveFit(rankerFit, ranking.ranker.describe(), heldOut: jsonEncode(ranking.report));
        // Home leaves newest-first order with the first fit, unless it has
        // the day's list. An order drawn the last time Larder ran stays until
        // the blogs are checked, so that it changes once and not twice.
        if (first && store.homeOrder().isEmpty) _takeHomeOrder(waitIfInUse: true);
      }
      notifyListeners();
    } catch (error, stack) {
      // A bug in the ranker should not take the app with it: Home goes on in
      // its last order.
      debugPrint('the ranker could not be fitted: $error\n$stack');
    }
  }

  /// Starts the day on Home, if its list is from an earlier one, as if Larder
  /// had just started. Called when you come back to Home, never while you are
  /// looking at it.
  void startDayIfNew() {
    if (homeDay(_homeTakenAt) == homeDay(clock())) return;
    _hasTodaysList = false;
    homeInUse = false;
    _seenToday.clear();
    _takeHomeOrder();
    _reload();
    _catchUp();
  }

  /// Takes Home's order: the best of the unread posts it may have (see
  /// [_lists]), by the ranker's draw (see Ranking.homeCandidates), or without a
  /// ranker as [_orderWithoutRanker] has it. With the ranker it is drawn on
  /// another isolate and arrives a moment later. With [waitIfInUse], Home keeps
  /// the order it has while you are using it.
  void _takeHomeOrder({bool waitIfInUse = false}) {
    final now = clock();
    _homeTakenAt = now;
    final posts = [
      for (final post in store.postsWithIds(store.unreadSince(now.subtract(_lists.homeReach))))
        if (_lists.paywalled || !post.paywalled) post,
    ];
    final levels = {for (final blog in store.blogs()) blog.id: blog.level};
    final ranking = _ranking;
    if (ranking == null) {
      _showOrder(_orderWithoutRanker(posts, levels), waitIfInUse: waitIfInUse);
      return;
    }
    unawaited(_drawHome(ranking, posts, levels, now, waitIfInUse: waitIfInUse));
  }

  /// [posts] newest first, but until the ranker's first fit is done, those it
  /// placed the last time Larder ran come before the rest, as they were then:
  /// Home opens as you left it.
  List<int> _orderWithoutRanker(List<Post> posts, Map<int, Level> levels) {
    final places = {
      if (!_triedRanking)
        for (final (place, id) in store.homeOrder().indexed) id: place,
    };
    final placed = [
      for (final post in posts)
        if (places.containsKey(post.id)) post,
    ]..sort((a, b) => places[a.id]!.compareTo(places[b.id]!));
    final others = [
      for (final post in posts)
        if (!places.containsKey(post.id)) post,
    ]..sort((a, b) => b.published.compareTo(a.published));
    return arrangeHome(
      [
        for (final (place, post) in [...placed, ...others].indexed)
          HomeCandidate(
            id: post.id,
            blogId: post.blogId,
            claim: -place.toDouble(),
            passesQuietBar: places.containsKey(post.id),
          ),
      ],
      levels,
      length: _lists.homeLength,
      // In just this order.
      keptPerPlace: 1,
    );
  }

  /// Gives Home the order [ids], and keeps it if it is the day's list, for
  /// when Larder next starts.
  void _showOrder(List<int> ids, {required bool waitIfInUse}) {
    if (_hasTodaysList) store.saveHomeOrder(ids, at: _homeTakenAt);
    if (waitIfInUse && homeInUse) {
      _nextHomeIds = ids;
      return;
    }
    _nextHomeIds = null;
    _homeIds = ids;
    _homeOrderNumber++;
  }

  /// Gives Home the order that has been waiting, new posts and all.
  void showNewPosts() {
    final next = _nextHomeIds;
    if (next == null) return;
    _showOrder(next, waitIfInUse: false);
    _reload();
  }

  Future<void> _drawHome(
    Ranking ranking,
    List<Post> posts,
    Map<int, Level> levels,
    DateTime now, {
    required bool waitIfInUse,
  }) async {
    final postIds = [for (final post in posts) post.id];
    final facts = store.postFacts(model: _modelName, ids: postIds);
    final histories = {for (final post in store.histories(ids: postIds)) post.postId: post};
    final ages = {for (final post in posts) post.id: now.difference(post.published)};
    final ids = await _drawHomeInBackground(
      ranking,
      facts,
      ages,
      histories,
      store.postsPerWeek(now: now),
      levels,
      now,
      length: _lists.homeLength,
    );
    // A newer take may have finished first.
    if (_disposed || _homeTakenAt != now) return;
    _showOrder(ids, waitIfInUse: waitIfInUse);
    _reload();
  }

  /// The model whose vectors the ranker reads, once the workers are up.
  String? _modelName;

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
    // Home takes it in at once: you are on another page as you set it.
    _takeHomeOrder();
    _reload();
  }

  /// Records that [post]'s row was seen on Home, in [place] (0 at the top).
  /// Once a day for each post, or each time Larder starts: a post seen again
  /// in the same list adds nothing new about how its place draws the eye. Nor
  /// does a post you have read already, dimmed in its old place.
  void markSeen(Post post, int place) {
    if (_disposed || post.read || !_seenToday.add(post.id)) return;
    store.recordImpression(post.id, place);
  }

  final _seenToday = <int>{};

  /// Called as the reader closes, its last depth and time saved: Continue
  /// may have gained or lost the post. After the frame, since the reader
  /// leaves in the middle of one.
  void leftPost() => Future.microtask(_reload);

  /// Records that [post] was put in a tab behind, to look at later.
  void markQueued(Post post) => store.recordQueued(post.id);

  /// Records that [post] was opened, and unless [read] is false, that it
  /// counts as read (see Behaviour.markRead).
  void markOpened(Post post, {bool read = true}) {
    store.recordOpen(post.id);
    if (read) store.recordRead(post.id);
    _reload();
  }

  /// Records that [post] counts as read, having been read for a while.
  void markRead(Post post) {
    store.recordRead(post.id);
    _reload();
  }

  /// Finds the feed behind [address] and follows it. Returns the blog's name.
  /// Throws [DiscoveryError] with a sentence to show if it cannot.
  Future<String> subscribe(String address) async {
    final found = await discoverFeed(fetcher, address);
    if (_disposed) return found.feed.title;
    store.addBlog(found.feedUrl, found.feed, etag: found.etag, lastModified: found.lastModified);
    // You just asked for its posts: Home takes them in at once.
    _takeHomeOrder();
    _reload();
    unawaited(countUncounted());
    unawaited(embedUnembedded());
    return found.feed.title;
  }

  /// How far an OPML import has got, while one runs.
  final importing = ValueNotifier<({int done, int total})?>(null);

  /// Follows every feed in [feeds] not already followed, a few at a time,
  /// keeping the file's name for a blog where it differs from the feed's
  /// (your name for it in the reader you came from).
  Future<ImportOutcome> importFeeds(List<OpmlFeed> feeds) async {
    // Feed addresses followed so far, including the ones this import adds,
    // since a feed's address in the file may redirect to one already here.
    final followed = {for (final blog in store.blogs()) blog.feedUrl};
    final waiting = [
      for (final feed in feeds)
        if (!followed.contains(feed.feedUrl)) feed,
    ];
    final total = waiting.length;
    var already = feeds.length - total;
    var added = 0;
    final failed = <(OpmlFeed, String)>[];
    importing.value = (done: 0, total: total);

    Future<void> follow(OpmlFeed feed) async {
      final found = await discoverFeed(fetcher, '${feed.feedUrl}');
      if (_disposed) return;
      if (!followed.add(found.feedUrl)) {
        already++;
        return;
      }
      final id = store.addBlog(
        found.feedUrl,
        found.feed,
        etag: found.etag,
        lastModified: found.lastModified,
      );
      if (feed.title.isNotEmpty && feed.title != found.feed.title) store.rename(id, feed.title);
      added++;
    }

    Future<void> worker() async {
      while (waiting.isNotEmpty && !_disposed) {
        final feed = waiting.removeAt(0);
        try {
          await follow(feed);
        } on DiscoveryError catch (error) {
          failed.add((feed, error.message));
        } on Object catch (error) {
          // One bad feed must not stop the rest, or leave the import showing
          // as running forever.
          failed.add((feed, '$error'));
        }
        if (_disposed) return;
        final done = total - waiting.length;
        importing.value = (done: done, total: total);
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    final outcome = ImportOutcome(added: added, already: already, failed: failed);
    if (_disposed) return outcome;
    importing.value = null;
    _takeHomeOrder();
    _reload();
    unawaited(countUncounted());
    unawaited(embedUnembedded());
    return outcome;
  }

  /// Every blog followed, for an OPML file.
  List<OpmlFeed> feedsToExport() => [
    for (final blog in store.blogs())
      OpmlFeed(feedUrl: blog.feedUrl, title: blog.title, siteUrl: blog.siteUrl),
  ];

  /// Gives [blogId] your own name, or with null or blank, its feed's back.
  void rename(int blogId, String? name) {
    store.rename(blogId, name);
    _reload();
  }

  /// Backs the library up to [folder]/larder-YYYY-MM-DD.db (today's copy
  /// replacing any earlier one from today), returning the copy's path.
  String backUp(String folder) {
    final today = clock().toIso8601String().substring(0, 10);
    Directory(folder).createSync(recursive: true);
    final path = '$folder/larder-$today.db';
    store.backUpTo(path);
    return path;
  }

  // --- search ---

  /// Blogs whose names start the way [typed] does, word by word.
  List<Blog> searchBlogs(String typed) => [
    for (final blog in _blogs)
      if (namesBlog(blog.title, typed)) blog,
  ];

  /// Posts with every word of [typed] in them, best first, each with a line
  /// around the matches.
  List<({Post post, String snippet, List<Span> spans})> searchText(String typed) =>
      store.searchText(typed);

  /// The [limit] posts closest in meaning to [typed], closest first, or none
  /// without a model. It waits for a worker, behind at most the posts they
  /// are embedding now.
  ///
  /// There is no cutoff for "close enough": how alike two unrelated texts
  /// look varies too much from model to model. The text matches come first
  /// in the results, and these only follow them.
  Future<List<Post>> searchMeaning(String typed, {int limit = 8}) async {
    if (typed.trim().length < meaningSearchFrom) return const [];
    final workers = await _startWorkers();
    if (workers == null || _disposed) return const [];
    final Float32List query;
    try {
      query = await workers.embedQuery(typed.trim());
    } on EmbeddingFailed {
      return const [];
    } on WorkersStopped {
      return const [];
    }
    if (_disposed) return const [];
    final index = _meaningIndex ??= MeaningIndex({
      for (final MapEntry(key: id, value: vectors) in store.embeddings(workers.modelName).entries)
        id: vectors.body ?? vectors.title,
    });
    return store.postsWithIds(index.nearest(query, limit: limit));
  }

  /// Every embedded post's vector (its body's, or its title's for a post
  /// without text), loaded at the first meaning search and again after more
  /// posts are embedded.
  MeaningIndex? _meaningIndex;

  void unsubscribe(int blogId) => unsubscribeAll([blogId]);

  /// Stops following [blogIds], and never suggests them.
  void unsubscribeAll(Iterable<int> blogIds) {
    for (final id in blogIds) {
      final blog = store.blog(id);
      if (blog != null) store.neverSuggest(siteOf(blog.siteUrl ?? blog.feedUrl), blog.feedUrl);
      store.removeBlog(id);
    }
    _reload();
  }

  /// Reloads within [_reloadPause], once however many times it is asked.
  void _reloadSoon() => _reloadTimer ??= Timer(_reloadPause, () {
    _reloadTimer = null;
    _reload();
  });

  Timer? _reloadTimer;
  static const _reloadPause = Duration(milliseconds: 300);

  void _reload() {
    // A refresh or count still under way when the app closed.
    if (_disposed) return;
    _reloadTimer?.cancel();
    _reloadTimer = null;
    _blogs = store.blogs();
    _latest = store.latestPosts(perBlog: postsPerBlogChoices.last);
    final now = clock();
    _home = store.postsWithIds(_homeIds);
    _started = store.startedPosts(since: now.subtract(continueLasts), through: readTimeThrough);
    _saved = store.savedPosts();
    _suggestions = _lists.suggestions ? bestSuggestions(store.foundBlogs()) : const [];
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _refresher.stopped = true;
    _suggestionFinder.stopped = true;
    _timer?.cancel();
    _reloadTimer?.cancel();
    importing.dispose();
    unawaited(_workers?.then((workers) => workers?.close()));
    fetcher.close();
    store.close();
    super.dispose();
  }
}

/// What an OPML import did.
class ImportOutcome {
  const ImportOutcome({required this.added, required this.already, required this.failed});

  final int added;

  /// Feeds in the file you already followed.
  final int already;

  /// Feeds that could not be followed, with why.
  final List<(OpmlFeed, String)> failed;
}
