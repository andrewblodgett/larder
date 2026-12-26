/// The desktop app's root: the window's frame, the one top bar, the page under
/// it, and whatever drops down under the top bar (search, the command
/// palette, the subscribe field's note) over all of them.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'blog_page.dart';
import 'blogs_page.dart';
import 'continue_page.dart';
import 'home_page.dart';
import 'look.dart';
import 'palette_sheet.dart';
import 'reader/reader_page.dart';
import 'search_sheet.dart';
import 'settings_page.dart';
import 'subscribe_field.dart';
import 'top_bar.dart';
import 'widgets.dart';
import 'window_frame.dart';

class LarderApp extends StatelessWidget {
  const LarderApp({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Larder',
    color: const Color(0xFF000000),
    debugShowCheckedModeBanner: false,
    builder: (context, _) => ListenableBuilder(
      // The window for frosted glass, the app for settings, the desktop for
      // its theme.
      listenable: Listenable.merge([app.window, app, app.desktop]),
      builder: (context, _) {
        final look = Look(
          app.appearance,
          frosted: app.window.frosted,
          desktop: app.desktop.theme,
          platformDark: MediaQuery.platformBrightnessOf(context) == Brightness.dark,
        );
        return LookScope(
          look: look,
          child: DefaultTextStyle(
            style: look.type.text,
            child: ScrollConfiguration(
              behavior: const QuietScrollBehavior(),
              // Text fields need an Overlay for selection, and this app has no
              // Navigator to provide one.
              child: Overlay.wrap(child: _Content(app: app)),
            ),
          ),
        );
      },
    ),
  );
}

class _Content extends StatelessWidget {
  const _Content({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => FocusScope(
    autofocus: true,
    onKeyEvent: (node, event) => app.onKey(event),
    child: WindowFrame(
      window: app.window,
      // Moving the mouse brings back the top bar, if reading faded it, and
      // it stays while the mouse is on it.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: (event) {
          app.pointerOnTopBar = event.localPosition.dy < topBarHeight;
          app.showChrome();
        },
        // A click anywhere puts away the note under the subscribe field.
        onPointerDown: (_) => app.dismissSubscribeNote(),
        child: ListenableBuilder(
          listenable: app,
          builder: (context, _) => Stack(
            children: [
              // Pages are layers: the tab, a blog's page over it, a post over
              // that. A covered layer stays built (hidden, and out of reach of
              // the keyboard), so coming back finds it scrolled where it was.
              _Layer(
                key: const ValueKey('tab layer'),
                covered: app.blogPage != null || app.reading != null,
                child: switch (app.page) {
                  LarderPage.home => HomePage(key: const ValueKey('home'), app: app),
                  LarderPage.blogs => BlogsPage(key: const ValueKey('blogs'), app: app),
                  LarderPage.continuing => ContinuePage(key: const ValueKey('continue'), app: app),
                  LarderPage.settings => SettingsPage(key: const ValueKey('settings'), app: app),
                },
              ),
              if (app.blogPage case final blogId?)
                _Layer(
                  key: const ValueKey('blog layer'),
                  covered: app.reading != null,
                  child: BlogPage(key: ValueKey(('blog', blogId)), app: app, blogId: blogId),
                ),
              // The reader runs under the top bar, so that when the bar fades
              // while reading, the text has the whole window.
              if (app.reading case final post?)
                Positioned.fill(
                  key: const ValueKey('reader layer'),
                  child: ReaderPage(key: ValueKey(('post', post.id)), app: app, post: post),
                ),
              Positioned(
                key: const ValueKey('top bar'),
                top: 0,
                left: 0,
                right: 0,
                child: AnimatedOpacity(
                  opacity: app.chromeHidden ? 0 : 1,
                  duration: const Duration(milliseconds: 400),
                  child: IgnorePointer(
                    ignoring: app.chromeHidden,
                    child: app.reading == null ? TopBar(app: app) : _OverText(TopBar(app: app)),
                  ),
                ),
              ),
              Positioned(
                top: topBarHeight + 8,
                right: 16,
                child: SubscribeNoteView(app: app),
              ),
              if (app.sheet case final sheet?) ...[
                // A click outside the sheet closes it.
                Positioned.fill(
                  top: topBarHeight,
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: app.closeSheet),
                ),
                Positioned(
                  top: topBarHeight + 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: switch (sheet) {
                      Sheet.search => SearchSheet(app: app),
                      Sheet.commands => PaletteSheet(app: app),
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// A page under the top bar. While another page covers it, it is hidden and
/// cannot take the keyboard, but stays built, so it keeps its scroll position.
class _Layer extends StatelessWidget {
  const _Layer({super.key, required this.covered, required this.child});

  final bool covered;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    top: topBarHeight,
    child: Offstage(
      offstage: covered,
      child: ExcludeFocus(
        excluding: covered,
        child: TickerMode(enabled: !covered, child: child),
      ),
    ),
  );
}

/// Frosted glass behind the top bar while the reader runs under it, so the
/// text scrolling beneath blurs away instead of overlapping the tabs.
class _OverText extends StatelessWidget {
  const _OverText(this.bar);

  final Widget bar;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: look.colors.ground.withValues(alpha: 0.8),
            border: Border(bottom: BorderSide(color: look.colors.rule)),
          ),
          child: bar,
        ),
      ),
    );
  }
}
