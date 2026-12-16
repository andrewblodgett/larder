/// The one bar at the top of the window, the same on every page:
///
///     [ Home  Blogs  Continue | post  post ]   [ checking…  paste a blog…  Subscribe  Settings  –  □  × ]
///
/// After the pages come the posts open in tabs: click one to show it, its ×
/// or a middle click to close it.
/// It is also the window's title bar: drag its empty parts to move the window,
/// double-click them to maximize. Nothing page-specific ever goes here.
library;

import 'package:flutter/widgets.dart';

import '../platform/window.dart';
import 'app_state.dart';
import 'look.dart';
import 'subscribe_field.dart';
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
          ListenableBuilder(
            listenable: Listenable.merge([app, app.library]),
            builder: (context, _) => Row(
              children: [
                const SizedBox(width: 12),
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
                    child: SizedBox(
                      width: 1,
                      height: 16,
                      child: ColoredBox(color: look.colors.rule),
                    ),
                  ),
                Expanded(
                  child: Row(
                    children: [
                      for (final post in app.tabs)
                        Flexible(
                          child: _PostTab(
                            key: ValueKey(post.id),
                            title: post.title,
                            selected: app.reading?.id == post.id,
                            onTap: () => app.openPost(post),
                            onClose: () => app.closeTab(post),
                          ),
                        ),
                    ],
                  ),
                ),
                if (app.library.refreshing) Text('checking blogs…', style: look.type.small),
                const SizedBox(width: 16),
                SubscribeField(app: app),
                const SizedBox(width: 18),
                BarTab(
                  label: LarderPage.settings.title,
                  selected: app.page == LarderPage.settings && app.reading == null,
                  onTap: () => app.show(LarderPage.settings),
                ),
                const SizedBox(width: 8),
                _WindowButtons(window: window, onClose: app.quit),
              ],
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

/// A post open in a tab: its title, cut short, and a × to close it that shows
/// while the pointer is over the tab (or always, on the tab showing).
class _PostTab extends StatelessWidget {
  const _PostTab({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  static const widest = 200.0;

  final String title;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: widest),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // With many tabs open, each gets too narrow for its ×: then it
          // shows only what of its title fits (a middle click still closes).
          final roomy = constraints.maxWidth >= narrowest;
          return _tab(look, roomy: roomy);
        },
      ),
    );
  }

  /// Below this width a tab drops its × and its padding.
  static const narrowest = 64.0;

  Widget _tab(Look look, {required bool roomy}) {
    return Clickable(
      onTap: onTap,
      onMiddleClick: onClose,
      tooltip: title,
      builder: (context, hovered, focused) => Container(
        height: topBarHeight,
        padding: roomy ? const EdgeInsets.only(left: 10, right: 4) : const EdgeInsets.only(left: 4),
        decoration: BoxDecoration(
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
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: look.type.text.copyWith(
                  color: selected || hovered || focused ? look.colors.ink : look.colors.detail,
                ),
              ),
            ),
            // Always laid out, so the title does not jump when it appears.
            if (roomy)
              Opacity(
                opacity: hovered || selected ? 1 : 0,
                child: Clickable(
                  onTap: onClose,
                  tooltip: 'Close',
                  builder: (context, overX, _) => Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: overX ? look.colors.rule : null,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: CustomPaint(
                      size: const Size(7, 7),
                      painter: _WindowGlyph(
                        _Glyph.close,
                        overX ? look.colors.ink : look.colors.detail,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WindowButtons extends StatelessWidget {
  const _WindowButtons({required this.window, required this.onClose});

  final AppWindow window;

  /// Closing goes through the app, which first saves what you were reading.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: window,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WindowButton(glyph: _Glyph.minimize, onTap: window.minimize, tooltip: 'Minimize'),
          _WindowButton(
            glyph: window.state.maximized ? _Glyph.restore : _Glyph.maximize,
            onTap: window.toggleMaximize,
            tooltip: window.state.maximized ? 'Restore' : 'Maximize',
          ),
          _WindowButton(glyph: _Glyph.close, onTap: onClose, tooltip: 'Close'),
        ],
      ),
    );
  }
}

enum _Glyph { minimize, maximize, restore, close }

class _WindowButton extends StatelessWidget {
  const _WindowButton({required this.glyph, required this.onTap, required this.tooltip});

  final _Glyph glyph;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Look.of(context).colors;
    final closing = glyph == _Glyph.close;
    return Clickable(
      onTap: onTap,
      tooltip: tooltip,
      builder: (context, hovered, focused) => Container(
        width: 44,
        height: topBarHeight - 1,
        color: hovered ? (closing ? colors.closeHover : colors.rule) : null,
        alignment: Alignment.center,
        child: CustomPaint(
          size: const Size(10, 10),
          painter: _WindowGlyph(
            glyph,
            hovered && closing ? const Color(0xFFFFFFFF) : (hovered ? colors.ink : colors.detail),
          ),
        ),
      ),
    );
  }
}

class _WindowGlyph extends CustomPainter {
  _WindowGlyph(this.glyph, this.color);

  final _Glyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final w = size.width, h = size.height;
    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(Offset(0, h / 2 + 0.5), Offset(w, h / 2 + 0.5), pen);
      case _Glyph.maximize:
        canvas.drawRect(Rect.fromLTWH(0.5, 0.5, w - 1, h - 1), pen);
      case _Glyph.restore:
        canvas.drawRect(Rect.fromLTWH(0.5, 2.5, w - 3, h - 3), pen);
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 2.5)
            ..lineTo(2.5, 0.5)
            ..lineTo(w - 0.5, 0.5)
            ..lineTo(w - 0.5, h - 2.5)
            ..lineTo(w - 2.5, h - 2.5),
          pen,
        );
      case _Glyph.close:
        canvas.drawLine(Offset.zero, Offset(w, h), pen);
        canvas.drawLine(Offset(w, 0), Offset(0, h), pen);
    }
  }

  @override
  bool shouldRepaint(_WindowGlyph old) => old.glyph != glyph || old.color != color;
}
