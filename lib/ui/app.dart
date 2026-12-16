/// The desktop app's root: the window's frame, the one top bar, the page under
/// it, and the subscribe field over both.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'blog_page.dart';
import 'blogs_page.dart';
import 'home_page.dart';
import 'look.dart';
import 'picks_page.dart';
import 'reader/reader_page.dart';
import 'subscribe_sheet.dart';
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
      listenable: app.window,
      builder: (context, _) {
        final look = Look(app.appearance, frosted: app.window.frosted);
        return LookScope(
          look: look,
          child: DefaultTextStyle(
            style: look.type.label,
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
      // Moving the mouse brings back the top bar, if reading faded it.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: (_) => app.showChrome(),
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
                  LarderPage.picks => PicksPage(key: const ValueKey('picks'), app: app),
                  LarderPage.blogs => BlogsPage(key: const ValueKey('blogs'), app: app),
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
                    child: TopBar(app: app),
                  ),
                ),
              ),
              if (app.subscribing)
                Positioned(
                  top: topBarHeight + 12,
                  left: 0,
                  right: 0,
                  child: Center(child: SubscribeSheet(app: app)),
                ),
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
