import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/linked_sites.dart';

void main() {
  LikedPost post(
    int id,
    List<String> links, {
    int blog = 1,
    double value = 0.6,
    String url = 'https://alice.example/post',
    bool isLink = false,
  }) => LikedPost(
    id: id,
    blogId: blog,
    url: Uri.parse(url),
    html: [for (final link in links) '<p>See <a href="$link">this</a>.</p>'].join(),
    value: value,
    isLink: isLink,
  );

  Iterable<String> sitesIn(List<LikedPost> posts, {Set<String> followed = const {}}) =>
      linkedSites(posts, followed: followed).keys;

  test('a site is its host, without www', () {
    expect(siteOf(Uri.parse('https://www.Bob.example/a?b')), 'bob.example');
  });

  test('links to sites you do not follow are found, not those to your blogs', () {
    final liked = post(1, [
      'https://bob.example/essay',
      'https://www.carol.example/',
      'https://alice.example/earlier',
      '/about',
      '#note',
      'mailto:alice@alice.example',
    ]);
    expect(sitesIn([liked], followed: {'carol.example'}), ['bob.example']);
  });

  test('files, and sites that are not blogs, are left out', () {
    final liked = post(1, [
      'https://bob.example/paper.PDF',
      'https://en.wikipedia.org/wiki/Liver',
      'https://medium.com/@someone/post',
      'https://someone.medium.com/post',
    ]);
    expect(sitesIn([liked]), ['someone.medium.com']);
  });

  test('a post cannot send Larder to machines on your network', () {
    final liked = post(1, [
      'http://192.168.1.1/reboot',
      'http://127.1/',
      'http://0x7f.0x1/',
      'http://[::1]/',
      'http://[::ffff:10.0.0.1]/',
      'http://localhost/',
      'http://printer.local/',
      'http://router.lan/',
      'https://bob.example:8443/',
      'ftp://bob.example/',
    ]);
    expect(sitesIn([liked]), isEmpty);
  });

  test('a blog vouches for a site once, with the post you liked most', () {
    final site = linkedSites([
      post(1, ['https://bob.example/1'], value: 0.5),
      post(2, ['https://bob.example/2', 'https://bob.example/3'], value: 1),
      post(3, ['https://bob.example/4'], value: 0.7),
      post(4, ['https://bob.example/5'], blog: 2, value: 0.6),
    ], followed: const {})['bob.example']!;
    expect({for (final post in site.posts.values) post.id}, {2, 4});
    expect(site.support, closeTo(1.6, 1e-9));
    expect(site.page.path, '/2', reason: 'what the post you liked most links to');
  });

  test('an item of a link feed links to the article it is about', () {
    const article = 'https://bob.example/essay';
    expect(sitesIn([post(1, const [], url: article, isLink: true)]), ['bob.example']);
    expect(sitesIn([post(1, const [], url: article)]), isEmpty);
  });
}
