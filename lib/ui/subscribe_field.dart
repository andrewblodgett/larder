/// The subscribe field, always in the top bar: paste the address of any page
/// of a blog (a post, its home page, or its feed) and press Enter, or click
/// Subscribe beside it. Larder finds the feed itself. A `larder://` link from
/// the bookmarklet fills it in and looks, the same as pasting. While tabs need
/// the room, only the word Subscribe shows, which opens the field.
///
/// What happened shows as a note under the bar (see [SubscribeNote]), which
/// a click anywhere puts away.
library;

import 'dart:async';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/discovery.dart';
import 'app_state.dart';

/// What the last address came to: "Looking for its feed…" while [busy], then
/// "Subscribed to …" or why it did not work.
class SubscribeNote {
  const SubscribeNote(this.text, {this.busy = false});

  final String text;
  final bool busy;
}

/// How long a settled note stays if nothing else puts it away.
const _noteLasts = Duration(seconds: 8);

class SubscribeField extends StatefulWidget {
  const SubscribeField({super.key, required this.app, required this.open, required this.showLink});

  final AppState app;

  /// Whether the field itself shows, or is folded away.
  final bool open;

  /// Whether the word Subscribe shows (in the smallest windows, Ctrl+L and
  /// the command palette still open the field).
  final bool showLink;

  @override
  State<SubscribeField> createState() => _SubscribeFieldState();
}

class _SubscribeFieldState extends State<SubscribeField> {
  final _controller = TextEditingController();
  Timer? _fade;

  AppState get _app => widget.app;
  bool get _busy => _app.subscribeNote.value?.busy ?? false;

  @override
  void initState() {
    super.initState();
    _app.linkedAddress.addListener(_takeLinked);
    _takeLinked();
  }

  @override
  void dispose() {
    _app.linkedAddress.removeListener(_takeLinked);
    _fade?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Looks up an address a `larder://` link brought, once any lookup under
  /// way has finished.
  void _takeLinked() {
    final address = _app.linkedAddress.value;
    if (address == null || _busy) return;
    _app.linkedAddress.value = null;
    _controller.text = '$address';
    _submit();
  }

  Future<void> _submit() async {
    final address = _controller.text.trim();
    if (_busy) return;
    if (address.isEmpty) {
      _app.openSubscribe();
      _say(
        const SubscribeNote(
          'Paste the address of any page of a blog: a post, its home page, or its feed.',
        ),
      );
      return;
    }
    _fade?.cancel();
    _app.subscribeNote.value = const SubscribeNote('Looking for its feed…', busy: true);
    SubscribeNote outcome;
    try {
      final title = await _app.library.subscribe(address);
      _controller.clear();
      _app.subscribeFocus.unfocus();
      outcome = SubscribeNote('Subscribed to $title.');
    } on DiscoveryError catch (error) {
      outcome = SubscribeNote(error.message);
    } on Object catch (error) {
      // Not a failure discovery expects, but the field must not be left
      // looking forever.
      debugPrint('subscribing to $address failed: $error');
      outcome = SubscribeNote('Could not subscribe: $error');
    }
    if (!mounted) return;
    _say(outcome);
    setState(() {});
    _takeLinked();
  }

  void _say(SubscribeNote note) {
    _app.subscribeNote.value = note;
    _fade?.cancel();
    _fade = Timer(_noteLasts, () {
      if (_app.subscribeNote.value == note) _app.subscribeNote.value = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // One region, so that clicking the link does not first fold the field
    // away by taking the keyboard from it.
    return TextFieldTapRegion(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.open) ...[
            _field(Look.of(context).on(Surface.panel)),
            const SizedBox(width: 10),
          ],
          if (widget.showLink)
            TextLink(
              'Subscribe',
              style: TitleBarStyle.maybeOf(context)?.control,
              onTap: _busy ? null : (widget.open ? _submit : _app.openSubscribe),
            ),
        ],
      ),
    );
  }

  Widget _field(Look look) {
    final colors = look.colors;
    return SizedBox(
      width: 240,
      // A panel, so that on glass the hint is still quieter than what you type.
      child: Panel(
        rounded: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.rule)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                  _app.subscribeFocus.unfocus();
                  _app.dismissSubscribeNote();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Stack(
                children: [
                  if (_controller.text.isEmpty)
                    IgnorePointer(
                      child: Text(
                        'Paste any page of a blog…',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: look.type.text.copyWith(color: colors.faint),
                      ),
                    ),
                  EditableText(
                    controller: _controller,
                    focusNode: _app.subscribeFocus,
                    style: look.type.text,
                    cursorColor: colors.ink,
                    backgroundCursorColor: colors.faint,
                    selectionColor: colors.mark,
                    maxLines: 1,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The note under the bar, at its right edge, below the field.
class SubscribeNoteView extends StatelessWidget {
  const SubscribeNoteView({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context).on(Surface.raised);
    return ValueListenableBuilder(
      valueListenable: app.subscribeNote,
      builder: (context, note, _) {
        if (note == null) return const SizedBox.shrink();
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Raised(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(note.text, style: look.type.small),
          ),
        );
      },
    );
  }
}
