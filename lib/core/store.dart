/// Everything Larder keeps, in one SQLite file: the blogs you follow, their
/// posts, and what you do with them.
///
/// The schema is the one in PLAN.md §3. Reading signals are kept as raw events
/// and every score is derived from them, so the scoring math can change later
/// without losing history. Tables that later milestones fill are created now,
/// so the file never needs a migration just to add them.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'answers.dart';
import 'counts.dart';
import 'features.dart';
import 'feed.dart';
import 'linked_sites.dart';
import 'posting_rate.dart';
import 'search.dart';
import 'text.dart';

/// Bumped whenever the schema changes; [Store] upgrades older files step by step.
const schemaVersion = 13;

/// What came of looking at a post's page for the rest of its text.
enum ArticleState {
  /// The feed's text looked whole, so the page was not fetched.
  feed,

  /// The page had the whole post, which replaced the feed's text.
  whole,

  /// The page cut the post off behind a paywall. Its free part replaced the
  /// feed's text when it was longer.
  paywalled,

  /// The page said no more than the feed.
  nothingMore,

  /// The page could not be fetched. Tried again when you open the post.
  failed,

  /// A link feed's item (see Blog.fetchLinks): the article it links to,
  /// with the feed's text after it, replaced the feed's text.
  linked,
}

/// What looking at a post's page for the rest of its text needs.
class PageLookup {
  const PageLookup({
    required this.postId,
    required this.url,
    required this.title,
    required this.feedHtml,
    required this.blogAddresses,
    this.fetchLinks = false,
  });

  final int postId;

  /// Whether the post is an item of a link feed, whose text is to come from
  /// the page it links to (see Blog.fetchLinks).
  final bool fetchLinks;

  /// The post's page.
  final Uri url;
  final String title;

  /// The post's text as the feed gave it.
  final String feedHtml;

  /// The blog's feed and site, whose host the page must be on: a post whose
  /// address is elsewhere links to someone else's article.
  final List<Uri> blogAddresses;
}

/// The posts whose text came from their page, which a refresh leaves alone.
const _fetched = "posts.article IN ('whole', 'paywalled', 'linked')";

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
    required this.followed,
    this.feedTitle,
    this.fetchLinks = false,
  });

  final int id;
  final Uri feedUrl;

  /// What Larder calls it: your name for it if you gave one, else the feed's.
  final String title;

  /// The feed's own title, when you renamed the blog; null otherwise.
  final String? feedTitle;
  final Uri? siteUrl;
  final Level level;
  final DateTime? lastFetch;

  /// When its newest post was published: what Larder shows in place of an
  /// unread count.
  final DateTime? lastPost;

  /// Why the last refresh failed, or null if it worked.
  final String? error;

  /// When you subscribed.
  final DateTime followed;

  /// Whether it is a feed of links to other sites' articles (like Hacker
  /// News's), whose posts show the article each links to rather than the
  /// link. Off unless you turn it on.
  final bool fetchLinks;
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
    this.counts = ContentCounts.none,
    this.read = false,
    this.paywalled = false,
  });

  final int id;
  final int blogId;
  final String blogTitle;
  final String title;
  final Uri? url;
  final DateTime published;
  final int wordCount;
  final ContentCounts counts;

  /// Whether you have opened it. Read posts are dimmed and stay where they are.
  final bool read;

  /// Whether the rest of it is behind a paywall on its site.
  final bool paywalled;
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

/// What came of looking at a site that posts you liked link to, for a blog you
/// might want to follow.
enum SiteOutcome {
  /// It has a blog the ranker expects you to like.
  found(lookAgainAfter: Duration(days: 30)),

  /// It has a blog the ranker expects less of than of the ones you follow.
  poorMatch(lookAgainAfter: Duration(days: 90)),

  /// It has no feed, or one with nothing new.
  noBlog(lookAgainAfter: Duration(days: 180)),

  /// It could not be reached.
  unreachable(lookAgainAfter: Duration(days: 7));

  const SiteOutcome({required this.lookAgainAfter});

  /// How long what was found holds.
  final Duration lookAgainAfter;
}

/// A blog found on a site that posts you liked link to.
class SuggestedBlog {
  const SuggestedBlog({
    required this.site,
    required this.feedUrl,
    required this.siteUrl,
    required this.title,
    required this.expected,
    required this.postsPerWeek,
    this.bestPost,
    this.topic,
    this.links = const [],
  });

  final String site;
  final Uri feedUrl;
  final Uri siteUrl;
  final String title;

  /// What the ranker expects you to think of its best recent posts, 0 to 1,
  /// less where it is unsure (suggestions.dart's Promise.cautious).
  final double expected;
  final double postsPerWeek;

  /// The title of the recent post the ranker expects you to like most, if it
  /// has one.
  final String? bestPost;

  /// What it is about (BlogSigns.topic).
  final Float32List? topic;

  /// The posts of yours that link to it, one from each blog, the one you
  /// liked most first.
  final List<BlogLink> links;

  BlogSigns get signs => BlogSigns(
    expected: expected,
    postsPerWeek: postsPerWeek,
    support: links.fold(0, (sum, link) => sum + link.value),
    topic: topic,
  );
}

/// A post you liked that links to a [SuggestedBlog].
class BlogLink {
  const BlogLink({required this.blogTitle, required this.postTitle, required this.value});

  final String blogTitle;
  final String postTitle;

  /// How much you liked it, 0 to 1.
  final double value;
}

class Store {
  Store._(this._db) {
    // The search index keeps posts' plain text, which only Dart can work out
    // from their HTML: its triggers call this. (So a tool other than Larder
    // that changes a post's text fails, rather than leaving the index stale.)
    _db.createFunction(
      functionName: 'plain_text',
      function: (arguments) => plainText(arguments[0] as String),
      argumentCount: const AllowedArgumentCount(1),
      deterministic: true,
      directOnly: false,
    );
    _db.execute('PRAGMA foreign_keys = ON');
    _db.execute('PRAGMA journal_mode = WAL');
    _migrate();
  }

  factory Store.open(String path) {
    final db = sqlite3.open(path);
    try {
      return Store._(db);
    } catch (_) {
      // An upgrade failed: let go of the file, so a later try can open it.
      db.close();
      rethrow;
    }
  }
  factory Store.inMemory() => Store._(sqlite3.openInMemory());

  final Database _db;

