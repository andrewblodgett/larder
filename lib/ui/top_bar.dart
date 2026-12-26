/// The one bar at the top of the window, the same on every page:
///
///     [ Home  Blogs  Continue | post  post ]   [ checking…  paste a blog…  Subscribe  Settings  –  □  × ]
///
/// After the pages come the posts open in tabs (see tab_strip.dart), which the
/// subscribe field makes room for by folding away.
/// It is also the window's title bar: drag its empty parts to move the window,
/// double-click them to maximize. Nothing page-specific ever goes here.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../platform/window.dart';
import 'app_state.dart';
import 'cosmic_icon.dart';
import 'look.dart';
import 'subscribe_field.dart';
import 'tab_strip.dart';
import 'widgets.dart';

const topBarHeight = 42.0;

class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final window = app.window;
    return SizedBox(
      height: topBarHeight,
      child: Stack(
        children: [
          // Behind everything: the part that moves the window.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => window.startMove(),
              onDoubleTap: window.toggleMaximize,
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) => ListenableBuilder(
              listenable: Listenable.merge([app, app.library]),
              builder: (context, _) => _contents(look, constraints.maxWidth),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SizedBox(height: 1, child: ColoredBox(color: look.colors.rule)),
          ),
        ],
      ),
    );
  }

  /// What is in the bar, [width] wide. The subscribe field needs as much room
  /// as three tabs, so it folds to a link while posts are open or the window
  /// is narrow; opened in a narrow window, it takes the place of the pages and
  /// tabs until you are done.
  Widget _contents(Look look, double width) {
    final em = look.type.text.fontSize!;
    final narrow = width < em * 52, tiny = width < em * 42;
    final fieldOpen = app.subscribing || (app.tabs.isEmpty && !narrow);
    return Row(
      children: [
        const SizedBox(width: 12),
        if (!(narrow && fieldOpen)) ..._pages(look),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: narrow && fieldOpen ? null : TabStrip(app: app, height: topBarHeight),
          ),
        ),
        if (app.library.refreshing && !narrow)
          Text('checking blogs…', style: look.type.small)
        // Not over a post, where it would only pull you away from it.
        else if (app.library.newPostsWaiting && app.reading == null && !tiny)
          TextLink('Show new posts', onTap: app.showNewPosts),
        const SizedBox(width: 16),
        SubscribeField(app: app, open: fieldOpen, showLink: fieldOpen || !tiny),
        const SizedBox(width: 18),
        BarTab(
          label: LarderPage.settings.title,
          selected: app.page == LarderPage.settings && app.reading == null,
          onTap: () => app.show(LarderPage.settings),
        ),
        const SizedBox(width: 8),
        _WindowButtons(window: app.window, onClose: app.quit),
      ],
    );
  }

  /// The pages' names, and a rule before the tabs if there are any.
  List<Widget> _pages(Look look) => [
    for (final page in LarderPage.values)
      if (page != LarderPage.settings)
        BarTab(
          label: page.title,
          selected: app.page == page && app.reading == null,
          onTap: () => app.show(page),
        ),
    if (app.tabs.isNotEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(width: 1, height: 16, child: ColoredBox(color: look.colors.rule)),
      ),
  ];
}

/// A page's name in the bar, underlined while it is the page showing.
class BarTab extends StatelessWidget {
  const BarTab({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: onTap,
      builder: (context, hovered, focused) => Container(
        height: topBarHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? look.colors.accent : const Color(0x00000000),
              width: 1.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: look.type.text.copyWith(
            color: selected || hovered || focused ? look.colors.ink : look.colors.detail,
          ),
        ),
      ),
    );
  }
}

/// Minimize, maximize and close, with COSMIC's own icons, sizes and colors (from
/// libcosmic's header bar): in the accent color while the window is in front, in
/// the text's color while it is not.
class _WindowButtons extends StatefulWidget {
  const _WindowButtons({required this.window, required this.onClose});

  final AppWindow window;

  /// Closing goes through the app, which first saves what you were reading.
  final VoidCallback onClose;

  /// The room between two buttons, and past the last.
  static const _gap = 8.0, _edge = 7.0;

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<_WindowButtons> {
  late final AppLifecycleListener _lifecycle;
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _inFront = state == null || state == AppLifecycleState.resumed;
    // On the Linux desktop "resumed" means the window has focus.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => setState(() => _inFront = state == AppLifecycleState.resumed),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final window = widget.window;
    final colors = Look.of(context).colors;
    final color = _inFront ? colors.accent : colors.ink;
    return ListenableBuilder(
      listenable: window,
      builder: (context, _) {
        final maximized = window.state.maximized;
        return Padding(
          padding: const EdgeInsets.only(right: _WindowButtons._edge),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _WindowButtons._gap,
            children: [
              _WindowButton(
                CosmicIcon.minimize,
                color,
                onTap: window.minimize,
                tooltip: 'Minimize',
              ),
              _WindowButton(
                maximized ? CosmicIcon.restore : CosmicIcon.maximize,
                color,
                onTap: window.toggleMaximize,
                tooltip: maximized ? 'Restore' : 'Maximize',
              ),
              _WindowButton(CosmicIcon.close, color, onTap: widget.onClose, tooltip: 'Close'),
            ],
          ),
        );
      },
    );
  }
}

class _WindowButton extends StatelessWidget {
  const _WindowButton(this.icon, this.color, {required this.onTap, required this.tooltip});

  final CosmicIcon icon;
  final Color color;
  final VoidCallback onTap;
  final String tooltip;

  static const _width = 32.0;

  /// COSMIC's highlight under the pointer: a middle gray, a fifth opaque, which
  /// shows on light and dark alike.
  static const _highlight = Color(0x33636363);

  @override
  Widget build(BuildContext context) {
    // As round as COSMIC's roundness setting makes it, up to a circle.
    final radius = math.min(Look.of(context).buttonRadius ?? _width / 2, _width / 2);
    return Clickable(
      onTap: onTap,
      tooltip: tooltip,
      builder: (context, hovered, focused) => Container(
        width: _width,
        height: _width,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: hovered || focused ? _highlight : null,
        ),
        child: CosmicIconView(icon, color: color),
      ),
    );
  }
}
