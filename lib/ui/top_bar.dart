/// The one bar at the top of the window, the same on every page:
///
///     [ Home  Blogs  Continue | post  post ]   [ checking…  paste a blog…  Subscribe  Settings  –  □  × ]
///
/// After the pages come the posts open in tabs: click one to show it, its ×
/// or a middle click to close it.
/// It is also the window's title bar: drag its empty parts to move the window,
/// double-click them to maximize. Nothing page-specific ever goes here.
library;

import 'dart:math' as math;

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

/// Minimize, maximize and close, drawn as COSMIC's own apps draw them: small
/// glyphs in the accent color, each in a highlight that shows on hover, as
/// round as COSMIC's roundness setting makes it.
class _WindowButtons extends StatelessWidget {
  const _WindowButtons({required this.window, required this.onClose});

  final AppWindow window;

  /// Closing goes through the app, which first saves what you were reading.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: window,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.only(left: 6, right: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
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

  /// The hover circle's width, and the glyph's.
  static const _circle = 28.0, _glyph = 12.0;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final accent = look.colors.accent;
    final radius = math.min(look.buttonRadius ?? _circle / 2, _circle / 2);
    return Clickable(
      onTap: onTap,
      tooltip: tooltip,
      builder: (context, hovered, focused) => Container(
        width: _circle,
        height: _circle,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: hovered || focused ? accent.withValues(alpha: 0.16) : null,
        ),
        alignment: Alignment.center,
        child: CustomPaint(size: const Size.square(_glyph), painter: _WindowGlyph(glyph, accent)),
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
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final w = size.width, h = size.height;
    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(Offset(w * 0.15, h / 2), Offset(w * 0.85, h / 2), pen);
      case _Glyph.maximize:
        // Two arrows pointing out to opposite corners.
        _arrow(canvas, pen, from: Offset(w * 0.6, h * 0.4), to: Offset(w, 0), head: w * 0.4);
        _arrow(canvas, pen, from: Offset(w * 0.4, h * 0.6), to: Offset(0, h), head: w * 0.4);
      case _Glyph.restore:
        // The same arrows, pointing in.
        _arrow(canvas, pen, from: Offset(w, 0), to: Offset(w * 0.58, h * 0.42), head: w * 0.4);
        _arrow(canvas, pen, from: Offset(0, h), to: Offset(w * 0.42, h * 0.58), head: w * 0.4);
      case _Glyph.close:
        canvas.drawLine(Offset(w * 0.1, h * 0.1), Offset(w * 0.9, h * 0.9), pen);
        canvas.drawLine(Offset(w * 0.9, h * 0.1), Offset(w * 0.1, h * 0.9), pen);
    }
  }

  /// A diagonal arrow from [from] to [to], its head two strokes along the
  /// sides of the square it points into the corner of, [head] long.
  void _arrow(
    Canvas canvas,
    Paint pen, {
    required Offset from,
    required Offset to,
    required double head,
  }) {
    canvas.drawLine(from, to, pen);
    final back = from - to;
    final dx = back.dx.sign * head, dy = back.dy.sign * head;
    canvas.drawPath(
      Path()
        ..moveTo(to.dx + dx, to.dy)
        ..lineTo(to.dx, to.dy)
        ..lineTo(to.dx, to.dy + dy),
      pen,
    );
  }

  @override
  bool shouldRepaint(_WindowGlyph old) => old.glyph != glyph || old.color != color;
}
