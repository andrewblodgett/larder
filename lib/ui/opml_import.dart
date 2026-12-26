/// Following every blog in a file from another feed reader (OPML, what they
/// trade in). Settings offers it, and so does the page you see before you
/// follow anything.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';

import '../core/opml.dart';
import 'library.dart';

const opmlFiles = XTypeGroup(label: 'OPML', extensions: ['opml', 'xml']);

/// Asks for a file and follows the feeds in it. Returns what came of it, in a
/// sentence or two, or null if no file was chosen.
Future<String?> importOpml(Library library) async {
  final file = await openFile(acceptedTypeGroups: [opmlFiles]);
  if (file == null) return null;
  final List<OpmlFeed> feeds;
  try {
    feeds = readOpml(await file.readAsString());
  } on FormatException catch (error) {
    return 'Could not import ${file.name}. ${error.message}';
  } on FileSystemException catch (error) {
    return 'Could not read ${file.name}: ${error.message}';
  }
  return _outcomeNote(await library.importFeeds(feeds));
}

/// How far an import has got, for while it runs.
String importProgress(({int done, int total}) importing) =>
    'Following ${importing.done} of ${importing.total} new feeds…';

String countOfBlogs(int blogs) => blogs == 1 ? '1 blog' : '$blogs blogs';

String _outcomeNote(ImportOutcome outcome) {
  final parts = [
    'Followed ${countOfBlogs(outcome.added)}',
    if (outcome.already > 0) '${countOfBlogs(outcome.already)} you already follow',
    if (outcome.failed.isNotEmpty)
      'could not follow ${outcome.failed.map((failure) => _nameOf(failure.$1)).join(', ')}',
  ];
  return '${parts.join('; ')}.';
}

String _nameOf(OpmlFeed feed) => feed.title.isEmpty ? '${feed.feedUrl}' : feed.title;
