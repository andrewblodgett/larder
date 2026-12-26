/// The Subscriptions part of Settings: every blog you follow, where you can
/// rename one, set its level, have a feed of links show the articles they
/// link to, unsubscribe from one or several, and bring
/// feeds in from or out to an OPML file (what other feed readers trade in).
library;

import 'dart:async';
import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/opml.dart';
import '../core/store.dart';
import 'app_state.dart';
import 'level_choice.dart';
import 'library.dart';

const _opmlFiles = XTypeGroup(label: 'OPML', extensions: ['opml', 'xml']);

class Subscriptions extends StatefulWidget {
  const Subscriptions({super.key, required this.app});

  final AppState app;

  @override
  State<Subscriptions> createState() => _SubscriptionsState();
}

class _SubscriptionsState extends State<Subscriptions> {
  /// The blogs ticked for unsubscribing together.
  final _ticked = <int>{};

  /// What the last import or export did.
  String? _note;

  AppState get _app => widget.app;

  void _tick(int blogId, bool ticked) =>
      setState(() => ticked ? _ticked.add(blogId) : _ticked.remove(blogId));

  void _unsubscribeTicked() {
    _app.unsubscribeAll({..._ticked});
    setState(_ticked.clear);
  }

  Future<void> _import() async {
    final file = await openFile(acceptedTypeGroups: [_opmlFiles]);
    if (file == null) return;
    final List<OpmlFeed> feeds;
    try {
      feeds = readOpml(await file.readAsString());
    } on FormatException catch (error) {
      _say('Could not import ${file.name}. ${error.message}');
      return;
    } on FileSystemException catch (error) {
      _say('Could not read ${file.name}: ${error.message}');
      return;
    }
    final outcome = await _app.library.importFeeds(feeds);
    _say(_importNote(outcome));
  }

  Future<void> _export() async {
    final where = await getSaveLocation(
      acceptedTypeGroups: [_opmlFiles],
      suggestedName: 'larder-subscriptions.opml',
    );
    if (where == null) return;
    final feeds = _app.library.feedsToExport();
    try {
      await File(where.path).writeAsString(writeOpml(feeds, title: 'Larder subscriptions'));
      _say('Saved ${_count(feeds.length)} to ${where.path}');
    } on FileSystemException catch (error) {
      _say('Could not save there: ${error.message}');
    }
  }

  void _say(String note) {
    if (mounted) setState(() => _note = note);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_app.library, _app.library.importing]),
      builder: (context, _) {
        final blogs = _app.library.blogs;
        // A blog unsubscribed some other way is no longer tickable.
        _ticked.retainAll({for (final blog in blogs) blog.id});
        final importing = _app.library.importing.value;
        final note = importing == null
            ? _note
            : 'Following ${importing.done} of ${importing.total} new feeds…';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 18,
              children: [
                TextLink('Import OPML…', onTap: importing == null ? _import : null),
                TextLink('Export OPML…', onTap: blogs.isEmpty ? null : _export),
                if (_ticked.isNotEmpty)
                  ConfirmLink(
                    // A new choice of blogs asks again.
                    key: ValueKey((_ticked.toList()..sort()).join(',')),
                    'Unsubscribe from ${_count(_ticked.length)}',
                    confirm: 'Click again to unsubscribe from ${_count(_ticked.length)}',
                    onConfirmed: _unsubscribeTicked,
                  ),
              ],
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(note, style: look.type.small.copyWith(color: look.colors.detail)),
              ),
            const SizedBox(height: 10),
            if (blogs.isEmpty)
              Text(
                'You follow no blogs yet.',
                style: look.type.text.copyWith(color: look.colors.faint),
              ),
            for (final blog in blogs)
              _BlogRow(
                key: ValueKey(blog.id),
                app: _app,
                blog: blog,
                ticked: _ticked.contains(blog.id),
                onTick: (ticked) => _tick(blog.id, ticked),
              ),
          ],
        );
      },
    );
  }
}

String _count(int blogs) => blogs == 1 ? '1 blog' : '$blogs blogs';

String _importNote(ImportOutcome outcome) {
  final parts = [
    'Followed ${_count(outcome.added)}',
    if (outcome.already > 0) '${_count(outcome.already)} you already follow',
    if (outcome.failed.isNotEmpty)
      'could not follow ${outcome.failed.map((failure) => _nameOf(failure.$1)).join(', ')}',
  ];
  return '${parts.join('; ')}.';
}

String _nameOf(OpmlFeed feed) => feed.title.isEmpty ? '${feed.feedUrl}' : feed.title;

/// One blog: a tick box, its name (click to rename), when it last posted or
/// why it could not be checked, its level, and Unsubscribe.
class _BlogRow extends StatefulWidget {
  const _BlogRow({
    super.key,
    required this.app,
    required this.blog,
    required this.ticked,
    required this.onTick,
  });

