// Fills a Larder database with made-up blogs and posts, and two months of
// made-up reading for the ranker to learn from, to look at the interface
// without subscribing to anything:
//
//     XDG_DATA_HOME=/tmp/larder-demo dart run tool/seed_demo.dart
//     XDG_DATA_HOME=/tmp/larder-demo build/linux/x64/debug/bundle/larder
import 'dart:io';

import 'package:larder/core/feed.dart';
import 'package:larder/core/linked_sites.dart';
import 'package:larder/core/store.dart';
import 'package:larder/core/value.dart';
import 'package:larder/platform/places.dart';

void main() {
  final store = Store.open('${dataFolder()}/larder.db');
  final now = DateTime.now().toUtc();
  const blogs = {
    'Field Notes on Everything': [
      'Why is the human body so bad except for the liver?',
      'Feed readers have design problems',
      'Does every question deserve an answer?',
    ],
    'Alice Reads Papers': [
      'Open Thread 212',
      'A skeptical look at an aspartame study',
      'Links for December',
    ],
    'The Slow Garden': ['Pruning in winter, and why I stopped', 'Notes on soil'],
    'Numerical Afternoons': [
      'The Lanczos algorithm, gently',
      'Floating point is a social contract',
      'Why your ODE solver lies to you',
      'Condition numbers for the impatient',
    ],
    'Weekly Link Roundup': ['Links 51', 'Links 50', 'Links 49'],
  };
  // Followed long enough ago to have a reading group on the Blogs page;
  // the rest count as new.
  const followedLongAgo = {
    'Field Notes on Everything',
    'Alice Reads Papers',
    'Numerical Afternoons',
  };
  var age = 3;
  blogs.forEach((title, posts) {
    final slug = title.toLowerCase().replaceAll(' ', '-');
    store.addBlog(
      now: followedLongAgo.contains(title) ? now.subtract(const Duration(days: 200)) : null,
      Uri.parse('https://$slug.example/feed'),
      ParsedFeed(
        title: title,
        siteUrl: Uri.parse('https://$slug.example/'),
        posts: [
          for (final post in posts)
            ParsedPost(
              guid: post,
              title: post,
              url: Uri.parse('https://$slug.example/${post.hashCode}'),
              published: now.subtract(Duration(hours: age = age * 2 + 1)),
              html: '<p>${'word ' * 900}</p>',
            ),
        ],
      ),
    );
  });
  // One blog of each level, and a couple of posts already read, so every
  // look Home and Blogs have shows up.
  for (final blog in store.blogs()) {
    if (blog.title == 'The Slow Garden') store.setLevel(blog.id, Level.pinned);
    if (blog.title == 'Weekly Link Roundup') store.setLevel(blog.id, Level.quiet);
    if (blog.title == 'Alice Reads Papers' || blog.title == 'Field Notes on Everything') {
      for (final post in store.postsOf(blog.id).skip(1)) {
        store.recordOpen(post.id);
      }
    }
  }
  _addHistory(store, now);
  _addSuggestions(store, now);
  // The reader's test posts (test/fixtures), each marked up the way one
  // publishing tool does it. Their pictures point at made-up addresses, so
  // they show how a picture that cannot load looks.
  final fixtures = Directory('test/fixtures').listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  store.addBlog(
    Uri.parse('https://fixtures.example/feed'),
    ParsedFeed(
      title: 'Reader fixtures',
      siteUrl: Uri.parse('https://fixtures.example/'),
      posts: [
        for (final (i, file) in fixtures.indexed)
          _fixturePost(file, now.subtract(Duration(minutes: 10 + i))),
      ],
    ),
  );
  store.close();
}

/// Older posts for each blog, seen on Home over two months: Field Notes and
/// Numerical Afternoons read through and rated well, Alice's read now and
/// then, the link roundups passed over. Enough for the ranker (PLAN.md §5,
/// "Cold start"), so Picks shows and the blog pages have notes.
void _addHistory(Store store, DateTime now) {
  const subjects = ['the liver', 'sleep', 'eigenvalues', 'compost', 'prices', 'memory'];
  const forms = ['Notes on', 'Against', 'A second look at', 'What I got wrong about'];
  for (final blog in store.blogs()) {
    final backlog = [
      for (var i = 0; i < 16; i++)
        ParsedPost(
          guid: 'old $i',
          title: blog.title == 'Weekly Link Roundup'
              ? 'Links ${48 - i}'
              : '${forms[i % forms.length]} ${subjects[(i + blog.id) % subjects.length]}',
          url: null,
          published: now.subtract(Duration(days: 4 + i * 4)),
          html: '<p>${'word ' * (400 + 150 * i)}</p>',
        ),
    ];
    store.savePosts(blog.id, backlog, now: now.subtract(const Duration(days: 70)));
    final (opens, stars) = switch (blog.title) {
      'Field Notes on Everything' || 'Numerical Afternoons' => (1.0, 4.5),
      'Alice Reads Papers' => (0.4, 3.0),
      _ => (0.0, 0.0),
    };
    final titles = {for (final post in backlog) post.title};
    final older = store.postsOf(blog.id).where((post) => titles.contains(post.title));
    for (final (i, post) in older.indexed) {
      final shown = post.published.add(const Duration(hours: 3));
      store.recordImpression(post.id, i % 8, at: shown);
      if (i % 10 >= opens * 10) continue;
      final opened = shown.add(const Duration(minutes: 20));
      store
        ..recordOpen(post.id, at: opened)
        ..recordDepth(post.id, 1, at: opened)
        ..recordDwell(post.id, Duration(seconds: post.wordCount ~/ 4), at: opened);
      if (i.isEven) store.setRating(post.id, stars - (i % 4 == 0 ? 0 : 1), at: opened);
    }
  }
}

/// Blogs for the end of the Blogs page to suggest, as if posts you liked had
/// linked to them.
void _addSuggestions(Store store, DateTime now) {
  const found = {
    'Error Bars for Everyone': 'How many digits do you need?',
    'The Patient Gardener': 'A year of doing nothing to the lawn',
    'Small Proofs': 'Why every symmetric matrix has real eigenvalues',
  };
  final liked = {
    for (final post in store.histories())
      if (post.stars case final stars? when stars >= 4) post.postId: starsToValue(stars),
  };
  final posts = store.likedPosts(liked);
  final sites = <String, LinkedSite>{};
  for (final (i, MapEntry(key: title, value: bestPost)) in found.entries.indexed) {
    final site = '${title.toLowerCase().replaceAll(' ', '-')}.example';
    final page = Uri.parse('https://$site/');
    final linked = sites[site] = LinkedSite(page);
    // The first is linked to by every blog, the others by one each.
    for (final post in i == 0 ? posts : [posts[i * 3]]) {
      linked.posts[post.blogId] = post;
    }
    store.saveSite(
      site,
      SiteOutcome.found,
      at: now,
      found: SuggestedBlog(
        site: site,
        feedUrl: page.resolve('/feed'),
        siteUrl: page,
        title: title,
        expected: 0.6,
        postsPerWeek: 0.5,
        bestPost: bestPost,
      ),
    );
  }
  store.saveSiteLinks(sites);
}

ParsedPost _fixturePost(File file, DateTime published) {
  final html = file.readAsStringSync();
  final url = RegExp(r'<!-- url: (\S+) -->').firstMatch(html)![1]!;
  final name = file.uri.pathSegments.last.replaceFirst('.html', '');
  return ParsedPost(
    guid: name,
    title: 'Fixture: $name',
    url: Uri.parse(url),
    published: published,
    html: html,
  );
}
