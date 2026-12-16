/// The desktop app's root: the window's frame, the one top bar, the page under
/// it, and the subscribe field over both.
library;

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import 'app_state.dart';
import 'blogs_page.dart';
import 'look.dart';
import 'posts_page.dart';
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
              // The page runs under the top bar, so that when the bar fades
              // while reading, the text has the whole window.
              Positioned.fill(
                top: app.reading == null ? topBarHeight : 0,
                child: switch ((app.reading, app.page)) {
                  (final Post post, _) => ReaderPage(key: ValueKey(post.id), app: app, post: post),
                  (null, LarderPage.posts) => PostsPage(app: app),
                  (null, LarderPage.blogs) => BlogsPage(app: app),
                },
              ),
              Positioned(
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
