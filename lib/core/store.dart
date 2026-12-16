/// Everything Larder keeps, in one SQLite file: the blogs you follow, their
/// posts, and what you do with them.
///
/// The schema is the one in PLAN.md §3. Reading signals are kept as raw events
/// and every score is derived from them, so the scoring math can change later
/// without losing history. Tables that later milestones fill are created now,
/// so the file never needs a migration just to add them.
library;

import 'package:sqlite3/sqlite3.dart';

import 'feed.dart';
import 'text.dart';

/// Bumped whenever the schema changes; [Store] upgrades older files step by step.
const schemaVersion = 1;

/// How a blog is treated on Home, on top of the order (PLAN.md §4).
enum Level {
  /// Always at the top of Home.
  pinned,

  /// Where the order puts it.
  normal,

  /// Not on Home (until the ranker can let through a post it is sure of);
  /// still on Blogs and its own page.
  quiet,
}

class Blog {
  const Blog({
    required this.id,
    required this.feedUrl,
    required this.title,
    required this.siteUrl,
    required this.level,
    required this.lastFetch,
    required this.lastPost,
    required this.error,
  });

  final int id;
  final Uri feedUrl;
  final String title;
  final Uri? siteUrl;
  final Level level;
  final DateTime? lastFetch;

  /// When its newest post was published: what Larder shows in place of an
  /// unread count.
  final DateTime? lastPost;

  /// Why the last refresh failed, or null if it worked.
  final String? error;
}

class Post {
  const Post({
    required this.id,
    required this.blogId,
    required this.blogTitle,
    required this.title,
    required this.url,
    required this.published,
    required this.wordCount,
    this.read = false,
  });

  final int id;
  final int blogId;
  final String blogTitle;
  final String title;
  final Uri? url;
  final DateTime published;
  final int wordCount;

  /// Whether you have opened it. Read posts are dimmed and stay where they are.
  final bool read;
}

/// What a refresh needs to know about a feed to ask politely.
class FeedState {
  const FeedState({
    required this.blogId,
    required this.feedUrl,
    this.etag,
    this.lastModified,
    this.failures = 0,
    this.retryAfter,
  });

  final int blogId;
  final Uri feedUrl;
  final String? etag;
  final String? lastModified;

  /// Refreshes that failed in a row, for backing off.
  final int failures;

  /// Not before this time, after failures.
  final DateTime? retryAfter;
}

class Store {
  Store._(this._db) {
    _db.execute('PRAGMA foreign_keys = ON');
    _db.execute('PRAGMA journal_mode = WAL');
    _migrate();
  }

  factory Store.open(String path) => Store._(sqlite3.open(path));
  factory Store.inMemory() => Store._(sqlite3.openInMemory());

  final Database _db;

  void close() => _db.close();

  void _migrate() {
    if (_db.userVersion < 1) {
      _db.execute('''
        CREATE TABLE feeds (
          id INTEGER PRIMARY KEY,
          url TEXT NOT NULL UNIQUE,
          title TEXT NOT NULL,
          site_url TEXT,
          level TEXT NOT NULL DEFAULT 'normal',
          etag TEXT,
          last_modified TEXT,
          last_fetch INTEGER,
          failures INTEGER NOT NULL DEFAULT 0,
          retry_after INTEGER,
          error TEXT,
          added INTEGER NOT NULL
        );
        CREATE TABLE posts (
          id INTEGER PRIMARY KEY,
          feed_id INTEGER NOT NULL REFERENCES feeds(id) ON DELETE CASCADE,
          guid TEXT NOT NULL,
          title TEXT NOT NULL,
          url TEXT,
          published INTEGER NOT NULL,
          html TEXT NOT NULL,
          word_count INTEGER NOT NULL,
          picture_count INTEGER NOT NULL DEFAULT 0,
          table_count INTEGER NOT NULL DEFAULT 0,
          equation_count INTEGER NOT NULL DEFAULT 0,
          code_count INTEGER NOT NULL DEFAULT 0,
          body_embedding BLOB,
          title_embedding BLOB,
          first_seen INTEGER NOT NULL,
          UNIQUE (feed_id, guid)
        );
        CREATE INDEX posts_by_date ON posts (published DESC);
        CREATE INDEX posts_by_feed ON posts (feed_id, published DESC);
        CREATE TABLE events (
          id INTEGER PRIMARY KEY,
          post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
          kind TEXT NOT NULL,
          at INTEGER NOT NULL,
          value REAL
        );
        CREATE INDEX events_by_post ON events (post_id, at);
        CREATE TABLE ratings (
          post_id INTEGER PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
          stars REAL NOT NULL CHECK (stars BETWEEN 0.5 AND 5 AND stars * 2 = CAST(stars * 2 AS INTEGER)),
          at INTEGER NOT NULL
        );
        CREATE TABLE positions (
          post_id INTEGER PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
          paragraph INTEGER NOT NULL,
          offset REAL NOT NULL,
          at INTEGER NOT NULL
        );
        CREATE TABLE fits (
          id INTEGER PRIMARY KEY,
          at INTEGER NOT NULL,
          model TEXT NOT NULL,
          hyperparameters TEXT NOT NULL,
          held_out TEXT NOT NULL,
          adopted INTEGER NOT NULL
        );
      ''');
      _db.userVersion = 1;
    }
  }

