/// Reading one post.
///
/// The post's HTML becomes a [Document] on a background isolate, then is
/// drawn in the reading column. The top bar, with your tabs, stays over it; a
/// setting has it fade away as you read on, and come back when the mouse moves
/// or you scroll up.
///
/// It remembers where you stopped: the block at the top of the window and how
/// far into it, saved a moment after you stop scrolling and when you leave,
/// so coming back (even after the window changed width) puts you there. While
/// pictures above that spot are still arriving and changing the page's height,
/// the view stays on the spot until you scroll yourself.
///
///     Esc        back to the list (or close a footnote or picture)
///     Space, Page Down / Shift+Space, Page Up      a screen down / up
///     ↓ j / ↑ k  a little down / up            Home, End   top, bottom
///     Ctrl+Enter open the post in your browser
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/appearance.dart';
import '../../core/dates.dart';
import '../../core/document.dart';
import '../../core/from_html.dart';
import '../../core/settings.dart';
import '../../core/store.dart';
import '../../core/value.dart' show glance;
import '../../platform/open_outside.dart';
import '../../platform/picture_cache.dart';
import '../app_state.dart';
import '../column.dart';
import '../look.dart';
import '../top_bar.dart' show topBarHeight;
import '../typography.dart';
import '../widgets.dart';
import 'blocks.dart';
import 'picture.dart';
import 'reading_session.dart';
import 'scope.dart';
import 'stars.dart';

/// Footnotes' text against the post's, the same in a popover and at the end.
const footnoteScale = 0.85;

/// How long the pointer may be off a footnote and its popover before the
/// popover closes, so moving from one to the other does not close it.
const _footnoteGrace = Duration(milliseconds: 300);

/// Converts a post on another isolate. A top-level function, so the closure
/// sent to the isolate holds only the HTML and the address: a closure made
/// inside a widget's method can carry the widget along, which cannot be sent.
Future<Document> _readInBackground(String html, Uri url) =>
    Isolate.run(() => documentFromHtml(html, url));

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key, required this.app, required this.post});

  final AppState app;
  final Post post;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _OpenNote {
  _OpenNote(this.ref, this.anchor, {required this.pinned});

  final FootnoteRef ref;
  final Rect anchor;
  final bool pinned;
}

