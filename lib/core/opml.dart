/// OPML, the file every feed reader reads and writes to move subscriptions:
/// a list of `<outline>` elements, each with a feed's address in `xmlUrl`,
/// possibly nested in folders, which Larder does not have and flattens.
library;

import 'package:xml/xml.dart';

/// A feed listed in an OPML file.
class OpmlFeed {
  const OpmlFeed({required this.feedUrl, required this.title, this.siteUrl});

  final Uri feedUrl;

  /// The name the file gives it, which may be empty.
  final String title;
  final Uri? siteUrl;
}

/// The feeds in an OPML file, each once, in the file's order. Throws a
/// [FormatException] if [text] is not OPML.
List<OpmlFeed> readOpml(String text) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(text);
  } on XmlException catch (error) {
    throw FormatException('This is not an OPML file: ${error.message}');
  }
  if (document.rootElement.localName.toLowerCase() != 'opml') {
    throw const FormatException('This is not an OPML file.');
  }
  final seen = <Uri>{};
  return [
    for (final outline in document.findAllElements('outline'))
      if (_http(outline.getAttribute('xmlUrl')) case final url? when seen.add(url))
        OpmlFeed(
          feedUrl: url,
          title: (outline.getAttribute('title') ?? outline.getAttribute('text') ?? '').trim(),
          siteUrl: _http(outline.getAttribute('htmlUrl')),
        ),
  ];
}

/// An OPML file listing [feeds], titled [title].
String writeOpml(List<OpmlFeed> feeds, {String title = 'Larder subscriptions'}) {
  final builder = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  builder.element(
    'opml',
    attributes: {'version': '2.0'},
    nest: () {
      builder.element('head', nest: () => builder.element('title', nest: title));
      builder.element(
        'body',
        nest: () {
          for (final feed in feeds) {
            builder.element(
              'outline',
              attributes: {
                'type': 'rss',
                'text': feed.title,
                'title': feed.title,
                'xmlUrl': '${feed.feedUrl}',
                if (feed.siteUrl case final site?) 'htmlUrl': '$site',
              },
            );
          }
        },
      );
    },
  );
  return builder.buildDocument().toXmlString(pretty: true);
}

Uri? _http(String? address) {
  final url = Uri.tryParse(address?.trim() ?? '');
  return url != null && (url.scheme == 'http' || url.scheme == 'https') && url.host.isNotEmpty
      ? url
      : null;
}
