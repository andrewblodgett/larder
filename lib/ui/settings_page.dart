/// Settings (Ctrl+,): how Larder looks, how posts are set, what lists show,
/// how it behaves, how often it checks blogs, which blogs you follow, and
/// where your library is. Every change applies at once and is saved as you
/// make it; there is no Save button to forget.
library;

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/larder_link.dart';
import '../core/settings.dart';
import '../platform/autostart.dart';
import '../platform/open_outside.dart';
import 'app_state.dart';
import 'column.dart';
import 'subscriptions.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.app});

  final AppState app;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// What the last action under "Your data" did, shown beside it.
  String? _dataNote;

  AppState get _app => widget.app;

  void _look(Appearance Function(Appearance) change) =>
      _app.changeSettings(_app.settings.copyWith(appearance: change(_app.appearance)));

  void _backUp() {
    final folder = _app.dataFolder;
    if (folder == null) return;
    try {
      final path = _app.library.backUp('$folder/backups');
      setState(() => _dataNote = 'Backed up to $path');
    } on Object catch (error) {
      setState(() => _dataNote = 'The backup failed: $error');
    }
  }

  Future<void> _copyBookmarklet() async {
    await Clipboard.setData(const ClipboardData(text: bookmarklet));
    if (mounted) {
      setState(
        () => _dataNote =
            'Copied. Add a bookmark in your browser and paste this as its address; '
            'clicking it on any blog subscribes to that blog.',
      );
    }
  }

  void _lists(Lists Function(Lists) change) =>
      _app.changeSettings(_app.settings.copyWith(lists: change(_app.settings.lists)));

  void _behave(Behaviour Function(Behaviour) change) =>
      _app.changeSettings(_app.settings.copyWith(behaviour: change(_app.settings.behaviour)));

  /// Whether Larder starts at login: the autostart file, read once and kept
  /// in step with what this page does to it.
  bool _startsAtLogin = startsAtLogin();

  void _setStartsAtLogin(bool start) {
    try {
      setStartsAtLogin(start);
      setState(() => _startsAtLogin = start);
    } on FileSystemException catch (error) {
      setState(() => _loginNote = 'That did not work: ${error.message}');
    }
  }

  String? _loginNote;

  @override
  Widget build(BuildContext context) {
    final appearance = _app.appearance;
    final settings = _app.settings;
    final lists = settings.lists;
    final behaviour = settings.behaviour;
    final folder = _app.dataFolder;
    // Only the family: the color is the choice's, like every other option's.
    // "sans-serif" is how fontconfig names the desktop's own font.
    TextStyle fontPreview(String font) =>
        TextStyle(fontFamily: font == systemFont ? 'sans-serif' : font);
    return ColumnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LookSection(
            settings: appearance.look,
            desktop: _app.desktop.theme,
            fonts: [for (final font in bundledFonts) font.family],
            onChanged: (look) => _look((a) => a.copyWith(look: look)),
          ),

          SettingSection(
            'Reading',
            children: [
              ChoiceRow<String>(
                label: 'Font',
                options: [for (final font in fontChoices) (font, font)],
                chosen: appearance.textFont,
                onChoose: (font) => _look((a) => a.copyWith(textFont: font)),
                styleOf: fontPreview,
                below: true,
              ),
              ChoiceRow<double>(
                label: 'Text size',
                options: [for (final size in textSizes) (size, size.round().toString())],
                chosen: appearance.textSize,
                onChoose: (size) => _look((a) => a.copyWith(textSize: size)),
              ),
              ChoiceRow<double>(
                label: 'Line spacing',
                options: [for (final height in lineHeights) (height, height.toStringAsFixed(1))],
                chosen: appearance.lineHeight,
                onChoose: (height) => _look((a) => a.copyWith(lineHeight: height)),
              ),
              ChoiceRow<int>(
                label: 'Column width',
                options: [for (final width in columnWidths) (width, '$width')],
                chosen: appearance.columnWidth,
                onChoose: (width) => _look((a) => a.copyWith(columnWidth: width)),
                note: 'Characters per line of post text.',
              ),
              ChoiceRow<double>(
                label: 'Paragraphs',
                options: _named(paragraphSpacings, const ['Close', 'Normal', 'Apart', 'Far apart']),
                chosen: appearance.paragraphSpacing,
                onChoose: (spacing) => _look((a) => a.copyWith(paragraphSpacing: spacing)),
              ),
              ChoiceRow<double>(
                label: 'Letters',
                options: _named(letterSpacings, const ['Tighter', 'Normal', 'Looser', 'Loosest']),
                chosen: appearance.letterSpacing,
                onChoose: (spacing) => _look((a) => a.copyWith(letterSpacing: spacing)),
              ),
              ChoiceRow<double>(
                label: 'Headings',
                options: _named(headingScales, const ['Smaller', 'Normal', 'Larger', 'Largest']),
                chosen: appearance.headingScale,
                onChoose: (scale) => _look((a) => a.copyWith(headingScale: scale)),
              ),
              ToggleRow(
                label: 'Justified',
                value: appearance.justify,
                onChanged: (justify) => _look((a) => a.copyWith(justify: justify)),
                note:
                    'Flush on both sides. Without hyphenation, which Flutter cannot do yet, '
                    'narrow columns get gaps between words.',
              ),
              ChoiceRow<bool>(
                label: 'Pictures',
                options: const [(false, 'As wide as the text'), (true, 'Wider than the text')],
                chosen: appearance.widePictures,
                onChoose: (wide) => _look((a) => a.copyWith(widePictures: wide)),
              ),
              ToggleRow(
                label: 'Dim pictures',
                value: appearance.dimPictures,
                onChanged: (dim) => _look((a) => a.copyWith(dimPictures: dim)),
                note: 'On dark themes, so bright pictures do not glare.',
              ),
              ChoiceRow<Footnotes>(
                label: 'Footnotes',
                options: const [
                  (Footnotes.popover, 'Beside the text'),
                  (Footnotes.atEnd, 'At the end'),
                ],
                chosen: appearance.footnotes,
                onChoose: (footnotes) => _look((a) => a.copyWith(footnotes: footnotes)),
                note:
                    'Beside the text: point at a footnote’s number to read it. At the end: '
                    'click the number to go to it.',
              ),
            ],
          ),

          SettingSection(
            'Lists',
            children: [
              ChoiceRow<int>(
                label: 'Posts on Home',
                options: [for (final count in homeLengthChoices) (count, '$count')],
                chosen: lists.homeLength,
                onChoose: (count) => _lists((l) => l.copyWith(homeLength: count)),
                note: 'Each day. Ctrl+R checks the blogs and gives you a new list sooner.',
              ),
              ChoiceRow<int>(
                label: 'Home reaches',
                options: const [
                  (14, '2 weeks'),
                  (30, 'a month'),
                  (60, '2 months'),
                  (180, '6 months'),
                ],
                chosen: lists.homeReachDays,
                onChoose: (days) => _lists((l) => l.copyWith(homeReachDays: days)),
                note: 'How far back Home looks for posts you have not read.',
              ),
              ChoiceRow<int>(
                label: 'Posts per blog',
                options: [for (final count in postsPerBlogChoices) (count, '$count')],
                chosen: lists.postsPerBlog,
                onChoose: (count) => _lists((l) => l.copyWith(postsPerBlog: count)),
                note: 'On Blogs.',
              ),
              ChoiceRow<bool>(
                label: 'Read posts',
                options: const [(true, 'Show'), (false, 'Hide')],
                chosen: lists.readOnBlogs,
                onChoose: (show) => _lists((l) => l.copyWith(readOnBlogs: show)),
                note: 'On Blogs. Home only ever shows posts you have not read.',
              ),
              ChoiceRow<bool>(
                label: 'Paywalled posts',
                options: const [(true, 'Show'), (false, 'Hide')],
                chosen: lists.paywalled,
                onChoose: (show) => _lists((l) => l.copyWith(paywalled: show)),
                note: 'Posts whose rest is behind a paywall, on Home and Blogs.',
              ),
              ChoiceRow<bool>(
                label: 'Suggested blogs',
                options: const [(true, 'Show'), (false, 'Hide')],
                chosen: lists.suggestions,
                onChoose: (show) => _lists((l) => l.copyWith(suggestions: show)),
                note:
                    'At the end of Blogs, from the links in posts you liked. To find them, '
                    'Larder visits a few of the sites linked to each day.',
              ),
            ],
          ),

          SettingSection(
            'Behaviour',
            children: [
              ChoiceRow<bool>(
                label: 'Top bar',
                options: const [(false, 'Always shows'), (true, 'Fades while reading')],
                chosen: behaviour.fadeTopBar,
                onChoose: (fade) => _behave((b) => b.copyWith(fadeTopBar: fade)),
                note: 'Your tabs are in it. Moving the mouse or scrolling up brings it back.',
              ),
              ChoiceRow<MarkRead>(
                label: 'Read means',
                options: const [
                  (MarkRead.onOpen, 'Opened'),
                  (MarkRead.afterReading, 'Read for 10 seconds'),
                ],
                chosen: behaviour.markRead,
                onChoose: (mark) => _behave((b) => b.copyWith(markRead: mark)),
                note: 'When a post leaves Home and dims in lists.',
              ),
              ChoiceRow<LinksToPosts>(
                label: 'Links to posts',
                options: const [
                  (LinksToPosts.larder, 'Open in Larder'),
                  (LinksToPosts.browser, 'Open in the browser'),
                ],
                chosen: behaviour.linksToPosts,
                onChoose: (links) => _behave((b) => b.copyWith(linksToPosts: links)),
                note: 'A link in a post to a post from a blog you follow.',
              ),
              ChoiceRow<bool>(
                label: 'Tabs',
                options: const [(true, 'Reopen at start'), (false, 'Start with none')],
                chosen: behaviour.reopenTabs,
                onChoose: (reopen) => _behave((b) => b.copyWith(reopenTabs: reopen)),
              ),
              ToggleRow(
                label: 'Start at login',
                value: _startsAtLogin,
                onChanged: _setStartsAtLogin,
                note: _loginNote,
              ),
              ChoiceRow<Duration>(
                label: 'Check blogs every',
                options: [for (final every in checkIntervals) (every, _interval(every))],
                chosen: settings.checkEvery,
                onChoose: (every) => _app.changeSettings(settings.copyWith(checkEvery: every)),
              ),
              SettingRow(
                label: 'Check every blog now',
                note: 'Ctrl+R does the same.',
                child: Button('Check', onTap: _app.checkBlogsNow),
              ),
            ],
          ),

          SettingSection('Subscriptions', children: [Subscriptions(app: _app)]),

          SettingSection(
            'Your data',
            children: [
              if (folder != null) ...[
                SettingRow(
                  label: 'Library',
                  note: '$folder/larder.db',
                  child: Button('Open folder', onTap: () => openFolder(folder)),
                ),
                SettingRow(
                  label: 'Backup',
                  child: Button('Back up now', onTap: _backUp),
                ),
              ],
              SettingRow(
                label: 'Bookmarklet',
                child: Button('Copy it', onTap: _copyBookmarklet),
              ),
              SettingRow(
                label: 'Settings',
                note: 'Put every one back as it came.',
                child: Button('Reset', onTap: () => _app.changeSettings(const Settings())),
              ),
              if (_dataNote case final note?) SettingNote(note, isResult: true),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pairs each of [values] with its name, in order.
List<(double, String)> _named(List<double> values, List<String> names) => [
  for (var i = 0; i < values.length; i++) (values[i], names[i]),
];

String _interval(Duration every) =>
    every.inMinutes < 60 ? '${every.inMinutes} min' : '${every.inHours} h';
