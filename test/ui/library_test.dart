// The background work Library does with the data: embedding posts.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/answers.dart';
import 'package:larder/core/discovery.dart';
import 'package:larder/core/feed.dart';
import 'package:larder/core/opml.dart';
import 'package:larder/core/settings.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/suggestions.dart';
import 'package:larder/ui/library.dart';

import '../core/fake_web.dart';
import '../core/tiny_model.dart';

void main() {
  late String model;
  setUpAll(() => model = writeTinyModel());
  tearDownAll(() => Directory(model).deleteSync(recursive: true));

  Store storeWithPosts(int count) => Store.inMemory()
    ..addBlog(
      Uri.parse('https://alice.example/feed'),
      ParsedFeed(
        title: 'Alice',
        siteUrl: null,
        posts: [
          for (var i = 0; i < count; i++)
            ParsedPost(
              guid: '$i',
              title: 'Post $i',
              url: null,
              published: DateTime.utc(2026, 12, 1 + i),
              html: '<p>The cat and the dog, $i.</p>',
            ),
        ],
      ),
    );

  test('embeds every post, more than one batch of them', () async {
    final store = storeWithPosts(11);
    final library = Library(store, modelFolder: model);
    addTearDown(library.dispose);
    await library.embedUnembedded();
    expect(store.unembeddedPosts('tiny test model'), isEmpty);
    expect(store.embeddings('tiny test model'), hasLength(11));
  });

  test('without a model, does nothing', () async {
    final store = storeWithPosts(2);
    final library = Library(store, modelFolder: '$model-missing');
    addTearDown(library.dispose);
    await library.embedUnembedded();
    expect(store.embeddings('tiny test model'), isEmpty);
  });

  test('closing while embedding stops cleanly', () async {
    final store = storeWithPosts(30);
    final library = Library(store, modelFolder: model);
    final embedding = library.embedUnembedded();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    library.dispose();
    await embedding;
  });

  /// Three blogs with history enough for the ranker: Blog 0 you read through,
  /// the others you pass over. The newest post of each is left unread. Their
  /// feeds are at [origin], and every post ends with [ending].
  Store storeWithHistory({String origin = 'https://blogs.example', String ending = ''}) {
    final now = DateTime.now();
    final store = Store.inMemory();
    for (var blog = 0; blog < 3; blog++) {
      store.addBlog(
        Uri.parse('$origin/$blog'),
        ParsedFeed(
          title: 'Blog $blog',
          siteUrl: null,
          posts: [
            for (var i = 0; i < 25; i++)
              ParsedPost(
                guid: '$i',
                title: 'Post $blog-$i about the ${blog == 0 ? 'cat' : 'dog'}',
                url: null,
                published: now.subtract(Duration(days: 40 - i)),
                html: '<p>The ${blog == 0 ? 'cat' : 'dog'} and the garden, part $i.</p>$ending',
              ),
          ],
        ),
        now: now.subtract(const Duration(days: 41)),
      );
    }
    for (final blog in store.blogs()) {
      for (final post in store.postsOf(blog.id).skip(1)) {
        final at = post.published.add(const Duration(hours: 1));
        store.recordImpression(post.id, 0, at: at);
        if (blog.title == 'Blog 0') {
          store
            ..recordOpen(post.id, at: at.add(const Duration(minutes: 1)))
            ..recordRead(post.id, at: at.add(const Duration(minutes: 1)))
            ..recordDepth(post.id, 1, at: at)
            ..recordDwell(post.id, const Duration(minutes: 1), at: at);
        }
      }
    }
    return store;
  }

  /// Waits, on the real clock, for work on other isolates to make [done] true.
  Future<void> until(bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!done()) {
      if (DateTime.now().isAfter(deadline)) fail('it never happened');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('with enough history: ranks Home and notes unread posts', () async {
    final store = storeWithHistory();
    final library = Library(store, modelFolder: model);
    addTearDown(library.dispose);
    await library.embedUnembedded();
    await library.refitRanking();
    expect(library.ranking, isNotNull);
    expect(store.adoptedFit(Library.rankerFit), isNotNull);

    // The first fit takes Home's order by the ranker, drawn on another
    // isolate: Blog 0's unread post, the one you would like, comes first.
    await until(() => library.home.firstOrNull?.blogTitle == 'Blog 0');
    expect(library.home.first.blogTitle, 'Blog 0');

    expect(library.homeReasonFor(library.home.first), isNotNull);

    final unread = store.postsOf(store.blogs().first.id).first;
    expect(library.noteFor(unread), startsWith('≈ '));
    final read = store.postsOf(store.blogs().first.id).last;
    expect(library.noteFor(read), isNull);
  });

  test('a post you keep passing over sinks on Home', () async {
    final store = storeWithHistory();
    final liked = store.blogs().firstWhere((blog) => blog.title == 'Blog 0');
    final ignored = store.postsOf(liked.id).first;
    final now = DateTime.now();
    for (var daysAgo = 12; daysAgo > 1; daysAgo--) {
      store.recordImpression(ignored.id, 0, at: now.subtract(Duration(days: daysAgo)));
    }
    // Worded like it, so expected to be as good, but ten days older: below it
    // if not for those days.
    store.savePosts(liked.id, [
      ParsedPost(
        guid: 'never shown',
        title: 'Post 0-25 about the cat',
        url: null,
        published: ignored.published.subtract(const Duration(days: 10)),
        html: '<p>The cat and the garden, part 25.</p>',
      ),
    ], now: now);
    // Room for both, however far it sinks.
    final library = Library(store, modelFolder: model, lists: const Lists(homeLength: 150));
    addTearDown(library.dispose);
    await library.embedUnembedded();
    final unranked = library.homeOrderNumber;
    await library.refitRanking();
    await until(() => library.homeOrderNumber > unranked);

    final titles = [for (final post in library.home) post.title];
    expect(titles, containsAllInOrder(['Post 0-25 about the cat', ignored.title]));
  });

  group('suggesting blogs', () {
    const links =
        '<p><a href="https://cats.example/1">Cats</a> <a href="https://dogs.example/1">Dogs</a> '
        '<a href="https://shop.example/">Shop</a></p>';

    /// The sites looked at, in order.
    late List<String> visited;

    NewBlog blogAbout(String subject, {Uri? feed}) => NewBlog(
      feedUrl: feed ?? Uri.parse('https://${subject}s.example/feed'),
      siteUrl: Uri.parse('https://${subject}s.example/'),
      title: 'All about ${subject}s',
      postsPerWeek: 1,
      newest: [
        for (var i = 0; i < 4; i++)
          NewPost(
            title: 'Post $i about the $subject',
            html: '<p>The $subject and the garden, part $i.</p>',
          ),
      ],
    );

    Future<NewBlog?> findOnFakeWeb(Uri page) async {
      visited.add(page.host);
      return switch (page.host) {
        'cats.example' => blogAbout('cat'),
        'dogs.example' => blogAbout('dog'),
        _ => throw const DiscoveryError('Found no feed.'),
      };
    }

    Future<Library> rankedLibrary({
      Store? store,
      Lists lists = const Lists(),
      DateTime Function() clock = DateTime.now,
      Future<NewBlog?> Function(Uri page)? find,
    }) async {
      final library = Library(
        store ?? storeWithHistory(ending: links),
        modelFolder: model,
        lists: lists,
        clock: clock,
        findBlog: find ?? findOnFakeWeb,
      );
      addTearDown(library.dispose);
      await library.embedUnembedded();
      await library.refitRanking();
      return library;
    }

    setUp(() => visited = []);

    List<String> titles(Library library) => [for (final blog in library.suggestions) blog.title];

    test('from the links in posts you liked, one on what you like to read about', () async {
      final library = await rankedLibrary();
      await library.lookForSuggestions();
      expect(visited, unorderedEquals(['cats.example', 'dogs.example', 'shop.example']));
      expect(titles(library), ['All about cats'], reason: 'you pass over posts about dogs');
      expect(library.suggestions.single.links.single.blogTitle, 'Blog 0');
    });

    test('once a day, and no site again the next', () async {
      var time = DateTime.now();
      final library = await rankedLibrary(clock: () => time);
      await library.lookForSuggestions();
      await library.lookForSuggestions();
      expect(visited, hasLength(3));
      time = time.add(const Duration(days: 1));
      await library.lookForSuggestions();
      expect(visited, hasLength(3));
      time = time.add(SiteOutcome.found.lookAgainAfter);
      await library.lookForSuggestions();
      expect(visited.skip(3), ['cats.example']);
    });

    test('not one you turned down, nor one you unsubscribed from', () async {
      final library = await rankedLibrary();
      await library.lookForSuggestions();
      library.dismissSuggestion(library.suggestions.single);
      expect(library.suggestions, isEmpty);

      library.unsubscribe(library.blogs.first.id);
      expect(library.store.unwantedSites(), containsAll(['cats.example', 'blogs.example']));
    });

    test('what you say to one is kept, to learn from; unsubscribing takes back a yes', () async {
      final web = await FakeWeb.start();
      addTearDown(web.close);
      web.pages['/feed'] = ('application/rss+xml', rssFeed('Cats', [('a', 'A cat', '')]));
      final library = await rankedLibrary(
        find: (_) async => blogAbout('cat', feed: web.url('/feed')),
      );
      List<Answer> answers() => library.store.suggestionAnswers(model: 'tiny test model');
      await library.lookForSuggestions();
      final cats = library.suggestions.single;
      expect(cats.topic, isNotNull);

      await library.subscribe('${cats.feedUrl}');
      expect(answers().single.subscribed, isTrue);
      expect(answers().single.blog.topic, cats.topic);

      library.unsubscribe(library.blogs.firstWhere((blog) => blog.feedUrl == cats.feedUrl).id);
      expect(answers().single.subscribed, isFalse);
    });

    test('turning one down is kept too', () async {
      final library = await rankedLibrary();
      await library.lookForSuggestions();
      library.dismissSuggestion(library.suggestions.single);
      expect(library.store.suggestionAnswers().single.subscribed, isFalse);
    });

    test('turned off, no site is visited; turned on, they are at once', () async {
      final library = await rankedLibrary(lists: const Lists(suggestions: false));
      await library.lookForSuggestions();
      expect(visited, isEmpty);
      library.lists = const Lists();
      await until(() => library.suggestions.isNotEmpty);
      library.lists = const Lists(suggestions: false);
      expect(library.suggestions, isEmpty);
    });

    test('turned off during a look and on again, the look is taken up again', () async {
      final library = await rankedLibrary();
      final looking = library.lookForSuggestions();
      library.lists = const Lists(suggestions: false);
      await looking;
      expect(visited, isEmpty);
      library.lists = const Lists();
      await until(() => library.suggestions.isNotEmpty);
    });

    test('before the ranker has enough to go on, there are none', () async {
      final library = await rankedLibrary(store: storeWithPosts(3));
      await library.lookForSuggestions();
      expect(visited, isEmpty);
    });

    test('closing as a look starts stops it cleanly', () async {
      final library = Library(
        storeWithHistory(ending: links),
        modelFolder: model,
        findBlog: findOnFakeWeb,
      );
      await library.embedUnembedded();
      await library.refitRanking();
      final looking = library.lookForSuggestions();
      library.dispose();
      await looking;
      expect(visited, isEmpty);
    });

    test('closing during a look stops cleanly', () async {
      final store = storeWithHistory(ending: links);
      final library = Library(store, modelFolder: model, findBlog: findOnFakeWeb);
      await library.embedUnembedded();
      await library.refitRanking();
      final looking = library.lookForSuggestions();
      await until(() => visited.isNotEmpty);
      library.dispose();
      await looking;
    });
  });

  group('as Larder starts', () {
    late FakeWeb web;
    late Store store;
    late int newest;

    /// The library as it was last closed, yesterday, its order drawn and
    /// saved, with a post published since on Blog 0.
    setUp(() async {
      web = await FakeWeb.start();
      addTearDown(web.close);
      store = storeWithHistory(origin: web.origin);
      for (final blog in store.blogs()) {
        final items = [
          if (blog.title == 'Blog 0') ('new', 'Another cat', HttpDate.format(DateTime.now())),
        ];
        web.pages[blog.feedUrl.path] = ('application/rss+xml', rssFeed(blog.title, items));
      }
      // The blogs' posts in turn, a different order from newest first.
      final since = DateTime.now().subtract(const Duration(days: 60));
      final unread = {...store.unreadSince(since)};
      final byBlog = [
        for (final blog in store.blogs().reversed)
          [
            for (final post in store.postsOf(blog.id).reversed)
              if (unread.contains(post.id)) post.id,
          ],
      ];
      store.saveHomeOrder([
        for (var i = 0; i < 25; i++)
          for (final posts in byBlog)
            if (i < posts.length) posts[i],
      ], at: DateTime.now().subtract(const Duration(days: 1)));
      newest = store.postsOf(store.blogs().first.id).first.id;
    });

    List<int> home(Library library) => [for (final post in library.home) post.id];

    test('Home opens in the order it last had, less what you have read since', () {
      final saved = store.homeOrder();
      store.recordRead(newest);
      final library = Library(store);
      addTearDown(library.dispose);
      expect(home(library), saved.where((id) => id != newest).take(12));
    });

    test("the day's list holds: read posts stay, and nothing takes their place", () async {
      final first = Library(store)..startRefreshing();
      await until(() => first.home.any((post) => post.title == 'Another cat'));
      final todays = home(first);
      expect(todays, hasLength(12));
      final reasons = [for (final post in first.home) first.homeReasonFor(post)];
      expect(reasons.nonNulls, isNotEmpty);
      first.markOpened(first.home.first);
      await first.refresh();
      expect(home(first), todays);

      // As after quitting: the store is the first library's, so not closed.
      final again = Library(store)..startRefreshing();
      addTearDown(again.dispose);
      await until(() => again.ranking != null && !again.refreshing);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(home(again), todays);
      expect([for (final post in again.home) again.homeReasonFor(post)], reasons);
      expect(again.home.first.read, isTrue);
    });

    test('the next day brings a new list, once the blogs are checked', () async {
      var time = DateTime.now();
      final library = Library(store, clock: () => time)..startRefreshing();
      addTearDown(library.dispose);
      await until(() => library.home.any((post) => post.title == 'Another cat'));
      final read = library.home.first;
      library
        ..homeInUse = true
        ..markOpened(read)
        ..startDayIfNew();
      expect(home(library), contains(read.id), reason: 'still the same day');

      time = time.add(const Duration(days: 1));
      final blog0 = Uri.parse(store.blogs().first.feedUrl.toString()).path;
      web.pages[blog0] = (
        'application/rss+xml',
        rssFeed('Blog 0', [('newer', 'A third cat', HttpDate.format(DateTime.now()))]),
      );
      library.startDayIfNew();
      await until(() => library.home.any((post) => post.title == 'A third cat'));
      expect(home(library), isNot(contains(read.id)));
      expect(home(library), hasLength(12));
    });

    test('offline, the day waits for a check that reaches the blogs', () async {
      await web.close();
      final library = Library(store);
      addTearDown(library.dispose);
      final before = store.homeDrawnAt();
      library.startRefreshing();
      await until(() => library.ranking != null && !library.refreshing);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(store.homeDrawnAt(), before);
    });

    test('posts you turn down give their places to others, and the ranker learns', () async {
      final library = Library(store)..startRefreshing();
      addTearDown(library.dispose);
      await until(() => library.home.any((post) => post.title == 'Another cat'));
      final before = home(library);
      final [first, second, ...] = library.home;
      final turningDown = [library.turnDown(first), library.turnDown(second)];
      expect(home(library), before, reason: 'until the ranker has learned');
      expect(library.isLeavingHome(first), isTrue);
      await Future.wait(turningDown);
      await until(() => !library.isLeavingHome(second));

      final after = home(library);
      expect(after.toSet(), hasLength(12));
      expect(after.take(2), isNot(anyElement(isIn(before))));
      expect(after.skip(2), before.skip(2), reason: 'the rest stay where they are');
      expect(store.homeOrder(), after, reason: 'for the next start');
    });

    test('posts hidden for their paywall leave their places to others', () {
      final paid = store.homeOrder().first;
      store.saveArticle(paid, ArticleState.paywalled);
      final library = Library(store, lists: const Lists(paywalled: false));
      addTearDown(library.dispose);
      expect(home(library), hasLength(12));
      expect(home(library), isNot(contains(paid)));
    });

    test('Home changes once, when Larder has caught up, if you have not touched it', () async {
      final library = Library(store);
      addTearDown(library.dispose);
      final orders = <String>{home(library).join(' ')};
      library
        ..addListener(() => orders.add(home(library).join(' ')))
        ..startRefreshing();
      await until(() => library.home.any((post) => post.title == 'Another cat'));
      expect(orders, hasLength(2));
      expect(library.newPostsWaiting, isFalse);
      expect(store.homeOrder(), home(library), reason: 'for the next start');
    });

    test('while you use Home it holds still, and the new posts come when asked for', () async {
      final library = Library(store);
      addTearDown(library.dispose);
      final before = home(library);
      library
        ..homeInUse = true
        ..startRefreshing();
      await until(() => library.newPostsWaiting);
      expect(home(library), before);
      library.showNewPosts();
      expect(library.home.map((post) => post.title), contains('Another cat'));
      expect(library.newPostsWaiting, isFalse);
    });

    test('checking the blogs yourself brings what is new to Home', () async {
      final library = Library(store)..homeInUse = true;
      addTearDown(library.dispose);
      await library.refitRanking();
      await library.refresh(asked: true);
      await until(() => library.home.any((post) => post.title == 'Another cat'));
    });

    test('closing while the blogs are being checked stops cleanly', () async {
      final library = Library(store)..startRefreshing();
      library.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
  });

  test('Continue: a post read partway is started; saving moves it to Saved', () async {
    final store = storeWithPosts(2);
    final library = Library(store);
    addTearDown(library.dispose);
    final post = store.postsOf(store.blogs().single.id).first;
    store
      ..recordOpen(post.id)
      ..recordDepth(post.id, 0.5);
    library.leftPost();
    await Future<void>.delayed(Duration.zero);
    expect([for (final s in library.started) s.post.id], [post.id]);
    expect(library.minutesLeft(post, 0.5), 1); // a short post: at least a minute

    library.setSaved(post, true);
    expect(library.started, isEmpty);
    expect([for (final p in library.saved) p.id], [post.id]);
    library.setSaved(post, false);
    expect(library.saved, isEmpty);
    expect(library.started, hasLength(1));
  });

  test('whole articles: fetched for excerpts, marked for paywalls, else left alone', () async {
    final web = await FakeWeb.start();
    addTearDown(web.close);
    String prose(String topic, int count) => [
      for (var i = 0; i < count; i++)
        '<p>Line $i about $topic, which runs on, with a comma or two, like prose does.</p>',
    ].join();
    final excerpt = '<p>Line 0 about gardens, which runs on…</p><p><a href="x">Read more</a></p>';
    web.pages['/whole'] = (
      'text/html',
      '<html><body><article>${prose('gardens', 30)}</article></body></html>',
    );
    web.pages['/paid'] = (
      'text/html',
      '<html><body><article>${prose('gardens', 8)}</article>'
          '<div class="paywall">Subscribe to keep reading</div></body></html>',
    );
    final now = DateTime.now();
    ParsedPost post(String guid, String html, {String? at}) => ParsedPost(
      guid: guid,
      title: guid,
      url: Uri.parse(at ?? web.url('/$guid').toString()),
      published: now.subtract(const Duration(hours: 1)),
      html: html,
    );
    final store = Store.inMemory()
      ..addBlog(
        web.url('/feed'),
        ParsedFeed(
          title: 'Alice',
          siteUrl: null,
          posts: [
            post('whole', excerpt),
            post('paid', excerpt),
            post('elsewhere', excerpt, at: 'http://127.0.0.1:1/elsewhere'),
            post('full', prose('gardens', 40)),
          ],
        ),
      );
    final library = Library(store);
    addTearDown(library.dispose);
    await library.fetchArticles();

    final byTitle = {for (final p in store.postsOf(store.blogs().single.id)) p.title: p};
    ArticleState? state(String title) => store.articleState(byTitle[title]!.id);
    expect(state('whole'), ArticleState.whole);
    expect(store.postHtml(byTitle['whole']!.id), contains('Line 29 about gardens'));
    expect(state('paid'), ArticleState.paywalled);
    expect(byTitle['paid']!.paywalled, isTrue);
    expect(store.postHtml(byTitle['paid']!.id), isNot(contains('Subscribe to keep reading')));
    expect(state('elsewhere'), ArticleState.nothingMore, reason: 'a link to another site');
    expect(state('full'), ArticleState.feed);
    expect(web.requests, isNot(contains('/full')));
  });

  test('link feeds: each post shows the article it links to, when turned on', () async {
    final web = await FakeWeb.start();
    addTearDown(web.close);
    final prose = [
      for (var i = 0; i < 30; i++)
        '<p>Line $i about compilers, which runs on, with a comma or two, like prose does.</p>',
    ].join();
    web.pages['/story'] = ('text/html', '<html><body><article>$prose</article></body></html>');
    web.pages['/tweet'] = (
      'text/html',
      '<html><body><p>Just twelve words, a caption.</p></body></html>',
    );
    web.pages['/paper.pdf'] = ('application/pdf', '%PDF-1.7 not an article');
    // As Hacker News's feed has an item: only where it links, and the talk.
    String item(String path) =>
        '<p>Article URL: <a href="${web.url(path)}">${web.url(path)}</a></p>'
        '<p>Comments URL: <a href="https://news.example/item?id=1">comments</a></p>'
        '<p>Points: 312</p>';
    final asked = [
      for (var i = 0; i < 20; i++) '<p>A question of mine, line $i, asked at some length here.</p>',
    ].join();
    final now = DateTime.now();
    ParsedPost post(String guid, String path, String html) => ParsedPost(
      guid: guid,
      title: guid,
      url: web.url(path),
      published: now.subtract(const Duration(hours: 1)),
      html: html,
    );
    final store = Store.inMemory();
    final blogId = store.addBlog(
      Uri.parse('https://news.example/rss'),
      ParsedFeed(
        title: 'News',
        siteUrl: null,
        posts: [
          post('story', '/story', item('/story')),
          post('tweet', '/tweet', item('/tweet')),
          post('pdf', '/paper.pdf', item('/paper.pdf')),
          post('ask', '/ask', asked),
        ],
      ),
    );
    final library = Library(store);
    addTearDown(library.dispose);
    final byTitle = {for (final p in store.postsOf(blogId)) p.title: p.id};
    ArticleState? state(String title) => store.articleState(byTitle[title]!);

    // Off, as every feed starts: links to other sites are left as links.
    await library.fetchArticles();
    expect(state('story'), ArticleState.nothingMore);
    expect(web.requests, isEmpty);

    await library.setFetchLinks(blogId, true);
    expect(store.blog(blogId)!.fetchLinks, isTrue);
    expect(state('story'), ArticleState.linked);
    final html = store.postHtml(byTitle['story']!)!;
    expect(html, contains('Line 29 about compilers'));
    expect(
      html.indexOf('Line 29'),
      lessThan(html.indexOf('Comments URL')),
      reason: 'the feed after',
    );
    expect(state('tweet'), ArticleState.nothingMore, reason: 'too short to be an article');
    expect(state('pdf'), ArticleState.nothingMore, reason: 'not a web page');
    expect(state('ask'), ArticleState.feed, reason: 'words of its own');
    expect(web.requests, isNot(contains('/ask')));

    // A refresh, saving the feed again, keeps the article.
    store.savePosts(blogId, [post('story', '/story', item('/story'))]);
    expect(store.postHtml(byTitle['story']!), contains('Line 29 about compilers'));

    // Off again: the next refresh brings back the feed's text.
    await library.setFetchLinks(blogId, false);
    expect(state('story'), isNull);
    store.savePosts(blogId, [post('story', '/story', item('/story'))]);
    expect(store.postHtml(byTitle['story']!), isNot(contains('Line 29')));
  });

  group('subscriptions', () {
    String rss(String title) =>
        '<?xml version="1.0"?><rss version="2.0"><channel><title>$title</title>'
        '<link>https://example.org/</link><item><title>One</title><guid>1</guid>'
        '<description>Hello.</description></item></channel></rss>';

    test(
      'import follows new feeds, keeps your names, skips known ones (even moved), reports failures',
      () async {
        final web = await FakeWeb.start();
        addTearDown(web.close);
        web.pages['/bob'] = ('application/rss+xml', rss('Bob'));
        web.pages['/carol'] = ('application/rss+xml', rss('Carol Writes'));
        web.redirects['/old-bob'] = (301, '/bob');
        final store = storeWithPosts(1);
        final library = Library(store);
        addTearDown(library.dispose);

        final outcome = await library.importFeeds([
          OpmlFeed(feedUrl: Uri.parse('https://alice.example/feed'), title: 'Alice'),
          OpmlFeed(feedUrl: web.url('/bob'), title: 'Bob'),
          OpmlFeed(feedUrl: web.url('/carol'), title: 'Carol'),
          OpmlFeed(feedUrl: web.url('/gone'), title: 'Gone'),
          OpmlFeed(feedUrl: web.url('/old-bob'), title: 'Bob'),
        ]);

        expect(outcome.added, 2);
        expect(outcome.already, 2, reason: 'Alice, and Bob at his old address');
        expect(outcome.failed.map((failure) => failure.$1.title), ['Gone']);
        final byTitle = {for (final blog in library.blogs) blog.title: blog};
        expect(byTitle.keys, unorderedEquals(['Alice', 'Bob', 'Carol']));
        expect(byTitle['Bob']!.feedTitle, isNull, reason: 'the same name as its feed');
        expect(byTitle['Carol']!.feedTitle, 'Carol Writes', reason: 'your old reader\'s name');
        expect(library.importing.value, isNull);
      },
    );

    test('export lists every blog under the name Larder shows', () {
      final store = storeWithPosts(1);
      final library = Library(store);
      addTearDown(library.dispose);
      library.rename(store.blogs().single.id, 'A');
      final feeds = library.feedsToExport();
      expect(feeds.single.title, 'A');
      expect(feeds.single.feedUrl, Uri.parse('https://alice.example/feed'));
    });

    test('rename shows at once, and a blank name gives the feed its own back', () {
      final store = storeWithPosts(1);
      final library = Library(store);
      addTearDown(library.dispose);
      final id = store.blogs().single.id;
      library.rename(id, '  Al  ');
      expect(library.blogs.single.title, 'Al');
      library.rename(id, ' ');
      expect(library.blogs.single.title, 'Alice');
      expect(library.blogs.single.feedTitle, isNull);
    });

    test('unsubscribing from several drops them all', () {
      final store = storeWithPosts(1);
      final library = Library(store);
      addTearDown(library.dispose);
      for (final name in ['b', 'c']) {
        store.addBlog(
          Uri.parse('https://$name.example/feed'),
          const ParsedFeed(title: 'x', siteUrl: null, posts: []),
        );
      }
      library.unsubscribeAll([for (final blog in store.blogs().skip(1)) blog.id]);
      expect(library.blogs, hasLength(1));
    });
  });
}
