/// The subscribe field, always in the top bar: paste the address of any page
/// of a blog (a post, its home page, or its feed) and press Enter, or click
/// Subscribe beside it. Larder finds the feed itself. A `larder://` link from
/// the bookmarklet fills it in and looks, the same as pasting.
///
/// What happened shows as a note under the bar (see [SubscribeNote]), which
/// a click anywhere puts away.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/discovery.dart';
import 'app_state.dart';
import 'look.dart';
import 'widgets.dart';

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
  const SubscribeField({super.key, required this.app});

  final AppState app;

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
      _app.subscribeFocus.requestFocus();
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
      outcome = SubscribeNote('Subscribed to $title.');
    } on DiscoveryError catch (error) {
      outcome = SubscribeNote(error.message);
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
    final look = Look.of(context);
    final colors = look.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 240,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.rule)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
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
                          style: look.type.caption.copyWith(color: colors.faint),
                        ),
                      ),
                    EditableText(
                      controller: _controller,
                      focusNode: _app.subscribeFocus,
                      style: look.type.caption.copyWith(color: colors.ink),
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
        const SizedBox(width: 10),
        TextLink('Subscribe', style: look.type.caption, onTap: _busy ? null : _submit),
      ],
    );
  }
}

/// The note under the bar, at its right edge, below the field.
class SubscribeNoteView extends StatelessWidget {
  const SubscribeNoteView({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ValueListenableBuilder(
      valueListenable: app.subscribeNote,
      builder: (context, note, _) {
        if (note == null) return const SizedBox.shrink();
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: look.colors.ground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: look.colors.rule),
              boxShadow: const [
                BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
              ],
            ),
            child: Text(note.text, style: look.type.caption),
          ),
        );
      },
    );
  }
}
