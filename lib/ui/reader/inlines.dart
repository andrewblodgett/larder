/// Runs of text, links, footnote references and math, drawn as one paragraph
/// of rich text.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../core/appearance.dart';
import '../../core/document.dart';
import 'picture.dart';
import 'scope.dart';

/// A paragraph (or heading, caption, cell) of [inlines] in [style].
///
/// Stateful because each link needs a gesture recognizer, which must be
/// disposed when the paragraph goes. They are kept across rebuilds, only told
/// where to go: the reader rebuilds whenever it changes (a hovered link, a
/// footnote opening), and a recognizer replaced while its link is being
/// clicked drops the click.
class RichInlines extends StatefulWidget {
  const RichInlines(this.inlines, {super.key, required this.style, this.textAlign});

  final List<Inline> inlines;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  State<RichInlines> createState() => _RichInlinesState();
}

class _RichInlinesState extends State<RichInlines> {
  /// One for each link, in order, made the first time it is needed.
  final _recognizers = <ClickRecognizer>[];

  /// How many of [_recognizers] this build has handed out so far.
  var _used = 0;

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  /// The next link's recognizer, set to follow [link].
  ClickRecognizer _recognizerFor(Link link, ReaderScope scope) {
    if (_used == _recognizers.length) _recognizers.add(ClickRecognizer());
    return _recognizers[_used++]..onTap = () => scope.onLink(link);
  }

  @override
  Widget build(BuildContext context) {
    _used = 0;
    final scope = ReaderScope.of(context);
    final look = Look.of(context);
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [for (final inline in widget.inlines) _span(inline, scope, look)],
      ),
      textAlign: widget.textAlign,
    );
  }

  /// A formula that is part of a link: colored and underlined like the
  /// link's words, and followed on a click.
  Widget _linkedMath(String tex, Link link, ReaderScope scope, Look look) {
    final accented = look.colors.hasAccent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => scope.onHoverLink(link.url),
      onExit: (_) => scope.onHoverLink(null),
      child: ClickDetector(
        onTap: () => scope.onLink(link),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: accented ? look.colors.accentText.withValues(alpha: 0.6) : look.colors.faint,
              ),
            ),
          ),
          child: MathText(
            tex,
            style: accented ? widget.style.copyWith(color: look.colors.accentText) : widget.style,
            display: false,
          ),
        ),
      ),
    );
  }

  InlineSpan _span(Inline inline, ReaderScope scope, Look look) => switch (inline) {
    TextRun() => _text(inline, scope, look),
    FootnoteRef() => WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: FootnoteMark(ref: inline, style: widget.style),
    ),
    MathInline(:final tex, :final link) => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: link == null
          ? MathText(tex, style: widget.style, display: false)
          : _linkedMath(tex, link, scope, look),
    ),
    PictureInline(:final picture, :final link) => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: PictureView(picture, inline: true, link: link),
    ),
    LineBreak() => const TextSpan(text: '\n'),
  };

  InlineSpan _text(TextRun run, ReaderScope scope, Look look) {
    var style = const TextStyle();
    if (run.has(Marks.italic)) style = style.copyWith(fontStyle: FontStyle.italic);
    if (run.has(Marks.bold)) style = style.copyWith(fontWeight: FontWeight.w600);
    if (run.has(Marks.strike)) style = style.copyWith(decoration: TextDecoration.lineThrough);
    if (run.has(Marks.underline)) style = style.copyWith(decoration: TextDecoration.underline);
    if (run.has(Marks.small)) style = style.copyWith(fontSize: widget.style.fontSize! * 0.85);
    if (run.has(Marks.code)) {
      style = style.copyWith(
        fontFamily: figuresFont,
        fontFamilyFallback: const [],
        fontSize: widget.style.fontSize! * 0.82,
        backgroundColor: look.colors.rule.withValues(alpha: 0.6),
      );
    }
    final link = run.link;
    if (link != null) {
      // With an accent, links take its color; without, only an underline
      // tells them apart.
      final accented = look.colors.hasAccent;
      style = style.copyWith(
        color: accented ? look.colors.accentText : null,
        decoration: TextDecoration.underline,
        decorationColor: accented
            ? look.colors.accentText.withValues(alpha: 0.6)
            : look.colors.faint,
        decorationThickness: 1,
      );
    }
    // Superscript and subscript are raised or lowered small text, which a
    // TextSpan cannot do, so they are widgets, made clickable by hand.
    if (run.has(Marks.superscript) || run.has(Marks.subscript)) {
      final up = run.has(Marks.superscript);
      final size = widget.style.fontSize! * 0.7;
      final Widget raised = Transform.translate(
        offset: Offset(0, up ? -size * 0.55 : size * 0.3),
        child: Text(run.text, style: widget.style.merge(style).copyWith(fontSize: size)),
      );
      return WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: link == null
            ? raised
            : MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => scope.onHoverLink(link.url),
                onExit: (_) => scope.onHoverLink(null),
                child: ClickDetector(onTap: () => scope.onLink(link), child: raised),
              ),
      );
    }
    if (link == null) return TextSpan(text: run.text, style: style);
    final recognizer = _recognizerFor(link, scope);
    return TextSpan(
      text: run.text,
      style: style,
      recognizer: recognizer,
      mouseCursor: SystemMouseCursors.click,
      onEnter: (_) => scope.onHoverLink(link.url),
      onExit: (_) => scope.onHoverLink(null),
    );
  }
}

/// A footnote's number, raised. Pointing at it shows the footnote; clicking
/// keeps it open.
class FootnoteMark extends StatelessWidget {
  const FootnoteMark({super.key, required this.ref, required this.style});

  final FootnoteRef ref;
  final TextStyle style;

  Rect _where(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final look = Look.of(context);
    final size = style.fontSize! * 0.68;
    final mark = Transform.translate(
      offset: Offset(0, -size * 0.6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1.5),
        child: Text(
          ref.label,
          style: style.copyWith(
            fontSize: size,
            color: look.colors.detail,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    if (scope.inFootnote) return mark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => scope.onFootnote(ref, _where(context), pin: false),
      onExit: (_) => scope.onLeaveFootnote(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => scope.onFootnote(ref, _where(context), pin: true),
        child: mark,
      ),
    );
  }
}

/// TeX, typeset. If it cannot be (a command the typesetter lacks), the source
/// is shown instead, so nothing is lost.
class MathText extends StatelessWidget {
  const MathText(this.tex, {super.key, required this.style, required this.display});

  final String tex;
  final TextStyle style;
  final bool display;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Math.tex(
      tex,
      mathStyle: display ? MathStyle.display : MathStyle.text,
      textStyle: style.copyWith(fontFamily: null, fontFamilyFallback: const []),
      onErrorFallback: (error) => Text(
        display ? tex : ' $tex ',
        style: style.copyWith(
          fontFamily: figuresFont,
          fontSize: style.fontSize! * 0.82,
          color: look.colors.detail,
        ),
      ),
    );
  }
}