  // --- blogs ---

  /// Adds a blog and its posts. If the feed is already followed, nothing
  /// changes and its id is returned.
  int addBlog(Uri feedUrl, ParsedFeed feed, {String? etag, String? lastModified, DateTime? now}) {
    final existing = _db.select('SELECT id FROM feeds WHERE url = ?', ['$feedUrl']);
    if (existing.isNotEmpty) return existing.first['id'] as int;
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    _db.execute(
      'INSERT INTO feeds (url, title, site_url, etag, last_modified, last_fetch, added) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      ['$feedUrl', feed.title, feed.siteUrl?.toString(), etag, lastModified, at, at],
    );
    final id = _db.lastInsertRowId;
    savePosts(id, feed.posts, now: now);
    return id;
  }

  void removeBlog(int blogId) => _db.execute('DELETE FROM feeds WHERE id = ?', [blogId]);

  void setLevel(int blogId, Level level) =>
      _db.execute('UPDATE feeds SET level = ? WHERE id = ?', [level.name, blogId]);

  /// Every blog, alphabetical.
  List<Blog> blogs() => _blogs('ORDER BY title COLLATE NOCASE', const []);

  Blog? blog(int blogId) => _blogs('WHERE id = ?', [blogId]).firstOrNull;

  List<Blog> _blogs(String where, List<Object?> parameters) => [
    for (final row in _db.select('''
      SELECT feeds.*, (SELECT MAX(published) FROM posts WHERE feed_id = feeds.id) AS last_post
      FROM feeds $where
    ''', parameters))
      Blog(
        id: row['id'] as int,
        feedUrl: Uri.parse(row['url'] as String),
        title: row['title'] as String,
        siteUrl: _uri(row['site_url']),
        level: Level.values.byName(row['level'] as String),
        lastFetch: _time(row['last_fetch']),
        lastPost: _time(row['last_post']),
        error: row['error'] as String?,
      ),
  ];

  List<FeedState> feedStates() => [
    for (final row in _db.select('SELECT * FROM feeds'))
      FeedState(
        blogId: row['id'] as int,
        feedUrl: Uri.parse(row['url'] as String),
        etag: row['etag'] as String?,
        lastModified: row['last_modified'] as String?,
        failures: row['failures'] as int,
        retryAfter: _time(row['retry_after']),
      ),
  ];

  /// Records a refresh that worked: new caching headers, and the feed's title
  /// (blogs rename themselves). A moved feed keeps following its new URL.
  void refreshed(
    int blogId, {
    required DateTime at,
    Uri? movedTo,
    String? title,
    String? etag,
    String? lastModified,
  }) {
    _db.execute(
      'UPDATE feeds SET last_fetch = ?, failures = 0, retry_after = NULL, error = NULL, '
      'etag = COALESCE(?, etag), last_modified = COALESCE(?, last_modified), '
      'title = COALESCE(?, title) WHERE id = ?',
      [at.millisecondsSinceEpoch, etag, lastModified, title, blogId],
    );
    if (movedTo != null) {
      // Unless another blog already has that URL; then keep the old one.
      _db.execute('UPDATE OR IGNORE feeds SET url = ? WHERE id = ?', ['$movedTo', blogId]);
    }
  }

  /// Records a refresh that failed, and when to try again.
  void failed(int blogId, {required String error, required DateTime retryAfter}) {
    _db.execute(
      'UPDATE feeds SET failures = failures + 1, error = ?, retry_after = ? WHERE id = ?',
      [error, retryAfter.millisecondsSinceEpoch, blogId],
    );
  }

  // --- posts ---

