/// Settings (Ctrl+,): how Larder looks, how posts are set, what lists show,
/// how it behaves, how often it checks blogs, and where your library is. Every change applies at once and is saved as you make it;
/// there is no Save button to forget.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/larder_link.dart';
import '../core/settings.dart';
import '../core/themes.dart';
import '../platform/autostart.dart';
import '../platform/places.dart';
import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'typography.dart';
import 'widgets.dart';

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
    final look = Look.of(context);
    final appearance = _app.appearance;
    final settings = _app.settings;
    final lists = settings.lists;
    final behaviour = settings.behaviour;
    final folder = _app.dataFolder;
    List<(String, String)> themesWhere(bool Function(Theme) keep) => [
      for (final theme in themes.values)
        if (keep(theme)) (theme.name, theme.label),
    ];
    final allThemes = [
      ...themesWhere((theme) => theme.isDark),
      ...themesWhere((theme) => !theme.isDark),
    ];
    TextStyle fontPreview(String font) =>
        look.type.label.copyWith(fontFamily: font == systemFont ? null : font);
    final onOff = const [(true, 'On'), (false, 'Off')];
    return ColumnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading('Look'),
          _Choice<bool>(
            label: 'Follow the desktop',
            options: onOff,
            chosen: appearance.followDesktop,
            onChoose: (follow) => _look((a) => a.copyWith(followDesktop: follow)),
            note: 'A light theme while your desktop is light, a dark one while it is dark.',
          ),
          if (appearance.followDesktop) ...[
            _Choice<String>(
              label: 'Light theme',
              options: themesWhere((theme) => !theme.isDark),
              chosen: appearance.lightTheme,
              onChoose: (theme) => _look((a) => a.copyWith(lightTheme: theme)),
            ),
            _Choice<String>(
              label: 'Dark theme',
              options: themesWhere((theme) => theme.isDark),
              chosen: appearance.darkTheme,
              onChoose: (theme) => _look((a) => a.copyWith(darkTheme: theme)),
            ),
          ] else
            _Choice<String>(
              label: 'Theme',
              options: allThemes,
              chosen: appearance.theme,
              onChoose: (theme) => _look((a) => a.copyWith(theme: theme)),
            ),
          _Choice<String>(
            label: 'Accent',
            options: [for (final MapEntry(:key, :value) in accents.entries) (key, value.$1)],
            chosen: appearance.accent,
            onChoose: (accent) => _look((a) => a.copyWith(accent: accent)),
            styleOf: (accent) => look.type.label.copyWith(
              color: Color(0xFF000000 | accentOn(themes[look.colors.name]!, accent)),
            ),
            note: 'For links, the page showing and the choices made here.',
          ),
          _Choice<bool>(
            label: 'Frosted glass',
            options: onOff,
            chosen: appearance.frost,
            onChoose: (frost) => _look((a) => a.copyWith(frost: frost)),
            note: 'The desktop shows through, blurred, where your desktop supports it.',
          ),
          if (appearance.frost)
            _Choice<double>(
              label: 'Glass',
              options: [
                for (final opacity in frostOpacities) (opacity, '${(opacity * 100).round()}%'),
              ],
              chosen: appearance.frostOpacity,
              onChoose: (opacity) => _look((a) => a.copyWith(frostOpacity: opacity)),
              note: 'How much of the theme’s color covers the desktop.',
            ),

          const _Heading('Fonts'),
          _Choice<String>(
            label: 'Posts',
            options: [for (final font in fontChoices) (font, font)],
            chosen: appearance.textFont,
            onChoose: (font) => _look((a) => a.copyWith(textFont: font)),
            styleOf: fontPreview,
          ),
          _Choice<String>(
            label: 'Interface',
            options: [for (final font in fontChoices) (font, font)],
            chosen: appearance.interfaceFont,
            onChoose: (font) => _look((a) => a.copyWith(interfaceFont: font)),
            styleOf: fontPreview,
            note: 'System is your desktop’s own font.',
          ),
          _Choice<double>(
            label: 'Interface size',
            options: [for (final size in interfaceSizes) (size, size.round().toString())],
            chosen: appearance.interfaceSize,
            onChoose: (size) => _look((a) => a.copyWith(interfaceSize: size)),
            note: 'Tabs, lists, captions and this page.',
          ),

          const _Heading('Reading'),
          _Choice<double>(
            label: 'Text size',
            options: [for (final size in textSizes) (size, size.round().toString())],
            chosen: appearance.textSize,
            onChoose: (size) => _look((a) => a.copyWith(textSize: size)),
          ),
          _Choice<double>(
            label: 'Line spacing',
            options: [for (final height in lineHeights) (height, height.toStringAsFixed(1))],
            chosen: appearance.lineHeight,
            onChoose: (height) => _look((a) => a.copyWith(lineHeight: height)),
          ),
          _Choice<int>(
            label: 'Column width',
            options: [for (final width in columnWidths) (width, '$width')],
            chosen: appearance.columnWidth,
            onChoose: (width) => _look((a) => a.copyWith(columnWidth: width)),
            note: 'Characters per line of post text.',
          ),
          _Choice<double>(
            label: 'Paragraphs',
            options: _named(paragraphSpacings, const ['Close', 'Normal', 'Apart', 'Far apart']),
            chosen: appearance.paragraphSpacing,
            onChoose: (spacing) => _look((a) => a.copyWith(paragraphSpacing: spacing)),
          ),
          _Choice<double>(
            label: 'Letters',
            options: _named(letterSpacings, const ['Tighter', 'Normal', 'Looser', 'Loosest']),
            chosen: appearance.letterSpacing,
            onChoose: (spacing) => _look((a) => a.copyWith(letterSpacing: spacing)),
          ),
          _Choice<double>(
            label: 'Headings',
            options: _named(headingScales, const ['Smaller', 'Normal', 'Larger', 'Largest']),
            chosen: appearance.headingScale,
            onChoose: (scale) => _look((a) => a.copyWith(headingScale: scale)),
          ),
          _Choice<bool>(
            label: 'Justified',
            options: onOff,
            chosen: appearance.justify,
            onChoose: (justify) => _look((a) => a.copyWith(justify: justify)),
            note:
                'Flush on both sides. Without hyphenation, which Flutter cannot do yet, '
                'narrow columns get gaps between words.',
          ),
          _Choice<bool>(
            label: 'Pictures',
            options: const [(false, 'As wide as the text'), (true, 'Wider than the text')],
            chosen: appearance.widePictures,
            onChoose: (wide) => _look((a) => a.copyWith(widePictures: wide)),
          ),
          _Choice<bool>(
            label: 'Dim pictures',
            options: onOff,
            chosen: appearance.dimPictures,
            onChoose: (dim) => _look((a) => a.copyWith(dimPictures: dim)),
            note: 'On dark themes, so bright pictures do not glare.',
          ),
          _Choice<Footnotes>(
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

          const _Heading('Lists'),
          _Choice<Density>(
            label: 'Rows',
            options: const [
              (Density.compact, 'Close'),
              (Density.comfortable, 'Normal'),
              (Density.roomy, 'Roomy'),
            ],
            chosen: appearance.density,
            onChoose: (density) => _look((a) => a.copyWith(density: density)),
          ),
          _Choice<int>(
            label: 'Home reaches',
            options: const [(14, '2 weeks'), (30, 'a month'), (60, '2 months'), (180, '6 months')],
            chosen: lists.homeReachDays,
            onChoose: (days) => _lists((l) => l.copyWith(homeReachDays: days)),
            note: 'How far back Home looks for posts you have not read.',
          ),
          _Choice<int>(
            label: 'Posts per blog',
            options: [for (final count in postsPerBlogChoices) (count, '$count')],
            chosen: lists.postsPerBlog,
            onChoose: (count) => _lists((l) => l.copyWith(postsPerBlog: count)),
            note: 'On Blogs.',
          ),
          _Choice<bool>(
            label: 'Read posts',
            options: const [(true, 'Show'), (false, 'Hide')],
            chosen: lists.readOnBlogs,
            onChoose: (show) => _lists((l) => l.copyWith(readOnBlogs: show)),
            note: 'On Blogs. Home only ever shows posts you have not read.',
          ),
          _Choice<bool>(
            label: 'Paywalled posts',
            options: const [(true, 'Show'), (false, 'Hide')],
            chosen: lists.paywalled,
            onChoose: (show) => _lists((l) => l.copyWith(paywalled: show)),
            note: 'Posts whose rest is behind a paywall, on Home and Blogs.',
          ),

          const _Heading('Behaviour'),
          _Choice<bool>(
            label: 'Top bar',
            options: const [(true, 'Fades while reading'), (false, 'Always shows')],
            chosen: behaviour.fadeTopBar,
            onChoose: (fade) => _behave((b) => b.copyWith(fadeTopBar: fade)),
          ),
          _Choice<MarkRead>(
            label: 'Read means',
            options: const [
              (MarkRead.onOpen, 'Opened'),
              (MarkRead.afterReading, 'Read for 10 seconds'),
            ],
            chosen: behaviour.markRead,
            onChoose: (mark) => _behave((b) => b.copyWith(markRead: mark)),
            note: 'When a post leaves Home and dims in lists.',
          ),
          _Choice<LinksToPosts>(
            label: 'Links to posts',
            options: const [
              (LinksToPosts.larder, 'Open in Larder'),
              (LinksToPosts.browser, 'Open in the browser'),
            ],
            chosen: behaviour.linksToPosts,
            onChoose: (links) => _behave((b) => b.copyWith(linksToPosts: links)),
            note: 'A link in a post to a post from a blog you follow.',
          ),
          _Choice<bool>(
            label: 'Tabs',
            options: const [(true, 'Reopen at start'), (false, 'Start with none')],
            chosen: behaviour.reopenTabs,
            onChoose: (reopen) => _behave((b) => b.copyWith(reopenTabs: reopen)),
          ),
          _Choice<bool>(
            label: 'Start at login',
            options: onOff,
            chosen: _startsAtLogin,
            onChoose: _setStartsAtLogin,
            note: _loginNote,
          ),
          _Choice<Duration>(
            label: 'Check blogs every',
            options: [for (final every in checkIntervals) (every, _interval(every))],
            chosen: settings.checkEvery,
            onChoose: (every) => _app.changeSettings(settings.copyWith(checkEvery: every)),
          ),
          _Row(
            label: '',
            child: TextLink(
              'Check every blog now   Ctrl+R',
              style: look.type.caption,
              onTap: _app.library.refresh,
            ),
          ),

          const _Heading('Your data'),
          if (folder != null) ...[
            _Row(
              label: 'Library',
              child: Wrap(
                spacing: 14,
                children: [
                  Text('$folder/larder.db', style: look.type.caption),
                  TextLink(
                    'Open folder',
                    style: look.type.caption,
                    onTap: () => openFolder(folder),
                  ),
                ],
              ),
            ),
            _Row(
              label: 'Backup',
              child: TextLink('Back up now', style: look.type.caption, onTap: _backUp),
            ),
          ],
          _Row(
            label: 'Bookmarklet',
            child: TextLink('Copy it', style: look.type.caption, onTap: _copyBookmarklet),
          ),
          _Row(
            label: 'Settings',
            child: TextLink(
              'Put every setting back as it came',
              style: look.type.caption,
              onTap: () => _app.changeSettings(const Settings()),
            ),
          ),
          if (_dataNote case final note?)
            _Row(
              label: '',
              child: Text(note, style: look.type.caption.copyWith(color: look.colors.faint)),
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

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 26, bottom: 8), child: CapsText(text));
}

/// A setting's name on the left, what it is set to on the right.
class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child, this.note});

  final String label;
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 170, child: Text(label, style: look.type.label)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                child,
                if (note case final note?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(note, style: look.type.caption.copyWith(color: look.colors.faint)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One of a few choices, all in view: the chosen one in ink and underlined,
/// the others quiet until hovered.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.options,
    required this.chosen,
    required this.onChoose,
    this.note,
    this.styleOf,
  });

  final String label;
  final List<(T, String)> options;

  /// Each option's own look, to show what it does (a font in that font).
  final TextStyle Function(T)? styleOf;
  final T chosen;
  final void Function(T) onChoose;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return _Row(
      label: label,
      note: note,
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          for (final (value, name) in options)
            value == chosen
                ? Text(
                    name,
                    style: (styleOf?.call(value) ?? look.type.label).copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: look.colors.accent,
                      decorationThickness: 2,
                    ),
                  )
                : TextLink(
                    name,
                    style: (styleOf?.call(value) ?? look.type.label).copyWith(
                      color: styleOf == null ? look.colors.faint : null,
                    ),
                    onTap: () => onChoose(value),
                  ),
        ],
      ),
    );
  }
}
