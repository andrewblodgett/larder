// Fills a Larder database with made-up blogs and posts, to look at the
// interface without subscribing to anything:
//
//     XDG_DATA_HOME=/tmp/larder-demo dart run tool/seed_demo.dart
//     XDG_DATA_HOME=/tmp/larder-demo build/linux/x64/debug/bundle/larder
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
    ],
  };
  var age = 3;
  blogs.forEach((title, posts) {
    final slug = title.toLowerCase().replaceAll(' ', '-');
    store.addBlog(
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
  store.close();
}