  /// Saves [posts] for a blog, returning how many were new. A post already
  /// saved (same guid) has its title and text updated, since authors fix
  /// typos, but keeps its id and history.
  ///
  /// A post without a date gets the time it was first seen, so it sorts as
  /// new when it appears and stays put after that.
  int savePosts(int blogId, List<ParsedPost> posts, {DateTime? now}) {
    final seen = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final before = _count(blogId);
    final insert = _db.prepare('''
      INSERT INTO posts (feed_id, guid, title, url, published, html, word_count, first_seen)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (feed_id, guid) DO UPDATE SET
        title = excluded.title, url = excluded.url, html = excluded.html,
        word_count = excluded.word_count
    ''');
    _db.execute('BEGIN');
    try {
      for (final post in posts) {
        insert.execute([
          blogId,
          post.guid,
          post.title.isEmpty ? '(untitled)' : post.title,
          post.url?.toString(),
          post.published?.millisecondsSinceEpoch ?? seen,
          post.html,
          wordCount(post.html),
          seen,
        ]);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      insert.close();
    }
    return _count(blogId) - before;
  }

  int _count(int blogId) =>
      _db.select('SELECT COUNT(*) AS n FROM posts WHERE feed_id = ?', [blogId]).first['n'] as int;

  /// Every post of one blog, newest first.
  List<Post> postsOf(int blogId) =>
      _posts('WHERE posts.feed_id = ? ORDER BY posts.published DESC, posts.id DESC', [blogId]);

  /// Each blog's newest [perBlog] posts, newest first, by blog id. Blogs with
  /// no posts are left out.
  Map<int, List<Post>> latestPosts({int perBlog = 3}) {
    final latest = <int, List<Post>>{};
    final posts = _posts(
      '''WHERE posts.id IN (
        SELECT id FROM (
          SELECT id, ROW_NUMBER() OVER (
            PARTITION BY feed_id ORDER BY published DESC, id DESC
          ) AS place FROM posts
        ) WHERE place <= ?
      ) ORDER BY posts.published DESC, posts.id DESC''',
      [perBlog],
    );
    for (final post in posts) {
      latest.putIfAbsent(post.blogId, () => []).add(post);
    }
    return latest;
  }

  Post? post(int postId) => _posts('WHERE posts.id = ?', [postId]).firstOrNull;

  /// The post at [url], if it is from a blog you follow, so a link to it can
  /// open in the reader. Matches with or without a trailing slash.
  Post? postAt(Uri url) {
    final address = url.removeFragment().toString();
    final other = address.endsWith('/') ? address.substring(0, address.length - 1) : '$address/';
    return _posts('WHERE posts.url IN (?, ?)', [address, other]).firstOrNull;
  }

  List<Post> _posts(String where, List<Object?> parameters) => [
    for (final row in _db.select('''
      SELECT posts.id, posts.feed_id, feeds.title AS blog, posts.title, posts.url,
             posts.published, posts.word_count,
             EXISTS (
               SELECT 1 FROM events WHERE events.post_id = posts.id AND events.kind = 'open'
             ) AS read
      FROM posts JOIN feeds ON feeds.id = posts.feed_id $where
    ''', parameters))
      Post(
        id: row['id'] as int,
        blogId: row['feed_id'] as int,
        blogTitle: row['blog'] as String,
        title: row['title'] as String,
        url: _uri(row['url']),
        published: _time(row['published'])!,
        wordCount: row['word_count'] as int,
        read: row['read'] == 1,
      ),
  ];

  // --- what you do ---

  /// Records that you opened [postId] in the reader.
  void recordOpen(int postId, {DateTime? at}) => _db.execute(
    "INSERT INTO events (post_id, kind, at) VALUES (?, 'open', ?)",
    [postId, (at ?? DateTime.now()).millisecondsSinceEpoch],
  );

  /// Where you stopped reading [postId]: the top-level block at the top of
  /// the window, and how far down that block (0 to 1).
  ({int block, double fraction})? position(int postId) {
    final row = _db.select('SELECT paragraph, offset FROM positions WHERE post_id = ?', [
      postId,
    ]).firstOrNull;
    if (row == null) return null;
    return (block: row['paragraph'] as int, fraction: (row['offset'] as num).toDouble());
  }

  void savePosition(int postId, {required int block, required double fraction, DateTime? at}) {
    _db.execute(
      'INSERT INTO positions (post_id, paragraph, offset, at) VALUES (?, ?, ?, ?) '
      'ON CONFLICT (post_id) DO UPDATE SET paragraph = excluded.paragraph, '
      'offset = excluded.offset, at = excluded.at',
      [postId, block, fraction, (at ?? DateTime.now()).millisecondsSinceEpoch],
    );
  }

  String? postHtml(int postId) =>
      _db.select('SELECT html FROM posts WHERE id = ?', [postId]).firstOrNull?['html'] as String?;
}

DateTime? _time(Object? millis) =>
    millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis as int, isUtc: true);

Uri? _uri(Object? text) => text == null ? null : Uri.tryParse(text as String);
