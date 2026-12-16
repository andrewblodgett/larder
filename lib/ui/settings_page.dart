/// Settings (Ctrl+,): how Larder looks, how often it checks blogs, and where
/// your library is. Every change applies at once and is saved as you make it;
/// there is no Save button to forget.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import '../core/larder_link.dart';
import '../core/settings.dart';
import '../core/themes.dart';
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

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final appearance = _app.appearance;
    final settings = _app.settings;
    final folder = _app.dataFolder;
    return ColumnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading('Look'),
          _Choice<String>(
            label: 'Theme',
            options: [for (final theme in themes.values) (theme.name, theme.label)],
            chosen: appearance.theme,
            onChoose: (theme) => _look((a) => a.copyWith(theme: theme)),
          ),
          _Choice<bool>(
            label: 'Frosted glass',
            options: const [(true, 'On'), (false, 'Off')],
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

          const _Heading('Fonts'),
          _Choice<String>(
            label: 'Posts',
            options: [for (final font in textFonts) (font, font)],
            chosen: appearance.textFont,
            onChoose: (font) => _look((a) => a.copyWith(textFont: font)),
          ),
          _Choice<String>(
            label: 'Interface',
            options: [for (final font in interfaceFonts) (font, font)],
            chosen: appearance.interfaceFont,
            onChoose: (font) => _look((a) => a.copyWith(interfaceFont: font)),
            note: 'System is your desktop’s own font.',
          ),

          const _Heading('Checking blogs'),
          _Choice<Duration>(
            label: 'Check every',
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
          SizedBox(width: 130, child: Text(label, style: look.type.label)),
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
  });

  final String label;
  final List<(T, String)> options;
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
                    style: look.type.label.copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: look.colors.detail,
                    ),
                  )
                : TextLink(
                    name,
                    style: look.type.label.copyWith(color: look.colors.faint),
                    onTap: () => onChoose(value),
                  ),
        ],
      ),
    );
  }
}
