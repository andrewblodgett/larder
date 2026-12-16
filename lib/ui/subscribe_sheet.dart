/// The subscribe field, which drops down under the top bar (Ctrl+L).
///
/// Paste the address of any page of a blog (a post, its home page, or its
/// feed) and press Enter. Larder finds the feed itself.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/discovery.dart';
import 'app_state.dart';
import 'look.dart';

class SubscribeSheet extends StatefulWidget {
  const SubscribeSheet({super.key, required this.app});

  final AppState app;

  @override
  State<SubscribeSheet> createState() => _SubscribeSheetState();
}

class _SubscribeSheetState extends State<SubscribeSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode(debugLabel: 'subscribe');

  /// What happened to the last address: null, "Looking…", "Subscribed to …",
  /// or why it did not work.
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String address) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = 'Looking for its feed…';
    });
    try {
      final title = await widget.app.library.subscribe(address);
      _controller.clear();
      _message = 'Subscribed to $title.';
    } on DiscoveryError catch (error) {
      _message = error.message;
    } finally {
      _busy = false;
      if (mounted) {
        setState(() {});
        _focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final colors = look.colors;
    return Container(
      width: 560,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: colors.ground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.rule),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Focus(
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                widget.app.closeSubscribe();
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
                      style: look.type.title.copyWith(color: colors.faint),
                    ),
                  ),
                EditableText(
                  controller: _controller,
                  focusNode: _focus,
                  style: look.type.title,
                  cursorColor: colors.ink,
                  backgroundCursorColor: colors.faint,
                  selectionColor: colors.mark,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _message ??
                'A post, its home page or its feed all work.   Enter to subscribe, Esc to close.',
            style: look.type.caption,
          ),
        ],
      ),
    );
  }
}