  void close() => _db.close();

  void _migrate() {
    _step(1, () {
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
    });
    _step(2, () {
      // Whether a post's content counts have been taken: posts saved before
      // version 2 have zeros that mean "not counted yet", not "none".
      _db.execute('''
        ALTER TABLE posts ADD COLUMN counted INTEGER NOT NULL DEFAULT 0;
        CREATE INDEX events_by_kind ON events (kind, post_id);
      ''');
    });
    _step(3, () {
      // Which model a post's embeddings came from (null: not embedded yet), so
      // a new model embeds everything again rather than mixing two spaces.
      _db.execute('ALTER TABLE posts ADD COLUMN embedded_with TEXT');
    });
    _step(4, () {
      // Posts you saved for later, which the Continue tab keeps.
      _db.execute('''
        CREATE TABLE saved (
          post_id INTEGER PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
          at INTEGER NOT NULL
        )
      ''');
    });
    _step(5, () {
      // Posts' words, for search (Ctrl+P), kept in step with the posts by
      // triggers. Its rowid is the post's id. Porter stemming, so "reading"
      // finds "read"; unicode61 folds case and accents.
      _db.execute('''
        CREATE VIRTUAL TABLE post_text USING fts5(
          title, body, tokenize = 'porter unicode61 remove_diacritics 2'
        );
        INSERT INTO post_text (rowid, title, body)
          SELECT id, title, plain_text(html) FROM posts;
        CREATE TRIGGER post_text_insert AFTER INSERT ON posts BEGIN
          INSERT INTO post_text (rowid, title, body)
            VALUES (new.id, new.title, plain_text(new.html));
        END;
        CREATE TRIGGER post_text_update AFTER UPDATE OF title, html ON posts
          WHEN old.title IS NOT new.title OR old.html IS NOT new.html BEGIN
          UPDATE post_text SET title = new.title, body = plain_text(new.html)
            WHERE rowid = old.id;
        END;
        CREATE TRIGGER post_text_delete AFTER DELETE ON posts BEGIN
          DELETE FROM post_text WHERE rowid = old.id;
        END;
      ''');
      // What came of looking at a post's page for the rest of its text
      // (null: not looked yet); see ArticleState.
      _db.execute('ALTER TABLE posts ADD COLUMN article TEXT');
    });
    _step(6, () {
      // A post counts as read once it has a 'read' event, which can now come
      // after the 'open' (see Behaviour.markRead). Until now opening was
      // reading.
      _db.execute('''
        INSERT INTO events (post_id, kind, at)
          SELECT post_id, 'read', MIN(at) FROM events WHERE kind = 'open' GROUP BY post_id
      ''');
    });
    _step(7, () {
      // Your own name for a blog (null: the feed's), kept when the feed
      // renames itself.
      _db.execute('ALTER TABLE feeds ADD COLUMN name TEXT');
    });
    _step(8, () {
      // Whether the posts show the article each links to (Blog.fetchLinks).
      _db.execute('ALTER TABLE feeds ADD COLUMN fetch_links INTEGER NOT NULL DEFAULT 0');
    });
    _step(9, () {
      // Home's order as the ranker last drew it, to show as Larder starts.
      _db.execute('''
        CREATE TABLE home_order (
          post_id INTEGER PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
          place INTEGER NOT NULL
        )
      ''');
    });
    _step(10, () {
      // When Home's order was drawn, as it holds for the day.
      _db.execute('ALTER TABLE home_order ADD COLUMN drawn_at INTEGER NOT NULL DEFAULT 0');
    });
    _step(11, () {
      // Why each post is on Home, as shown under it (null: nothing to say).
      _db.execute('ALTER TABLE home_order ADD COLUMN reason TEXT');
    });
    _step(12, () {
      // For suggesting blogs: what came of looking at the sites that posts you
      // liked link to (the columns after checked_at are null where there is no
      // blog); the posts that link to each site, looked at or not; and the
      // sites never to suggest.
      _db.execute('''
        CREATE TABLE linked_sites (
          site TEXT PRIMARY KEY,
          outcome TEXT NOT NULL,
          checked_at INTEGER NOT NULL,
          feed_url TEXT,
          site_url TEXT,
          title TEXT,
          expected REAL,
          posts_per_week REAL,
          best_post TEXT
        );
        CREATE TABLE site_links (
          site TEXT NOT NULL,
          post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
          value REAL NOT NULL,
          PRIMARY KEY (site, post_id)
        );
        CREATE INDEX site_links_by_post ON site_links (post_id);
        CREATE TABLE unwanted_sites (site TEXT PRIMARY KEY);
      ''');
    });
    _step(13, () {
      // What a blog found is about, and what you said to those suggested, with
      // what was known of each as you did: links and posts change later.
      _db.execute('''
        ALTER TABLE linked_sites ADD COLUMN topic BLOB;
        ALTER TABLE linked_sites ADD COLUMN embedded_with TEXT;
        CREATE TABLE suggestion_answers (
          feed_url TEXT PRIMARY KEY,
          subscribed INTEGER NOT NULL,
          answered_at INTEGER NOT NULL,
          expected REAL NOT NULL,
          posts_per_week REAL NOT NULL,
          support REAL NOT NULL,
          topic BLOB,
          embedded_with TEXT
        );
      ''');
    });
  }

  /// Runs one upgrade, to [version], if the file is older: all of it or
  /// none, so quitting halfway never leaves a file that is neither version
  /// (which would fail the next start, half-upgraded).
  void _step(int version, void Function() upgrade) {
    if (_db.userVersion >= version) return;
    _inTransaction(() {
      upgrade();
      _db.userVersion = version;
    });
  }

