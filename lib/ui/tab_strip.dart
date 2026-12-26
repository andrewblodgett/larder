/// The posts open in tabs, in the top bar: click one to show it, its × or a
/// middle click to close it.
///
/// Tabs narrow to share the room there is, but only down to where a title can
/// still be told apart and the × still fits. Past that the strip scrolls (with
/// the wheel, or by itself to keep the tab showing in view).
library;

import 'dart:math' as math;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';

/// The most and the least a tab may be made to fit in. One with a shorter
/// title is only as wide as it needs.
const widestTab = 200.0, narrowestTab = 96.0;

class TabStrip extends StatefulWidget {
  const TabStrip({super.key, required this.app, required this.height});

  final AppState app;
  final double height;

  @override
  State<TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<TabStrip> {
  final _scroll = ScrollController();
  final _tabKeys = <int, GlobalKey>{};

  /// The tab showing when the strip was last drawn, to notice a change.
  int? _lastShowing;

  AppState get _app => widget.app;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the tab showing into view, if it has just changed.
  void _revealShowing() {
    final showing = _app.reading?.id;
    if (showing == _lastShowing) return;
    _lastShowing = showing;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = _tabKeys[showing]?.currentContext;
      if (tab == null) return;
      for (final edge in [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        Scrollable.ensureVisible(tab, alignmentPolicy: edge);
      }
    });
  }

  /// A mouse wheel turns up and down, and the strip goes sideways.
  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final position = _scroll.position;
      _scroll.jumpTo((position.pixels + event.scrollDelta.dy).clamp(0.0, position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _app.tabs;
    final open = {for (final post in tabs) post.id};
    _tabKeys.removeWhere((id, _) => !open.contains(id));
    _revealShowing();
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth;
        // In a very narrow window, never wider than the strip itself, which
        // would cut off the tab showing.
        final narrowest = math.min(narrowestTab, room);
        final widest = (room / math.max(1, tabs.length)).clamp(narrowest, widestTab);
        return Listener(
          onPointerSignal: _onWheel,
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final post in tabs)
                  ConstrainedBox(
                    key: _tabKeys.putIfAbsent(post.id, GlobalKey.new),
                    constraints: BoxConstraints(maxWidth: widest),
                    child: _PostTab(
                      post: post,
                      height: widget.height,
                      selected: _app.reading?.id == post.id,
                      onTap: () => _app.openPost(post),
                      onClose: () => _app.closeTab(post),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A post open in a tab, colored as COSMIC colors its own: its title, cut short, and a × to close it that shows
/// while the pointer is over the tab (or always, on the tab showing).
class _PostTab extends StatelessWidget {
  const _PostTab({
    required this.post,
    required this.height,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final Post post;
  final double height;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), style = TitleBarStyle.of(context);
    return Clickable(
      onTap: onTap,
      onMiddleClick: onClose,
      tooltip: post.title,
      builder: (context, hovered, focused) => Container(
        height: height,
        padding: const EdgeInsets.only(left: 10, right: 4),
        decoration: BoxDecoration(
          color: hovered || focused ? TitleBarStyle.highlight : null,
          border: Border(
            bottom: BorderSide(
              color: selected ? look.colors.accent : const Color(0x00000000),
              width: 1.5,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                post.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: selected ? style.control : style.text,
              ),
            ),
            // Always laid out, so the title does not jump when it appears.
            Opacity(
              opacity: hovered || selected ? 1 : 0,
              child: _CloseButton(onTap: onClose),
            ),
          ],
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: onTap,
      tooltip: 'Close',
      builder: (context, hovered, _) => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hovered ? look.colors.rule : null,
          borderRadius: BorderRadius.circular(3),
        ),
        child: CosmicIconView(
          CosmicIcon.close,
          color: TitleBarStyle.of(context).control.color!,
          size: 14,
        ),
      ),
    );
  }
}
