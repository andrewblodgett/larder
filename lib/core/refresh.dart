/// Checking every blog for new posts.
///
/// At most [maxConcurrent] requests run at once. Each is a conditional GET, so
/// a blog with nothing new costs one tiny 304 response. A blog whose refresh
/// fails is left alone for a while, longer after each failure in a row
/// ([backoff]), so a dead blog is not hammered every half hour; its error is
/// kept for its own page and shown nowhere else. When no blog at all can be
/// reached, it is the computer that is offline, and none is held to it.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'counts.dart';
import 'feed.dart';
import 'fetch.dart';
import 'store.dart';

const maxConcurrent = 6;

/// How long to leave a blog alone after [failures] failed refreshes in a row:
/// 30 minutes, doubling each time, never more than a day.
Duration backoff(int failures) {
  final minutes = 30 * math.pow(2, math.max(0, failures - 1));
  return Duration(minutes: math.min(minutes, 24 * 60).round());
}

/// Parsing a big feed (and counting the pictures, tables, equations and code
/// in each post) takes long enough to stutter the interface, so it happens on
/// another isolate. A top-level function, so the closure sent there holds only
/// the text and the address, never the [Refresher].
Future<(ParsedFeed, Map<String, ContentCounts>)> _parseInBackground(String body, Uri url) =>
    Isolate.run(() {
      final feed = parseFeed(body, url);
      final counts = <String, ContentCounts>{};
      for (final post in feed.posts) {
        final counted = countSafely(post.html, post.url ?? url);
        if (counted != null) counts[post.guid] = counted;
      }
      return (feed, counts);
    });

class RefreshSummary {
  const RefreshSummary({
    required this.checked,
    required this.newPosts,
    required this.failed,
    required this.offline,
  });

  final int checked;
  final int newPosts;
  final int failed;

  /// Whether no blog at all could be reached.
  final bool offline;
}

class Refresher {
  Refresher(this.store, this.fetcher);

  final Store store;
  final Fetcher fetcher;

  /// Set when the app closes: a refresh still under way saves nothing more,
  /// as the store is closed.
  bool stopped = false;

  /// Refreshes every blog that is not backing off, or with [evenBackingOff],
  /// every blog. [onProgress] is called after each blog, so the interface can
  /// update as posts arrive.
  Future<RefreshSummary> refreshAll({
    DateTime? now,
    bool evenBackingOff = false,
    void Function()? onProgress,
  }) async {
    final start = now ?? DateTime.now();
    final due = [
      for (final state in store.feedStates())
        if (evenBackingOff || state.retryAfter == null || !state.retryAfter!.isAfter(start)) state,
    ];
    _unreachable.clear();
    var newPosts = 0, failed = 0, next = 0;

    Future<void> worker() async {
      while (next < due.length && !stopped) {
        final state = due[next++];
        final outcome = await refreshOne(state, now: start);
        if (outcome == null) {
          failed++;
        } else {
          newPosts += outcome;
        }
        onProgress?.call();
      }
    }

    await Future.wait([for (var i = 0; i < math.min(maxConcurrent, due.length); i++) worker()]);
    final offline = due.isNotEmpty && _unreachable.length == due.length;
    if (!stopped && offline) store.excuseFailures(_unreachable);
    return RefreshSummary(
      checked: due.length,
      newPosts: newPosts,
      failed: failed,
      offline: offline,
    );
  }

  /// The blogs no connection could be made to in this round of checks.
  final _unreachable = <int>{};

  /// Refreshes one blog. Returns how many posts were new, or null if it failed.
  Future<int?> refreshOne(FeedState state, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    try {
      final result = await fetcher.get(
        state.feedUrl,
        etag: state.etag,
        lastModified: state.lastModified,
      );
      if (stopped) return null;
      if (result.notModified) {
        store.refreshed(state.blogId, at: at);
        return 0;
      }
      if (!result.ok) throw FetchError('the server answered ${result.status}');
      final url = result.url;
      final (feed, counts) = await _parseInBackground(result.body, url);
      if (stopped) return null;
      final added = store.savePosts(state.blogId, feed.posts, counts: counts, now: at);
      store.refreshed(
        state.blogId,
        at: at,
        movedTo: result.movedPermanently ? url : null,
        title: feed.title,
        etag: result.etag,
        lastModified: result.lastModified,
      );
      return added;
    } catch (error) {
      // Anything, not only the expected failures: a feed that trips a bug in
      // the parser must still be marked failed and backed off, not stop the
      // workers checking the other blogs.
      if (stopped) return null;
      if (error is FetchError && error.unreachable) _unreachable.add(state.blogId);
      store.failed(state.blogId, error: '$error', retryAfter: at.add(backoff(state.failures + 1)));
      return null;
    }
  }
}
