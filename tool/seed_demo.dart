// Fills a Larder database with made-up blogs and posts, to look at the
// interface without subscribing to anything:
//
//     XDG_DATA_HOME=/tmp/larder-demo dart run tool/seed_demo.dart
//     XDG_DATA_HOME=/tmp/larder-demo build/linux/x64/debug/bundle/larder
import 'dart:io';

import 'package:larder/core/feed.dart';
import 'package:larder/core/store.dart';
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
