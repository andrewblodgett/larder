/// What every part of the reader needs from the page around it: the document,
/// the text style, and what to do when a link, footnote or picture is used.
library;

import 'package:flutter/widgets.dart';

import '../../core/document.dart';
import '../../platform/picture_cache.dart';

class ReaderScope extends InheritedWidget {
  const ReaderScope({
    super.key,
    required this.document,
    required this.body,
    required this.pictures,
    required this.onLink,
    required this.onHoverLink,
    required this.onFootnote,
    required this.onLeaveFootnote,
    required this.onPicture,
    this.inTable = false,
    this.inFootnote = false,
    required super.child,
  });

  final Document document;

  /// The style of the post's text; everything else is set relative to it.
  final TextStyle body;
  final PictureCache pictures;

  final void Function(Link link) onLink;

  /// The link the pointer is over, or null when it leaves.
  final void Function(Uri? url) onHoverLink;

  /// A footnote reference was pointed at (or clicked, [pin]); [anchor] is
  /// where the reference is, in global coordinates.
  final void Function(FootnoteRef ref, Rect anchor, {required bool pin}) onFootnote;
  final VoidCallback onLeaveFootnote;

  final void Function(Picture picture) onPicture;

  /// Inside a table cell, where nothing may scroll sideways on its own (the
  /// table already does) and pictures are kept small.
  final bool inTable;

  /// Inside a footnote's popover, where a footnote reference does nothing.
  final bool inFootnote;

  static ReaderScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderScope>()!;

  /// The same scope with some things changed, for a table cell or a popover.
  static Widget within(
    BuildContext context, {
    TextStyle? body,
    bool? inTable,
    bool? inFootnote,
    required Widget child,
  }) {
    final scope = of(context);
    return ReaderScope(
      document: scope.document,
      body: body ?? scope.body,
      pictures: scope.pictures,
      onLink: scope.onLink,
      onHoverLink: scope.onHoverLink,
      onFootnote: scope.onFootnote,
      onLeaveFootnote: scope.onLeaveFootnote,
      onPicture: scope.onPicture,
      inTable: inTable ?? scope.inTable,
      inFootnote: inFootnote ?? scope.inFootnote,
      child: child,
    );
  }

  @override
  bool updateShouldNotify(ReaderScope old) =>
      document != old.document ||
      body != old.body ||
      inTable != old.inTable ||
      inFootnote != old.inFootnote;
}
