/// The panels that drop down under the top bar, and the picker most of them
/// are: a query field over a list, as in VS Code. Type to filter, ↑ ↓ to move,
/// Enter to pick, Esc to close. Search (Ctrl+P) and the command palette
/// (Ctrl+Shift+P) are pickers.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/search.dart';
import 'look.dart';
import 'widgets.dart';

/// A panel in the drop-down style: the theme's ground, a hairline border and
/// a soft shadow, so it reads as floating over the page.
class SheetPanel extends StatelessWidget {
  const SheetPanel({super.key, required this.child, this.width = 600});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = Look.of(context).colors;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.ground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.rule),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
            ],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: child),
        ),
      ),
    );
  }
}

class PickerItem<T> {
  const PickerItem(this.value, this.title, {this.detail, this.preview, this.spans = const []});

  final T value;
  final String title;

  /// Shown at the right, quieter: a command's keys, a post's blog.
  final String? detail;

  /// A second line under the title.
  final String? preview;

  /// Matches in [preview], to mark.
  final List<Span> spans;
}

class Picker<T> extends StatefulWidget {
  const Picker({
    super.key,
    required this.hint,
    required this.itemsFor,
    required this.onPick,
    required this.onDismiss,
    this.laterItemsFor,
    this.empty = 'Nothing matches.',
  });

  final String hint;

  /// The items for what is typed, worked out at once.
  final List<PickerItem<T>> Function(String query) itemsFor;

  /// More items that take a while (meaning search), asked for once typing
  /// pauses and added under the others when they come, unless the query has
  /// changed since. Items whose value is already listed are left out.
  final Future<List<PickerItem<T>>> Function(String query)? laterItemsFor;

  final void Function(T value) onPick;
  final VoidCallback onDismiss;
  final String empty;

  @override
  State<Picker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<Picker<T>> {
  final _query = TextEditingController();
  final _focus = FocusNode(debugLabel: 'picker');
  final _scroll = ScrollController();
  late List<PickerItem<T>> _items = widget.itemsFor('');
  int _highlighted = 0;
  Timer? _pause;

  /// How long typing must stop before [Picker.laterItemsFor] is asked.
  static const _pauseBeforeLater = Duration(milliseconds: 300);

  static const _rowHeight = 30.0;
  static const _twoLineRowHeight = 50.0;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _filter(String query) {
    setState(() {
      _items = widget.itemsFor(query);
      _highlighted = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _pause?.cancel();
    final later = widget.laterItemsFor;
    if (later != null) _pause = Timer(_pauseBeforeLater, () => _addLater(later, query));
  }

  Future<void> _addLater(Future<List<PickerItem<T>>> Function(String) later, String query) async {
    final more = await later(query);
    if (!mounted || _query.text != query || more.isEmpty) return;
    final listed = {for (final item in _items) item.value};
    setState(() => _items = [..._items, ...more.where((item) => !listed.contains(item.value))]);
  }

  void _move(int by) {
    if (_items.isEmpty) return;
    setState(() => _highlighted = (_highlighted + by).clamp(0, _items.length - 1));
    _reveal();
  }

  double get _height => _items.any((item) => item.preview != null) ? _twoLineRowHeight : _rowHeight;

  void _reveal() {
    if (!_scroll.hasClients) return;
    final top = _highlighted * _height;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _height > _scroll.offset + view) {
      _scroll.jumpTo(top + _height - view);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.pageDown:
        _move(10);
      case LogicalKeyboardKey.pageUp:
        _move(-10);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (_items.isNotEmpty) widget.onPick(_items[_highlighted].value);
      case LogicalKeyboardKey.escape:
        widget.onDismiss();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final rowHeight = _height;
    return SheetPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 9),
            child: Focus(
              onKeyEvent: _onKey,
              child: Stack(
                children: [
                  if (_query.text.isEmpty)
                    IgnorePointer(
                      child: Text(
                        widget.hint,
                        style: look.type.text.copyWith(color: look.colors.faint),
                      ),
                    ),
                  EditableText(
                    controller: _query,
                    focusNode: _focus,
                    style: look.type.text,
                    cursorColor: look.colors.ink,
                    backgroundCursorColor: look.colors.faint,
                    selectionColor: look.colors.mark,
                    onChanged: _filter,
                  ),
                ],
              ),
            ),
          ),
          const Hairline(),
          if (_items.isEmpty && _query.text.trim().isEmpty)
            const SizedBox(height: 4)
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Text(widget.empty, style: look.type.small),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: rowHeight * 12 + 8),
              child: ListView.builder(
                controller: _scroll,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemExtent: rowHeight,
                itemCount: _items.length,
                itemBuilder: (context, index) => _row(look, _items[index], index),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(Look look, PickerItem<T> item, int index) {
    final preview = item.preview;
    final detail = item.detail;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (_highlighted != index) setState(() => _highlighted = index);
      },
      child: GestureDetector(
        onTap: () => widget.onPick(item.value),
        child: Container(
          color: index == _highlighted ? look.colors.mark : null,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: look.type.text,
                    ),
                  ),
                  if (detail != null) ...[
                    const SizedBox(width: 12),
                    Text(
                      detail,
                      style: look.type.small.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              if (preview != null)
                Text.rich(
                  _marked(preview, item.spans, look),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [text] with its [spans] in ink, the rest in the caption's quieter color.
TextSpan _marked(String text, List<Span> spans, Look look) {
  final pieces = <TextSpan>[];
  var at = 0;
  for (final (start, end) in spans) {
    if (start < at || end > text.length) continue;
    if (start > at) pieces.add(TextSpan(text: text.substring(at, start)));
    pieces.add(
      TextSpan(
        text: text.substring(start, end),
        style: TextStyle(color: look.colors.ink),
      ),
    );
    at = end;
  }
  if (at < text.length) pieces.add(TextSpan(text: text.substring(at)));
  return TextSpan(style: look.type.small, children: pieces);
}