class _ReaderPageState extends State<ReaderPage> {
  Document? _document;
  String? _error;

  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'reader');
  final _stackKey = GlobalKey();
  final _contentKey = GlobalKey();
  var _blockKeys = <GlobalKey>[];

  Uri? _hoveredLink;
  _OpenNote? _note;
  Timer? _noteTimer;
  (Picture, PictureData)? _fullPicture;

  /// Where you are, kept up to date as you scroll, so leaving can save it
  /// without asking the (by then dismantled) page.
  ({int block, double fraction})? _position;
  Timer? _saveTimer;

  /// The spot being returned to, held while the page is still settling.
  /// Cleared once you scroll yourself.
  ({int block, double fraction})? _held;

  /// How long you read and how far you got, saved as you go.
  late final ReadingSession _session;

  /// Your rating, shown at the end of the post.
  double? _stars;

  /// Watches for enough reading to count the post as read, when that is the
  /// setting (Behaviour.markRead).
  Timer? _readTimer;

  /// Each footnote's place in the notes at the end, when footnotes are set
  /// there rather than in a popover.
  final _noteKeys = <String, GlobalKey>{};

  Store get _store => widget.app.library.store;
  Uri get _postUrl => widget.post.url ?? Uri.parse('https://localhost/');

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
    _session = ReadingSession(_store, widget.post.id, attended: !widget.app.readingRestored)
      ..onTick = _tick;
    _stars = _store.rating(widget.post.id);
    if (widget.app.settings.behaviour.markRead == MarkRead.afterReading && !widget.post.read) {
      _readTimer = Timer.periodic(const Duration(seconds: 1), (_) => _checkRead());
    }
    _load();
  }

  void _checkRead() {
    if (_session.activeSoFar < readingBeforeRead) return;
    _readTimer?.cancel();
    widget.app.library.markRead(widget.post);
  }

  /// Measures the depth once the post has been up for longer than a glance,
  /// for one short enough to read without scrolling.
  Timer? _firstLook;

  Future<void> _load() async {
    if (!await _show()) return;
    _held = _store.position(widget.post.id);
    WidgetsBinding.instance.addPostFrameCallback((_) => _returnToHeld());
    _firstLook = Timer(glance, _measureDepth);
    await _fetchRest();
  }

  /// Reads the post's text as stored now and shows it. False if it could
  /// not be read (the error is shown instead) or the reader has closed.
  Future<bool> _show() async {
    final html = _store.postHtml(widget.post.id) ?? '';
    try {
      final document = await _readInBackground(html, _postUrl);
      if (!mounted) return false;
      setState(() {
        _document = document;
        _blockKeys = [for (var i = 0; i < document.blocks.length; i++) GlobalKey()];
        _paywalled = _store.articleState(widget.post.id) == ArticleState.paywalled;
      });
      return true;
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
      return false;
    }
  }

  /// If the feed sent only the beginning and the page has not been looked
  /// at yet (or could not be fetched), fetches the rest now and shows it.
  Future<void> _fetchRest() async {
    // Said only if it takes a moment, so a quick answer does not flicker.
    final slow = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _fetching = true);
    });
    final changed = await widget.app.library.fetchArticleNow(widget.post);
    slow.cancel();
    if (!mounted) return;
    setState(() => _fetching = false);
    if (changed) await _show();
  }

  /// Whether the rest of the post is behind a paywall on its site.
  bool _paywalled = false;

  /// Whether the rest of the post is being fetched from its page.
  bool _fetching = false;

  @override
  void dispose() {
    _saveTimer?.cancel();
    _readTimer?.cancel();
    _firstLook?.cancel();
    _writePosition();
    _session.end();
    // After the session's last save, so the fit and Continue see this reading.
    unawaited(widget.app.library.refitReadTime());
    widget.app.library.leftPost();
    _noteTimer?.cancel();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  // --- where you are in the post ---

  /// A block's top and height, in the scrolling content's coordinates.
  ({double top, double height})? _blockBox(int index) {
    if (index < 0 || index >= _blockKeys.length) return null;
    final box = _blockKeys[index].currentContext?.findRenderObject() as RenderBox?;
    final content = _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || content == null || !box.attached) return null;
    return (top: box.localToGlobal(Offset.zero, ancestor: content).dy, height: box.size.height);
  }

  /// Scrolls to the held spot, if there is one. Called after the first frame
  /// and again whenever the page's height changes while the spot is held.
  void _returnToHeld() {
    final held = _held;
    if (held == null || !mounted || !_scroll.hasClients) return;
    final box = _blockBox(held.block);
    if (box == null) return;
    final target = (box.top + held.fraction * box.height).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if ((target - _scroll.offset).abs() > 0.5) _scroll.jumpTo(target);
  }

  /// You scrolled (or pressed a key, or clicked a link): the page is yours.
  void _letGo() => _held = null;

  bool _touchedSinceOpening = false;

  /// You did something here: the reading clock keeps running.
  void _touched() {
    _touchedSinceOpening = true;
    _session.touch();
  }

  void _rate(double? stars) {
    _store.setRating(widget.post.id, stars);
    setState(() => _stars = stars);
  }

  /// The block at the top of the window and how far into it.
  ({int block, double fraction})? _currentPosition() {
    if (!_scroll.hasClients) return null;
    final offset = _scroll.offset;
    for (var i = 0; i < _blockKeys.length; i++) {
      final box = _blockBox(i);
      if (box == null) continue;
      if (box.top + box.height > offset) {
        final fraction = box.height == 0 ? 0.0 : ((offset - box.top) / box.height).clamp(0.0, 1.0);
        return (block: i, fraction: fraction);
      }
    }
    return null;
  }

  /// How far through the post's text the bottom of the window is, 0 to 1.
  double? _depth() {
    if (!_scroll.hasClients || _blockKeys.isEmpty) return null;
    final first = _blockBox(0), last = _blockBox(_blockKeys.length - 1);
    if (first == null || last == null) return null;
    final top = first.top, bottom = last.top + last.height;
    if (bottom <= top) return 1;
    final seen = _scroll.offset + _scroll.position.viewportDimension;
    return ((seen - top) / (bottom - top)).clamp(0.0, 1.0);
  }

  /// Every [ReadingSession.saveEvery]: measure the depth and save.
  void _tick() {
    _measureDepth();
    _session.save();
  }

  void _measureDepth() {
    final depth = _depth();
    if (depth != null) _session.reached(depth);
  }

  /// Reading on, the top bar gets out of the way (if set to); going back up,
  /// it returns. The page moving by itself, to where you stopped, is neither.
  void _fadeTopBar(double scrolledBy) {
    if (_held != null) return;
    if (scrolledBy > 0) widget.app.hideChrome();
    if (scrolledBy < 0) widget.app.showChrome();
  }

  void _scrolled() {
    // Only your own scrolling measures how far you got: the page's first
    // layout, with pictures not yet in, is shorter than the real thing.
    if (_held == null && _touchedSinceOpening) _measureDepth();
    _position = _held ?? _currentPosition() ?? _position;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), _writePosition);
  }

  void _writePosition() {
    final position = _position;
    if (position == null) return;
    _store.savePosition(widget.post.id, block: position.block, fraction: position.fraction);
  }

  void _scrollToBlock(int index) {
    _letGo();
    final box = _blockBox(index);
    if (box == null || !_scroll.hasClients) return;
    _scroll.animateTo(
      (box.top - topBarHeight - 16).clamp(0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  // --- links, footnotes, pictures ---

  void _followLink(Link link) {
    final anchor = link.anchor;
    final document = _document;
    if (anchor != null && document != null) {
      final block = document.anchors[anchor];
      if (block != null) {
        _closeNote();
        _scrollToBlock(block);
        return;
      }
      // "#" and "#top" mean the top of the page, which the post has no id for.
      if ((anchor.isEmpty || anchor == 'top') && _scroll.hasClients) {
        _closeNote();
        _letGo();
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
        return;
      }
    }
    final inLarder = widget.app.settings.behaviour.linksToPosts == LinksToPosts.larder;
    final other = inLarder ? _store.postAt(link.url) : null;
    if (other != null && other.id != widget.post.id) {
      widget.app.openPost(other);
      return;
    }
    openInBrowser(link.url);
  }

  void _showNote(FootnoteRef ref, Rect anchor, {required bool pin}) {
    if (Look.of(context).appearance.footnotes == Footnotes.atEnd) {
      // Set at the end: a click goes there, pointing does nothing.
      if (pin) _scrollToNote(ref.id);
      return;
    }
    _noteTimer?.cancel();
    final open = _note;
    // Clicking the reference of a pinned footnote closes it.
    if (pin && open != null && open.pinned && open.ref.id == ref.id) {
      _closeNote();
      return;
    }
    if (!pin && open != null && open.pinned) return; // a pinned one stays
    setState(() => _note = _OpenNote(ref, anchor, pinned: pin));
  }

  void _scrollToNote(String id) {
    final context = _noteKeys[id]?.currentContext;
    if (context == null) return;
    _letGo();
    Scrollable.ensureVisible(
      context,
      alignment: 0.2,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _leaveNote() {
    if (_note == null || _note!.pinned) return;
    _noteTimer?.cancel();
    _noteTimer = Timer(_footnoteGrace, _closeNote);
  }

  void _closeNote() {
    _noteTimer?.cancel();
    // A link under the pointer in the popover never hears the pointer leave,
    // because the popover goes first, so its status line goes too.
    if (_note != null && mounted) {
      setState(() {
        _note = null;
        _hoveredLink = null;
      });
    }
  }

  Future<void> _showPicture(Picture picture) async {
    try {
      final data = await widget.app.pictures.load(picture.url);
      if (mounted) setState(() => _fullPicture = (picture, data));
    } on Object {
      // It showed, so it loaded; if the cache lost it since, do nothing.
    }
  }

  // --- keys ---

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    _touched();
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.escape) {
      if (_fullPicture != null) {
        setState(() => _fullPicture = null);
      } else if (_note != null) {
        _closeNote();
      } else {
        widget.app.closePost();
      }
      return KeyEventResult.handled;
    }
    // The page is hidden behind a full-window picture: nothing to scroll.
    if (_fullPicture != null || !_scroll.hasClients) return KeyEventResult.ignored;
    // What the top bar leaves in view, less a line or two to keep your place.
    final page = (_scroll.position.viewportDimension - topBarHeight) * 0.92;
    final shift = keyboard.isShiftPressed;
    final double? by = switch (key) {
      LogicalKeyboardKey.space => shift ? -page : page,
      LogicalKeyboardKey.pageDown => page,
      LogicalKeyboardKey.pageUp => -page,
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.keyJ => 64,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.keyK => -64,
      LogicalKeyboardKey.home => -double.infinity,
      LogicalKeyboardKey.end => double.infinity,
      _ => null,
    };
    if (by == null) return KeyEventResult.ignored;
    _letGo();
    final position = _scroll.position;
    final target = (position.pixels + by).clamp(0.0, position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
    return KeyEventResult.handled;
  }

  // --- drawing ---

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final document = _document;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      // Any pointer activity counts as reading (see ReadingSession).
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: (_) => _touched(),
        onPointerMove: (_) => _touched(),
        onPointerDown: (_) => _touched(),
        onPointerSignal: (_) => _touched(),
        child: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: document == null
                  ? _waiting(look)
                  : ReaderScope(
                      document: document,
                      body: look.type.body,
                      pictures: widget.app.pictures,
                      onLink: _followLink,
                      onHoverLink: (url) => setState(() => _hoveredLink = url),
                      onFootnote: _showNote,
                      onLeaveFootnote: _leaveNote,
                      onPicture: _showPicture,
                      child: _article(look, document),
                    ),
            ),
            if (_hoveredLink != null) _statusLine(look, _hoveredLink!),
            if (_note != null && document != null) ..._popover(look, document, _note!),
            if (_fullPicture != null)
              Positioned.fill(
                child: FullPicture(
                  picture: _fullPicture!.$1,
                  data: _fullPicture!.$2,
                  onClose: () => setState(() => _fullPicture = null),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _waiting(Look look) => Center(
    child: Text(
      _error == null ? '' : 'This post could not be read: $_error',
      style: look.type.small,
    ),
  );

  Widget _article(Look look, Document document) {
    final post = widget.post;
    final width = contentWidth(look);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // Only the page's own scrolling, not a table or code block's.
        if (notification.depth == 0 && notification is ScrollUpdateNotification) {
          _fadeTopBar(notification.scrollDelta ?? 0);
          // A footnote's popover would stay put while its mark moved away.
          _closeNote();
          _scrolled();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columnWidth = math.min(width, constraints.maxWidth);
          final side = (constraints.maxWidth - columnWidth) / 2 + contentMargin;
          return ListenableBuilder(
            listenable: widget.app,
            builder: (context, child) => ScrollConfiguration(
              behavior: QuietScrollBehavior(hidden: widget.app.chromeHidden),
              child: child!,
            ),
            // Any wheel turn, drag or click is you taking over from the
            // returning-to-your-spot of [_held].
            child: Listener(
              onPointerDown: (_) => _letGo(),
              onPointerSignal: (_) => _letGo(),
              onPointerPanZoomStart: (_) => _letGo(),
              child: _scrollingPage(look, post, document, side),
            ),
          );
        },
      ),
    );
  }

  /// The post itself: title, byline and blocks, in a scrolling column.
  Widget _scrollingPage(Look look, Post post, Document document, double side) {
    return NotificationListener<SizeChangedLayoutNotification>(
      // A picture arrived and the page grew: if returning to a spot, stay on it.
      onNotification: (_) {
        if (_held != null) WidgetsBinding.instance.addPostFrameCallback((_) => _returnToHeld());
        return true;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        child: SizeChangedLayoutNotifier(
          child: Padding(
            key: _contentKey,
            padding: EdgeInsets.fromLTRB(side, 56, side, 160),
            child: SelectableRegion(
              selectionControls: emptyTextSelectionControls,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(post.title, style: look.type.postTitle),
                  const SizedBox(height: 10),
                  _byline(look, post),
                  const SizedBox(height: 40),
                  for (var i = 0; i < document.blocks.length; i++)
                    KeyedSubtree(
                      key: _blockKeys[i],
                      child: BlockView(document.blocks[i], last: i == document.blocks.length - 1),
                    ),
                  if (look.appearance.footnotes == Footnotes.atEnd && document.footnotes.isNotEmpty)
                    _notes(look, document),
                  if (_fetching)
                    _endNote(
                      look,
                      _store.blog(post.blogId)?.fetchLinks ?? false
                          ? 'Fetching the article from ${post.url?.host ?? 'its site'}…'
                          : 'Fetching the rest of this post from its site…',
                    )
                  else if (_paywalled)
                    _endNote(
                      look,
                      'The rest is behind a paywall on ${post.url?.host ?? 'its site'}.',
                      link: post.url,
                    ),
                  const SizedBox(height: 64),
                  // Optional, and where you meet it only once you have read
                  // to the end.
                  Center(
                    child: StarRating(stars: _stars, onChanged: _rate),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The footnotes after the text, each with its number, when they are set
  /// there (Appearance.footnotes).
  Widget _notes(Look look, Document document) {
    final body = look.type.body;
    final small = body.copyWith(fontSize: body.fontSize! * footnoteScale);
    // A Builder, for a context under the page's ReaderScope.
    return Builder(
      builder: (context) => ReaderScope.within(
        context,
        body: small,
        inFootnote: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CapsText('Notes'),
              const SizedBox(height: 12),
              for (final note in document.footnotes.values)
                Padding(
                  key: _noteKeys.putIfAbsent(note.id, GlobalKey.new),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(note.label, style: small.copyWith(color: look.colors.detail)),
                      ),
                      Expanded(child: BlockList(note.blocks)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A quiet line after the text, about the text.
  Widget _endNote(Look look, String text, {Uri? link}) {
    final style = look.type.small;
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Wrap(
        spacing: 12,
        children: [
          Text(text, style: style),
          if (link != null)
            TextLink('Open in browser', style: style, onTap: () => openInBrowser(link)),
        ],
      ),
    );
  }

  Widget _byline(Look look, Post post) {
    final url = post.url;
    final saved = widget.app.readingSaved;
    final small = look.type.small;
    return Wrap(
      spacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(post.blogTitle, style: small),
        Text(ago(post.published), style: small),
        Text('${widget.app.library.readTime.minutes(post)} min read', style: small),
        if (url != null) TextLink('Open in browser', style: small, onTap: () => openInBrowser(url)),
        TextLink(
          saved ? 'Saved' : 'Save',
          style: saved ? small.copyWith(color: look.colors.ink) : small,
          onTap: widget.app.toggleSaved,
        ),
      ],
    );
  }

  /// Where a hovered link goes, in small text at the bottom of the window,
  /// like a browser's status line.
  Widget _statusLine(Look look, Uri url) {
    final inside = url.removeFragment() == _postUrl.removeFragment() && url.hasFragment;
    final text = inside
        ? 'In this post'
        : (url.scheme == 'mailto' ? url.path : url.host.replaceFirst(RegExp(r'^www\.'), ''));
    return Positioned(
      left: 12,
      bottom: 10,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: look.colors.ground,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: look.colors.rule),
          ),
          child: Text(text, style: look.type.small),
        ),
      ),
    );
  }

  /// The footnote's popover, near its reference: below it if there is room,
  /// else above.
  List<Widget> _popover(Look look, Document document, _OpenNote note) {
    final footnote = document.footnotes[note.ref.id];
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (footnote == null || stack == null) return const [];
    final size = stack.size;
    final anchor = note.anchor.shift(-stack.localToGlobal(Offset.zero));
    final width = math.min(500.0, size.width - 32);
    final left = (anchor.center.dx - width / 2).clamp(16.0, size.width - width - 16);
    const maxHeight = 340.0;
    final below = size.height - anchor.bottom > maxHeight + 24 || anchor.top < size.height / 2;
    final body = look.type.body;
    final popover = MouseRegion(
      onEnter: (_) => _noteTimer?.cancel(),
      onExit: (_) => _leaveNote(),
      child: Container(
        width: width,
        constraints: const BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: look.colors.ground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: look.colors.rule),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
        child: ReaderScope(
          document: document,
          body: body.copyWith(fontSize: body.fontSize! * footnoteScale, height: 1.5),
          pictures: widget.app.pictures,
          onLink: _followLink,
          onHoverLink: (url) => setState(() => _hoveredLink = url),
          onFootnote: _showNote,
          onLeaveFootnote: _leaveNote,
          onPicture: _showPicture,
          inFootnote: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: BlockList(footnote.blocks),
          ),
        ),
      ),
    );
    return [
      // A click anywhere else closes a pinned note. See-through, so the click
      // (or a wheel turn) still reaches the page underneath.
      if (note.pinned)
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            // Its own mark is left to toggle it, or it would close and reopen.
            onPointerDown: (event) {
              if (!note.anchor.contains(event.position)) _closeNote();
            },
          ),
        ),
      Positioned(
        left: left,
        top: below ? anchor.bottom + 6 : null,
        bottom: below ? null : size.height - anchor.top + 6,
        child: popover,
      ),
    ];
  }
}
