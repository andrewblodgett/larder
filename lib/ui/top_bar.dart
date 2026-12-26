/// The one bar at the top of the window, the same on every page:
///
///     [ Home  Blogs  Continue | post  post ]   [ checking…  paste a blog…  Subscribe  Settings  –  □  × ]
///
/// After the pages come the posts open in tabs (see tab_strip.dart), which the
/// subscribe field makes room for by folding away.
/// It is also the window's title bar: drag its empty parts to move the window,
/// double-click them to maximize. Nothing page-specific ever goes here.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'subscribe_field.dart';
import 'tab_strip.dart';

class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return TitleBar(
      window: app.window,
      child: LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: Listenable.merge([app, app.library]),
          builder: (context, _) => _contents(look, constraints.maxWidth),
        ),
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
            child: narrow && fieldOpen ? null : TabStrip(app: app, height: titleBarHeight),
          ),
        ),
        if (app.library.refreshing && !narrow) Text('checking blogs…', style: look.type.small),
        const SizedBox(width: 16),
        SubscribeField(app: app, open: fieldOpen, showLink: fieldOpen || !tiny),
        const SizedBox(width: 18),
        BarTab(
          label: LarderPage.settings.title,
          selected: app.page == LarderPage.settings && app.reading == null,
          onTap: () => app.show(LarderPage.settings),
        ),
        const SizedBox(width: 8),
        WindowButtons(window: app.window, onClose: app.quit),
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
        height: titleBarHeight,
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