  /// Runs [change] so that all of it is kept, or if it throws, none.
  void _inTransaction(void Function() change) {
    _db.execute('BEGIN');
    try {
      change();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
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
  List<Blog> blogs() => _blogs('ORDER BY shown COLLATE NOCASE', const []);

  Blog? blog(int blogId) => _blogs('WHERE id = ?', [blogId]).firstOrNull;

  List<Blog> _blogs(String where, List<Object?> parameters) => [
    for (final row in _db.select('''
      SELECT feeds.*, COALESCE(feeds.name, feeds.title) AS shown,
             (SELECT MAX(published) FROM posts WHERE feed_id = feeds.id) AS last_post
      FROM feeds $where
    ''', parameters))
      Blog(
        id: row['id'] as int,
        feedUrl: Uri.parse(row['url'] as String),
        title: row['shown'] as String,
        feedTitle: row['name'] == null ? null : row['title'] as String,
        siteUrl: _uri(row['site_url']),
        level: Level.values.byName(row['level'] as String),
        lastFetch: _time(row['last_fetch']),
        lastPost: _time(row['last_post']),
        error: row['error'] as String?,
        followed: _time(row['added'])!,
        fetchLinks: row['fetch_links'] == 1,
      ),
  ];

  /// Turns [Blog.fetchLinks] on or off for [blogId]. Either way its posts
  /// are looked at afresh: turned on, the ones already looked at have their
  /// linked articles fetched; turned off, the ones that showed a linked
  /// article go back to the feed's text with the next refresh (those still
  /// in the feed: what dropped out of it keeps the article). That refresh
  /// asks for the whole feed, since one with nothing new would send no text.
  void setFetchLinks(int blogId, bool fetchLinks) {
    _inTransaction(() {
      _db.execute(
        'UPDATE feeds SET fetch_links = ?, etag = NULL, last_modified = NULL WHERE id = ?',
        [if (fetchLinks) 1 else 0, blogId],
      );
      _db.execute(
        fetchLinks
            ? "UPDATE posts SET article = NULL WHERE feed_id = ? AND article IN ('feed', 'nothingMore', 'failed')"
            : "UPDATE posts SET article = NULL WHERE feed_id = ? AND article = 'linked'",
        [blogId],
      );
    });
  }

  /// Gives [blogId] your own [name], or with null or blank, its feed's title
  /// back.
  void rename(int blogId, String? name) {
    final trimmed = name?.trim();
    _db.execute('UPDATE feeds SET name = ? WHERE id = ?', [
      trimmed == null || trimmed.isEmpty ? null : trimmed,
      blogId,
    ]);
  }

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

  /// Takes back the last failure of each of [blogIds], so they are checked
  /// again as usual: it was the computer that was offline, not the blogs. What
  /// went wrong still shows until a check works.
  void excuseFailures(Iterable<int> blogIds) {
    // Ids are ints, so joining them into the query is safe.
    _db.execute(
      'UPDATE feeds SET failures = MAX(failures - 1, 0), retry_after = NULL '
      'WHERE id IN (${blogIds.join(',')})',
    );
  }

  // --- posts ---

  /// Saves [posts] for a blog, returning how many were new. A post already
  /// saved (same guid) has its title and text updated, since authors fix
  /// typos, but keeps its id and history.
  ///
  /// A post without a date gets the time it was first seen, so it sorts as
  /// new when it appears and stays put after that. So does one dated in the
  /// future (a wrong clock, a scheduled post), which would otherwise sit above
  /// everything until its date came.
  ///
  /// [counts], by guid, are each post's content counts where they were taken
  /// (on the refresh's background isolate); posts without are counted later.
  int savePosts(
    int blogId,
    List<ParsedPost> posts, {
    Map<String, ContentCounts> counts = const {},
    DateTime? now,
  }) {
    final seen = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final before = _count(blogId);
    final insert = _db.prepare('''
      INSERT INTO posts (feed_id, guid, title, url, published, html, word_count, first_seen,
                         picture_count, table_count, equation_count, code_count, counted)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (feed_id, guid) DO UPDATE SET
        title = excluded.title, url = excluded.url,
        -- A post whose whole text came from its page (see saveArticle) keeps
        -- it: the feed only has the beginning. (SET reads the row as it was.)
        html = CASE WHEN $_fetched THEN posts.html ELSE excluded.html END,
        word_count = CASE WHEN $_fetched THEN posts.word_count ELSE excluded.word_count END,
        picture_count = CASE WHEN $_fetched THEN posts.picture_count ELSE excluded.picture_count END,
        table_count = CASE WHEN $_fetched THEN posts.table_count ELSE excluded.table_count END,
        equation_count = CASE WHEN $_fetched THEN posts.equation_count
                              ELSE excluded.equation_count END,
        code_count = CASE WHEN $_fetched THEN posts.code_count ELSE excluded.code_count END,
        counted = CASE WHEN $_fetched THEN posts.counted ELSE excluded.counted END,
        -- Every refresh saves the whole feed again; only a post whose text
        -- changed needs embedding again, or looking at its page again.
        embedded_with = CASE WHEN ($_fetched OR posts.html = excluded.html)
                                  AND posts.title = excluded.title
                             THEN posts.embedded_with END,
        article = CASE WHEN $_fetched OR posts.html = excluded.html THEN posts.article END
    ''');
    try {
      _inTransaction(() {
        for (final post in posts) {
          final counted = counts[post.guid];
          final c = counted ?? ContentCounts.none;
          insert.execute([
            blogId,
            post.guid,
            post.title.isEmpty ? '(untitled)' : post.title,
            post.url?.toString(),
            math.min(post.published?.millisecondsSinceEpoch ?? seen, seen),
            post.html,
            wordCount(post.html),
            seen,
            c.pictures,
            c.tables,
            c.equations,
            c.code,
            counted == null ? 0 : 1,
          ]);
        }
      });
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

  /// How many posts a week each blog publishes, by blog id ([postingRate]).
  Map<int, double> postsPerWeek({required DateTime now}) => {
    for (final row in _db.select(
      '''SELECT feed_id, COUNT(*) AS posts, MIN(published) AS oldest FROM (
        SELECT feed_id, published, ROW_NUMBER() OVER (
          PARTITION BY feed_id ORDER BY published DESC, id DESC
        ) AS place FROM posts
      ) WHERE place <= ? GROUP BY feed_id''',
      [postsForRate],
    ))
      row['feed_id'] as int: postingRate(
        row['posts'] as int,
        oldest: _time(row['oldest'])!,
        now: now,
      ),
  };

  /// The posts with [ids], in that order (any since deleted left out).
  List<Post> postsWithIds(List<int> ids) {
    if (ids.isEmpty) return const [];
    // Ids are ints, so joining them into the query is safe.
    final byId = {
      for (final post in _posts('WHERE posts.id IN (${ids.join(',')})', const [])) post.id: post,
    };
    return [for (final id in ids) ?byId[id]];
  }

  /// Ids of posts published since [since] that you have not read or turned down.
  List<int> unreadSince(DateTime since) => [
    for (final row in _db.select(
      '''
      SELECT id FROM posts WHERE published >= ? AND NOT EXISTS (
        SELECT 1 FROM events
        WHERE events.post_id = posts.id AND events.kind IN ('read', 'turn_down')
      )
      ''',
      [since.millisecondsSinceEpoch],
    ))
      row['id'] as int,
  ];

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
      SELECT posts.id, posts.feed_id, COALESCE(feeds.name, feeds.title) AS blog, posts.title,
             posts.url,
             posts.published, posts.word_count, posts.picture_count, posts.table_count,
             posts.equation_count, posts.code_count, posts.article,
             EXISTS (
               SELECT 1 FROM events WHERE events.post_id = posts.id AND events.kind = 'read'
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
        counts: ContentCounts(
          pictures: row['picture_count'] as int,
          tables: row['table_count'] as int,
          equations: row['equation_count'] as int,
          code: row['code_count'] as int,
        ),
        read: row['read'] == 1,
        paywalled: row['article'] == ArticleState.paywalled.name,
      ),
  ];

  /// Posts with every word of [typed] in them (the last may be unfinished),
  /// best match first, each with a line of its text around the matches.
  /// A match in the title counts for more than one in the body.
  List<({Post post, String snippet, List<Span> spans})> searchText(String typed, {int limit = 40}) {
    final query = textQuery(typed);
    if (query == null) return const [];
    final matches = _db.select(
      '''
      SELECT rowid AS id, snippet(post_text, 1, ?, ?, '…', 16) AS snippet
      FROM post_text WHERE post_text MATCH ?
      ORDER BY bm25(post_text, 4.0, 1.0) LIMIT ?
      ''',
      [matchStart, matchEnd, query, limit],
    );
    if (matches.isEmpty) return const [];
    final byId = {
      for (final post in postsWithIds([for (final row in matches) row['id'] as int])) post.id: post,
    };
    final found = <({Post post, String snippet, List<Span> spans})>[];
    for (final row in matches) {
      final post = byId[row['id']];
      if (post == null) continue;
      final (snippet, spans) = unmark(row['snippet'] as String);
      found.add((post: post, snippet: snippet, spans: spans));
    }
    return found;
  }

  /// Posts whose content has not been counted yet (saved before counting
  /// existed, or by a path that did not count), a batch at a time.
  List<({int id, String html, Uri? url})> uncountedPosts({int limit = 200}) => [
    for (final row in _db.select(
      'SELECT id, html, url FROM posts WHERE counted = 0 ORDER BY published DESC LIMIT ?',
      [limit],
    ))
      (id: row['id'] as int, html: row['html'] as String, url: _uri(row['url'])),
  ];

  void saveCounts(Map<int, ContentCounts> counts) {
    _inTransaction(() {
      for (final MapEntry(key: id, value: c) in counts.entries) {
        _db.execute(
          'UPDATE posts SET picture_count = ?, table_count = ?, equation_count = ?, '
          'code_count = ?, counted = 1 WHERE id = ?',
          [c.pictures, c.tables, c.equations, c.code, id],
        );
      }
    });
  }

  // --- what posts are about ---

  /// Posts not yet embedded by [model], newest first.
  List<({int id, String title, String html})> unembeddedPosts(String model, {int limit = 8}) => [
    for (final row in _db.select(
      'SELECT id, title, html FROM posts WHERE embedded_with IS NOT ? '
      'ORDER BY published DESC LIMIT ?',
      [model, limit],
    ))
      (id: row['id'] as int, title: row['title'] as String, html: row['html'] as String),
  ];

  /// Keeps [postId]'s vectors, made by [model]. A post whose embedding failed
  /// is saved with none, so it is not tried again until the model changes.
  void saveEmbedding(int postId, String model, {Float32List? title, Float32List? body}) =>
      _db.execute(
        'UPDATE posts SET title_embedding = ?, body_embedding = ?, embedded_with = ? WHERE id = ?',
        [_bytes(title), _bytes(body), model, postId],
      );

  /// Every post's vectors from [model], by post id. Posts without them are left
  /// out; a post with a title but no body has a null body.
  Map<int, ({Float32List title, Float32List? body})> embeddings(String model) => {
    for (final row in _db.select(
      'SELECT id, title_embedding, body_embedding FROM posts '
      'WHERE embedded_with = ? AND title_embedding IS NOT NULL',
      [model],
    ))
      row['id'] as int: (
        title: _floats(row['title_embedding'])!,
        body: _floats(row['body_embedding']),
      ),
  };

  /// What the ranker needs about posts: every post, or those in [ids], with
  /// their vectors from [model] when there is one.
  List<PostFacts> postFacts({String? model, Iterable<int>? ids}) {
    if (ids != null && ids.isEmpty) return const [];
    // Ids are ints, so joining them into the query is safe.
    final where = ids == null ? '' : 'WHERE posts.id IN (${ids.join(',')})';
    return [
      for (final row in _db.select(
        'SELECT id, feed_id, title, word_count, first_seen, '
        'CASE WHEN embedded_with = ? THEN title_embedding END AS title_vector, '
        'CASE WHEN embedded_with = ? THEN body_embedding END AS body_vector '
        'FROM posts $where',
        [model, model],
      ))
        PostFacts(
          id: row['id'] as int,
          blogId: row['feed_id'] as int,
          title: row['title'] as String,
          words: row['word_count'] as int,
          firstSeen: _time(row['first_seen'])!,
          titleVector: _floats(row['title_vector']),
          bodyVector: _floats(row['body_vector']),
        ),
    ];
  }

  // --- blogs to suggest ---

  /// The posts in [liked] (how much you liked each, by id), to search for links.
  List<LikedPost> likedPosts(Map<int, double> liked) {
    if (liked.isEmpty) return const [];
    return [
      // Ids are ints, so joining them into the query is safe.
      for (final row in _db.select('''
        SELECT posts.id, posts.feed_id, posts.url, posts.html, feeds.fetch_links
        FROM posts JOIN feeds ON feeds.id = posts.feed_id
        WHERE posts.id IN (${liked.keys.join(',')})
      '''))
        LikedPost(
          id: row['id'] as int,
          blogId: row['feed_id'] as int,
          url: _uri(row['url']),
          html: row['html'] as String,
          value: liked[row['id']]!,
          isLink: row['fetch_links'] == 1,
        ),
    ];
  }

  /// The sites of the blogs you follow.
  Set<String> followedSites() => {
    for (final row in _db.select('SELECT url, site_url FROM feeds')) ...[
      siteOf(Uri.parse(row['url'] as String)),
      if (_uri(row['site_url']) case final siteUrl?) siteOf(siteUrl),
    ],
  };

  /// Each site looked at, with when to look again.
  Map<String, DateTime> sitesLookedAt() => {
    for (final row in _db.select('SELECT site, outcome, checked_at FROM linked_sites'))
      row['site'] as String: _time(row['checked_at'])!
          .add(SiteOutcome.values.byName(row['outcome'] as String).lookAgainAfter),
  };

  /// How many sites have been looked at since [time].
  int sitesLookedAtSince(DateTime time) =>
      _db.select('SELECT COUNT(*) AS n FROM linked_sites WHERE checked_at >= ?', [
            time.millisecondsSinceEpoch,
          ]).first['n']
          as int;

  /// Notes what came of looking at [site], with the blog if one was [found],
  /// its topic from the embedding [model].
  void saveSite(
    String site,
    SiteOutcome outcome, {
    required DateTime at,
    SuggestedBlog? found,
    String? model,
  }) => _db.execute(
    '''
        INSERT INTO linked_sites (site, outcome, checked_at, feed_url, site_url, title, expected,
                                  posts_per_week, best_post, topic, embedded_with)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT (site) DO UPDATE SET
          outcome = excluded.outcome, checked_at = excluded.checked_at,
          feed_url = excluded.feed_url, site_url = excluded.site_url, title = excluded.title,
          expected = excluded.expected, posts_per_week = excluded.posts_per_week,
          best_post = excluded.best_post, topic = excluded.topic,
          embedded_with = excluded.embedded_with
        ''',
    [
      site,
      outcome.name,
      at.millisecondsSinceEpoch,
      found?.feedUrl.toString(),
      found?.siteUrl.toString(),
      found?.title,
      found?.expected,
      found?.postsPerWeek,
      found?.bestPost,
      _bytes(found?.topic),
      model,
    ],
  );

  /// Keeps which posts link to each of [sites], in place of what was kept
  /// before.
  void saveSiteLinks(Map<String, LinkedSite> sites) => _inTransaction(() {
    _db.execute('DELETE FROM site_links');
    for (final MapEntry(key: site, value: linked) in sites.entries) {
      for (final post in linked.posts.values) {
        // Only if it still exists: its blog may have gone in the meantime.
        _db.execute(
          'INSERT INTO site_links (site, post_id, value) SELECT ?, id, ? FROM posts WHERE id = ?',
          [site, post.value, post.id],
        );
      }
    }
  });

  /// The blogs found that posts you liked link to, less those you follow or do
  /// not want. Each has its topic if that is from the embedding [model].
  List<SuggestedBlog> foundBlogs({String? model}) {
    final links = <String, List<BlogLink>>{};
    for (final row in _db.select('''
      SELECT site_links.site, site_links.value, posts.title AS post,
             COALESCE(feeds.name, feeds.title) AS blog
      FROM site_links JOIN posts ON posts.id = site_links.post_id
      JOIN feeds ON feeds.id = posts.feed_id
      WHERE site_links.site IN (SELECT site FROM linked_sites WHERE outcome = 'found')
      ORDER BY site_links.value DESC, posts.id DESC
    ''')) {
      (links[row['site'] as String] ??= []).add(
        BlogLink(
          blogTitle: row['blog'] as String,
          postTitle: row['post'] as String,
          value: row['value'] as double,
        ),
      );
    }
    final followed = followedSites();
    return [
      for (final row in _db.select('''
        SELECT * FROM linked_sites
        WHERE outcome = 'found' AND site NOT IN (SELECT site FROM unwanted_sites)
          AND feed_url NOT IN (SELECT url FROM feeds)
      '''))
        if (links[row['site']] case final links? when !followed.contains(row['site']))
          SuggestedBlog(
            site: row['site'] as String,
            feedUrl: Uri.parse(row['feed_url'] as String),
            siteUrl: Uri.parse(row['site_url'] as String),
            title: row['title'] as String,
            expected: row['expected'] as double,
            postsPerWeek: row['posts_per_week'] as double,
            bestPost: row['best_post'] as String?,
            topic: row['embedded_with'] == model ? _floats(row['topic']) : null,
            links: links,
          ),
    ];
  }

  /// Sites not to suggest: you said so, or unsubscribed from their blog.
  Set<String> unwantedSites() => {
    for (final row in _db.select('SELECT site FROM unwanted_sites')) row['site'] as String,
  };

  /// Never suggests the blog on [site] with the feed [feedUrl], on that site
  /// or another that led to it.
  void neverSuggest(String site, Uri feedUrl) => _db.execute(
    'INSERT OR IGNORE INTO unwanted_sites (site) '
    'SELECT ? UNION SELECT site FROM linked_sites WHERE feed_url = ?',
    [site, '$feedUrl'],
  );

  /// Keeps what you said to [blog], suggested to you, its topic from the
  /// embedding [model].
  void saveAnswer(
    SuggestedBlog blog, {
    required bool subscribed,
    required DateTime at,
    String? model,
  }) {
    final signs = blog.signs;
    _db.execute(
      '''
      INSERT OR REPLACE INTO suggestion_answers
        (feed_url, subscribed, answered_at, expected, posts_per_week, support, topic, embedded_with)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        '${blog.feedUrl}',
        subscribed ? 1 : 0,
        at.millisecondsSinceEpoch,
        signs.expected,
        signs.postsPerWeek,
        signs.support,
        _bytes(signs.topic),
        model,
      ],
    );
  }

  /// If you follow [feedUrl] because it was suggested, makes that a no after
  /// all: you have unsubscribed.
  void takeBackSubscribing(Uri feedUrl) =>
      _db.execute('UPDATE suggestion_answers SET subscribed = 0 WHERE feed_url = ?', ['$feedUrl']);

  /// What you said to the blogs suggested, the newest [answersUsed], each with
  /// its topic if that is from the embedding [model].
  List<Answer> suggestionAnswers({String? model}) => [
    for (final row in _db.select(
      'SELECT * FROM suggestion_answers ORDER BY answered_at DESC LIMIT ?',
      [answersUsed],
    ))
      (
        blog: BlogSigns(
          expected: row['expected'] as double,
          postsPerWeek: row['posts_per_week'] as double,
          support: row['support'] as double,
          topic: row['embedded_with'] == model ? _floats(row['topic']) : null,
        ),
        subscribed: row['subscribed'] == 1,
      ),
  ];

  // --- what you do ---
  //
  // Each signal is a raw event (PLAN.md §3); scores are worked out from them.
  //
  //     open        you opened the post in the reader
  //     queue       you opened it in a tab behind, to look at later
  //     depth       how far through the post you got, 0 to 1 (the largest so far)
  //     dwell       seconds of active reading, in pieces: their sum is the total
  //     impression  its row was on screen on Home; the value is the row's place
  //     rate        you rated it (the stars), or took the rating away (0)

  void _record(int postId, String kind, {double? value, DateTime? at}) => _db.execute(
    'INSERT INTO events (post_id, kind, at, value) VALUES (?, ?, ?, ?)',
    [postId, kind, (at ?? DateTime.now()).millisecondsSinceEpoch, value],
  );

  /// Records that you opened [postId] in the reader (a signal for the
  /// ranker, read or not).
  void recordOpen(int postId, {DateTime? at}) => _record(postId, 'open', at: at);

  /// Records that you put [postId] in a tab behind, to look at later: you
  /// picked it, so it was not passed over, though you have not opened it yet.
  void recordQueued(int postId, {DateTime? at}) => _record(postId, 'queue', at: at);

  /// Records that [postId] counts as read: it leaves Home, and lists dim it.
  /// Once is enough.
  void recordRead(int postId, {DateTime? at}) {
    final already = _db.select("SELECT 1 FROM events WHERE post_id = ? AND kind = 'read' LIMIT 1", [
      postId,
    ]);
    if (already.isEmpty) _record(postId, 'read', at: at);
  }

  /// Records that you are not interested in [postId]: Home no longer has it.
  void recordTurnedDown(int postId, {DateTime? at}) => _record(postId, 'turn_down', at: at);

  bool isTurnedDown(int postId) => _db.select(
    "SELECT 1 FROM events WHERE post_id = ? AND kind = 'turn_down' LIMIT 1",
    [postId],
  ).isNotEmpty;

  void recordDepth(int postId, double depth, {DateTime? at}) =>
      _record(postId, 'depth', value: depth.clamp(0.0, 1.0), at: at);

  void recordDwell(int postId, Duration active, {DateTime? at}) =>
      _record(postId, 'dwell', value: active.inMilliseconds / 1000, at: at);

  void recordImpression(int postId, int position, {DateTime? at}) =>
      _record(postId, 'impression', value: position.toDouble(), at: at);

  /// Your rating of [postId], in stars (0.5 to 5), or null.
  double? rating(int postId) =>
      (_db.select('SELECT stars FROM ratings WHERE post_id = ?', [postId]).firstOrNull?['stars']
              as num?)
          ?.toDouble();

  /// Rates [postId], or with null takes its rating away. The ratings table
  /// holds the current rating; the events keep every change.
  void setRating(int postId, double? stars, {DateTime? at}) {
    final when = at ?? DateTime.now();
    if (stars == null) {
      _db.execute('DELETE FROM ratings WHERE post_id = ?', [postId]);
    } else {
      _db.execute(
        'INSERT INTO ratings (post_id, stars, at) VALUES (?, ?, ?) '
        'ON CONFLICT (post_id) DO UPDATE SET stars = excluded.stars, at = excluded.at',
        [postId, stars, when.millisecondsSinceEpoch],
      );
    }
    _record(postId, 'rate', value: stars ?? 0, at: when);
  }

  /// For each post you have spent time reading: how far you got and for how
  /// long, all sessions together, with what the read time model needs.
  List<ReadingRecord> readingRecords() => [
    for (final row in _db.select('''
      SELECT posts.id, posts.feed_id, posts.word_count, posts.picture_count,
             posts.table_count, posts.equation_count, posts.code_count,
             MAX(CASE WHEN events.kind = 'depth' THEN events.value END) AS depth,
             SUM(CASE WHEN events.kind = 'dwell' THEN events.value END) AS seconds
      FROM posts JOIN events ON events.post_id = posts.id
      WHERE events.kind IN ('depth', 'dwell')
      GROUP BY posts.id
      HAVING seconds > 0
    '''))
      ReadingRecord(
        postId: row['id'] as int,
        blogId: row['feed_id'] as int,
        words: row['word_count'] as int,
        counts: ContentCounts(
          pictures: row['picture_count'] as int,
          tables: row['table_count'] as int,
          equations: row['equation_count'] as int,
          code: row['code_count'] as int,
        ),
        depth: (row['depth'] as num? ?? 0).toDouble(),
        activeTime: Duration(milliseconds: ((row['seconds'] as num) * 1000).round()),
      ),
  ];

  /// Everything you did with each post you did anything with, of every post or
  /// those in [ids]: what the ranker learns from (PLAN.md §5).
  List<PostHistory> histories({Iterable<int>? ids}) {
    if (ids != null && ids.isEmpty) return const [];
    // Ids are ints, so joining them into the query is safe.
    final amongIds = ids == null ? '' : 'AND events.post_id IN (${ids.join(',')})';
    final impressions = <int, List<({int place, DateTime at})>>{};
    for (final row in _db.select(
      "SELECT post_id, value, at FROM events WHERE kind = 'impression' $amongIds ORDER BY at",
    )) {
      (impressions[row['post_id'] as int] ??= []).add((
        place: (row['value'] as num).round(),
        at: _time(row['at'])!,
      ));
    }
    return [
      for (final row in _db.select('''
        SELECT posts.id, posts.feed_id, posts.title, posts.published, posts.first_seen,
               posts.word_count, posts.picture_count, posts.table_count,
               posts.equation_count, posts.code_count, ratings.stars,
               EXISTS (SELECT 1 FROM saved WHERE saved.post_id = posts.id) AS saved,
               MIN(CASE WHEN events.kind = 'open' THEN events.at END) AS first_open,
               MIN(CASE WHEN events.kind = 'queue' THEN events.at END) AS first_queued,
               MAX(CASE WHEN events.kind IN ('open', 'depth', 'dwell') THEN events.at END)
                 AS last_reading,
               MAX(CASE WHEN events.kind = 'depth' THEN events.value END) AS depth,
               SUM(CASE WHEN events.kind = 'dwell' THEN events.value END) AS seconds,
               MAX(events.kind = 'turn_down') AS turned_down
        FROM posts JOIN events ON events.post_id = posts.id $amongIds
        LEFT JOIN ratings ON ratings.post_id = posts.id
        GROUP BY posts.id
      '''))
        PostHistory(
          postId: row['id'] as int,
          blogId: row['feed_id'] as int,
          title: row['title'] as String,
          published: _time(row['published'])!,
          firstSeen: _time(row['first_seen'])!,
          words: row['word_count'] as int,
          counts: ContentCounts(
            pictures: row['picture_count'] as int,
            tables: row['table_count'] as int,
            equations: row['equation_count'] as int,
            code: row['code_count'] as int,
          ),
          firstOpen: _time(row['first_open']),
          firstQueued: _time(row['first_queued']),
          lastReading: _time(row['last_reading']),
          saved: row['saved'] == 1,
          turnedDown: row['turned_down'] == 1,
          depth: (row['depth'] as num? ?? 0).toDouble(),
          activeTime: Duration(milliseconds: ((row['seconds'] as num? ?? 0) * 1000).round()),
          stars: (row['stars'] as num?)?.toDouble(),
          impressions: impressions[row['id'] as int] ?? const [],
        ),
    ];
  }

  // --- Continue ---

  bool isSaved(int postId) =>
      _db.select('SELECT 1 FROM saved WHERE post_id = ?', [postId]).isNotEmpty;

  /// Saves [postId] for later, or with false takes it off the list.
  void setSaved(int postId, bool saved, {DateTime? at}) => saved
      ? _db.execute('INSERT OR IGNORE INTO saved (post_id, at) VALUES (?, ?)', [
          postId,
          (at ?? DateTime.now()).millisecondsSinceEpoch,
        ])
      : _db.execute('DELETE FROM saved WHERE post_id = ?', [postId]);

  /// Saved posts, the most recently saved first.
  List<Post> savedPosts() => _posts(
    'JOIN saved ON saved.post_id = posts.id ORDER BY saved.at DESC, posts.id DESC',
    const [],
  );

  /// Posts you started and stopped partway through: opened, read for at
  /// least [minimumTime] or to [minimumDepth], not as far as [through], last
  /// read since [since], and not saved (those are listed apart). The most
  /// recently read first, each with how far you got.
  List<({Post post, double depth})> startedPosts({
    required DateTime since,
    required double through,
    double minimumDepth = 0.1,
    Duration minimumTime = const Duration(seconds: 30),
  }) {
    final rows = _db.select(
      '''
      SELECT post_id, MAX(CASE WHEN kind = 'depth' THEN value END) AS depth,
             SUM(CASE WHEN kind = 'dwell' THEN value END) AS seconds, MAX(at) AS last
      FROM events
      WHERE kind IN ('open', 'depth', 'dwell')
        AND post_id NOT IN (SELECT post_id FROM saved)
      GROUP BY post_id
      HAVING SUM(kind = 'open') > 0 AND last >= ?
         AND COALESCE(depth, 0) < ?
         AND (COALESCE(depth, 0) >= ? OR COALESCE(seconds, 0) >= ?)
      ORDER BY last DESC
    ''',
      [since.millisecondsSinceEpoch, through, minimumDepth, minimumTime.inSeconds],
    );
    final depths = {
      for (final row in rows) row['post_id'] as int: (row['depth'] as num? ?? 0).toDouble(),
    };
    return [
      for (final post in postsWithIds(depths.keys.toList())) (post: post, depth: depths[post.id]!),
    ];
  }

  // --- fitted models ---

  /// Keeps a fitted model ([model] names which: "read time", later "ranker"),
  /// as JSON, with how it did on held-out data and whether it is in use.
  void saveFit(String model, String fitted, {String heldOut = '{}', bool adopted = true}) {
    _db.execute(
      'INSERT INTO fits (at, model, hyperparameters, held_out, adopted) VALUES (?, ?, ?, ?, ?)',
      [DateTime.now().millisecondsSinceEpoch, model, fitted, heldOut, adopted ? 1 : 0],
    );
    _db.execute(
      'DELETE FROM fits WHERE model = ?1 AND id NOT IN '
      '(SELECT id FROM fits WHERE model = ?1 ORDER BY id DESC LIMIT ?2)',
      [model, fitsKept],
    );
  }

  /// How many fits of each model are kept: there are several a day.
  static const fitsKept = 200;

  /// Keeps [postIds] as Home's order, drawn [at] (or now), for the next start,
  /// with the [reasons] they are there, by post id.
  void saveHomeOrder(List<int> postIds, {Map<int, String> reasons = const {}, DateTime? at}) =>
      _inTransaction(() {
        final drawnAt = (at ?? DateTime.now()).millisecondsSinceEpoch;
        _db.execute('DELETE FROM home_order');
        for (final (place, id) in postIds.indexed) {
          // Only if it still exists: its blog may have gone as the order was drawn.
          _db.execute(
            'INSERT INTO home_order (post_id, place, drawn_at, reason) '
            'SELECT id, ?, ?, ? FROM posts WHERE id = ?',
            [place, drawnAt, reasons[id], id],
          );
        }
      });

  /// Home's order as last saved, less posts since removed.
  List<int> homeOrder() => [
    for (final row in _db.select('SELECT post_id FROM home_order ORDER BY place'))
      row['post_id'] as int,
  ];

  /// Why posts are in Home's order as last saved, by post id.
  Map<int, String> homeReasons() => {
    for (final row in _db.select('SELECT post_id, reason FROM home_order WHERE reason NOT NULL'))
      row['post_id'] as int: row['reason'] as String,
  };

  /// When the order last saved was drawn, or null if there is none.
  DateTime? homeDrawnAt() => switch (_db.select('SELECT drawn_at FROM home_order LIMIT 1')) {
    [final row] => DateTime.fromMillisecondsSinceEpoch(row['drawn_at'] as int),
    _ => null,
  };

  /// The newest fit of [model] that was put in use, as saved.
  String? adoptedFit(String model) =>
      _db.select(
            'SELECT hyperparameters FROM fits WHERE model = ? AND adopted = 1 '
            'ORDER BY at DESC, id DESC LIMIT 1',
            [model],
          ).firstOrNull?['hyperparameters']
          as String?;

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

  /// Writes a copy of the whole library to [path], replacing any file
  /// there: consistent even while Larder is writing, since SQLite copies one
  /// moment of it.
  void backUpTo(String path) {
    // Made beside it first, so a failed backup leaves the old one whole.
    final beside = File('$path.new');
    if (beside.existsSync()) beside.deleteSync();
    _db.execute('VACUUM INTO ?', [beside.path]);
    beside.renameSync(path);
  }

  // --- whole articles ---

  /// Posts published since [since] whose page has not been looked at for
  /// the rest of their text, newest first.
  List<PageLookup> unlookedPosts({required DateTime since, int limit = 50}) => _pageLookups(
    'WHERE posts.article IS NULL AND posts.url IS NOT NULL AND posts.published >= ? '
    'ORDER BY posts.published DESC LIMIT ?',
    [since.millisecondsSinceEpoch, limit],
  );

  /// What looking at [postId]'s page needs, or null for a post without one.
  PageLookup? pageLookup(int postId) =>
      _pageLookups('WHERE posts.id = ? AND posts.url IS NOT NULL', [postId]).firstOrNull;

  List<PageLookup> _pageLookups(String where, List<Object?> parameters) => [
    for (final row in _db.select('''
      SELECT posts.id, posts.url, posts.title, posts.html, feeds.url AS feed_url, feeds.site_url,
             feeds.fetch_links
      FROM posts JOIN feeds ON feeds.id = posts.feed_id $where
    ''', parameters))
      PageLookup(
        postId: row['id'] as int,
        url: Uri.parse(row['url'] as String),
        title: row['title'] as String,
        feedHtml: row['html'] as String,
        blogAddresses: [Uri.parse(row['feed_url'] as String), ?_uri(row['site_url'])],
        fetchLinks: row['fetch_links'] == 1,
      ),
  ];

  /// What came of looking at [postId]'s page, null if not looked yet.
  ArticleState? articleState(int postId) {
    final value = _db.select('SELECT article FROM posts WHERE id = ?', [
      postId,
    ]).firstOrNull?['article'];
    return value == null ? null : ArticleState.values.byName(value as String);
  }

  /// Notes what came of looking at [postId]'s page, and with [html], the
  /// text found there, which takes the place of the feed's from now on: it
  /// is counted, embedded and indexed for search again.
  void saveArticle(int postId, ArticleState state, {String? html}) {
    if (html == null) {
      _db.execute('UPDATE posts SET article = ? WHERE id = ?', [state.name, postId]);
      return;
    }
    _db.execute(
      'UPDATE posts SET article = ?, html = ?, word_count = ?, counted = 0, embedded_with = NULL '
      'WHERE id = ?',
      [state.name, html, wordCount(html), postId],
    );
  }

  String? postHtml(int postId) =>
      _db.select('SELECT html FROM posts WHERE id = ?', [postId]).firstOrNull?['html'] as String?;
}

DateTime? _time(Object? millis) =>
    millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis as int, isUtc: true);

/// A vector as stored: its float32 bytes, little-endian as on every machine
/// Larder runs on.
Uint8List? _bytes(Float32List? vector) => vector == null ? null : Uint8List.sublistView(vector);

Float32List? _floats(Object? blob) =>
    blob == null ? null : Float32List.view(Uint8List.fromList(blob as List<int>).buffer);

Uri? _uri(Object? text) => text == null ? null : Uri.tryParse(text as String);

/// What you did with one post, as the read time model sees it.
class ReadingRecord {
  const ReadingRecord({
    required this.postId,
    required this.blogId,
    required this.words,
    required this.counts,
    required this.depth,
    required this.activeTime,
  });

  final int postId;
  final int blogId;
  final int words;
  final ContentCounts counts;

  /// The farthest you got through it, 0 to 1.
  final double depth;

  /// Time spent actively reading it, every session together.
  final Duration activeTime;
}

/// What you did with one post, for the ranker.
class PostHistory {
  const PostHistory({
    required this.postId,
    required this.blogId,
    required this.title,
    required this.published,
    required this.firstSeen,
    required this.words,
    required this.counts,
    required this.firstOpen,
    required this.depth,
    required this.activeTime,
    required this.stars,
    required this.impressions,
    this.firstQueued,
    this.lastReading,
    this.saved = false,
    this.turnedDown = false,
  });

  final int postId;
  final int blogId;
  final String title;
  final DateTime published;

  /// When Larder first saw it: the first refresh after it was published, or
  /// when you subscribed.
  final DateTime firstSeen;
  final int words;
  final ContentCounts counts;

  /// When you first opened it, or null if you never did.
  final DateTime? firstOpen;

  /// When you first put it in a tab behind, or null if you never did.
  final DateTime? firstQueued;

  /// When you last had it open in the reader.
  final DateTime? lastReading;

  /// Whether it is saved for later.
  final bool saved;

  /// Whether you said on Home that you are not interested.
  final bool turnedDown;

  /// When you first picked it, to read at once or later; null if never.
  DateTime? get firstPicked => switch ((firstOpen, firstQueued)) {
    (final open?, final queued?) => open.isBefore(queued) ? open : queued,
    (final open, final queued) => open ?? queued,
  };

  /// The farthest you got, 0 to 1.
  final double depth;
  final Duration activeTime;

  /// Your rating, or null.
  final double? stars;

  /// Each time its row was on screen on Home: the row's place (0 at the top)
  /// and when, oldest first.
  final List<({int place, DateTime at})> impressions;

  /// Picking a post longer after its row was shown than this was not a
  /// response to seeing it there.
  static const _respondsWithin = Duration(days: 1);

  /// Each time its row was shown up to when you picked it, and whether that
  /// showing is the one you picked it from: the last of them, not every one.
  List<({int place, DateTime at, bool picked})> get showings {
    final pickedAt = firstPicked;
    final before = [
      for (final shown in impressions)
        if (pickedAt == null || !shown.at.isAfter(pickedAt)) shown,
    ];
    return [
      for (final (i, shown) in before.indexed)
        (
          place: shown.place,
          at: shown.at,
          picked:
              pickedAt != null &&
              i == before.length - 1 &&
              pickedAt.difference(shown.at) <= _respondsWithin,
        ),
    ];
  }
}