  final AppState app;
  final Blog blog;
  final bool ticked;
  final ValueChanged<bool> onTick;

  @override
  State<_BlogRow> createState() => _BlogRowState();
}

class _BlogRowState extends State<_BlogRow> {
  /// The name being typed, while renaming; null otherwise.
  TextEditingController? _renaming;
  final _focus = FocusNode();

  Blog get _blog => widget.blog;

  @override
  void initState() {
    super.initState();
    // Clicking away from the name keeps what was typed, as Enter does.
    _focus.addListener(() {
      if (!_focus.hasFocus && _renaming != null) _finishRenaming(keep: true);
    });
  }

  @override
  void dispose() {
    _renaming?.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startRenaming() {
    setState(() {
      _renaming = TextEditingController(text: _blog.title)
        ..selection = TextSelection(baseOffset: 0, extentOffset: _blog.title.length);
    });
    _focus.requestFocus();
  }

  /// Leaves renaming; with [keep], saves the name, where a blank name gives
  /// the blog its feed's title back.
  void _finishRenaming({required bool keep}) {
    final controller = _renaming;
    if (controller == null || !mounted) return;
    setState(() => _renaming = null);
    if (keep && controller.text.trim() != _blog.title) {
      widget.app.library.rename(_blog.id, controller.text);
    }
    // The field may still be laid out this frame; drop it after.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final colors = look.colors;
    final small = look.type.small.copyWith(color: colors.detail);
    final about = [
      if (_blog.feedTitle case final feedTitle?) 'its feed calls it $feedTitle',
      if (_blog.error == null && _blog.lastPost != null) 'last posted ${ago(_blog.lastPost!)}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Clickable(
            onTap: () => widget.onTick(!widget.ticked),
            tooltip: 'Choose, to unsubscribe from several at once',
            builder: (context, hovered, _) => Padding(
              // Level with the middle of the name's first line.
              padding: EdgeInsets.only(top: look.type.text.fontSize! * 0.35, right: 14),
              child: _TickBox(ticked: widget.ticked, hovered: hovered),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_renaming case final controller?)
                  _NameField(
                    controller: controller,
                    focus: _focus,
                    onDone: (keep) => _finishRenaming(keep: keep),
                  )
                else
                  Clickable(
                    onTap: _startRenaming,
                    tooltip: 'Rename',
                    builder: (context, hovered, _) => Text(
                      _blog.title,
                      style: look.type.text.copyWith(
                        decoration: hovered ? TextDecoration.underline : null,
                        decorationColor: colors.detail,
                      ),
                    ),
                  ),
                if (about.isNotEmpty) Text(about, style: small),
                if (_blog.error case final error?) Text('Could not check it: $error', style: small),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 18,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    LevelChoice(
                      level: _blog.level,
                      onChanged: (level) => widget.app.library.setLevel(_blog.id, level),
                    ),
                    ConfirmLink(
                      'Unsubscribe',
                      confirm: 'Click again to unsubscribe',
                      style: small,
                      onConfirmed: () => widget.app.unsubscribe(_blog.id),
                    ),
                  ],
                ),
                // For feeds of links to other sites' articles, like Hacker
                // News's (see Blog.fetchLinks).
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Posts show', style: small),
                    Choices<bool>(
                      options: const [
                        (false, "the feed's text"),
                        (true, 'the article each links to'),
                      ],
                      chosen: _blog.fetchLinks,
                      onChoose: (fetch) =>
                          unawaited(widget.app.library.setFetchLinks(_blog.id, fetch)),
                      // As the level's choice is set, beside it.
                      style: look.type.small,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small square, filled when ticked. Drawn rather than a character such as
/// ☑, which many fonts lack, so the desktop swaps in a color emoji.
class _TickBox extends StatelessWidget {
  const _TickBox({required this.ticked, required this.hovered});

  final bool ticked;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final colors = Look.of(context).colors;
    final edge = ticked || hovered ? colors.ink : colors.detail;
    return Container(
      width: 13,
      height: 13,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(border: Border.all(color: edge, width: 1.2)),
      child: ticked ? ColoredBox(color: colors.ink) : null,
    );
  }
}

/// Where a blog's new name is typed: Enter keeps it, Escape forgets it.
class _NameField extends StatelessWidget {
  const _NameField({required this.controller, required this.focus, required this.onDone});

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<bool> onDone;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final colors = look.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.rule)),
      ),
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
            onDone(false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: EditableText(
          controller: controller,
          focusNode: focus,
          style: look.type.text,
          cursorColor: colors.ink,
          backgroundCursorColor: colors.faint,
          selectionColor: colors.mark,
          maxLines: 1,
          onSubmitted: (_) => onDone(true),
        ),
      ),
    );
  }
}
