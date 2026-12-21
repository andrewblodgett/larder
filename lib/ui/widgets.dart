/// Small building blocks every page uses: clickable things, text links,
/// hairlines and the scrollbar, drawn from Flutter's widgets layer rather
/// than taken from Material. Taken from the journal.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'look.dart';

/// A click that counts even if the mouse moves a little while the button is
/// down, as a browser's links do.
///
/// A plain tap loses to anything else that wants the press: in a post, text
/// selection, which takes over once the mouse moves 2 pixels, so a link
/// clicked with a slight wobble did nothing. This claims a mouse press at
/// once instead, and still lets go if the mouse moves too far (about 18
/// pixels: then it was a drag). A touch press is not claimed, so a drag that
/// starts on a link still scrolls on a touchscreen.
class ClickRecognizer extends TapGestureRecognizer {
  ClickRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (event.kind == PointerDeviceKind.mouse) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    }
  }
}

/// [child], running [onTap] on a click (see [ClickRecognizer]), and
/// [onMiddleClick] on a click of the middle button.
class ClickDetector extends StatelessWidget {
  const ClickDetector({super.key, required this.onTap, this.onMiddleClick, required this.child});

  final VoidCallback? onTap;
  final VoidCallback? onMiddleClick;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      ClickRecognizer: GestureRecognizerFactoryWithHandlers<ClickRecognizer>(
        () => ClickRecognizer(debugOwner: this),
        (recognizer) => recognizer
          ..onTap = onTap
          ..onTertiaryTapUp = onMiddleClick == null ? null : (_) => onMiddleClick!(),
      ),
    },
    child: child,
  );
}

/// Gives [builder] whether the pointer is over it or it has keyboard focus,
/// and runs [onTap] on a click, Enter or Space.
class Clickable extends StatefulWidget {
  const Clickable({
    super.key,
    required this.onTap,
    required this.builder,
    this.tooltip,
    this.onMiddleClick,
  });

  final VoidCallback? onTap;

  /// A click with the middle button (the wheel), if it does something.
  final VoidCallback? onMiddleClick;
  final Widget Function(BuildContext context, bool hovered, bool focused) builder;
  final String? tooltip;

  @override
  State<Clickable> createState() => _ClickableState();
}

class _ClickableState extends State<Clickable> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget result = FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (on) => setState(() => _hovered = on),
      onShowFocusHighlight: (on) => setState(() => _focused = on),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call()),
      },
      child: ClickDetector(
        onTap: widget.onTap,
        onMiddleClick: widget.onMiddleClick,
        child: widget.builder(context, _hovered && enabled, _focused),
      ),
    );
    final tip = widget.tooltip;
    if (tip != null) result = Semantics(tooltip: tip, child: result);
    return result;
  }
}

/// Interface text that does something when clicked: detail color, ink on hover.
class TextLink extends StatelessWidget {
  const TextLink(this.label, {super.key, required this.onTap, this.style});

  final String label;
  final VoidCallback? onTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final base = style ?? look.type.text.copyWith(color: look.colors.detail);
    return Clickable(
      onTap: onTap,
      builder: (context, hovered, focused) => Text(
        label,
        style: base.copyWith(
          color: hovered || focused ? look.colors.ink : base.color,
          decoration: focused ? TextDecoration.underline : null,
          decorationColor: look.colors.ink,
        ),
      ),
    );
  }
}

/// A [TextLink] for something with no undo, such as unsubscribing: the first
/// click only asks, by changing the words to [confirm] in ink, and a second
/// click does it. Moving the pointer away asks again next time.
class ConfirmLink extends StatefulWidget {
  const ConfirmLink(
    this.label, {
    super.key,
    required this.confirm,
    required this.onConfirmed,
    this.style,
  });

  final String label;

  /// What it says after the first click: "Click again to …".
  final String confirm;
  final VoidCallback onConfirmed;
  final TextStyle? style;

  @override
  State<ConfirmLink> createState() => _ConfirmLinkState();
}

class _ConfirmLinkState extends State<ConfirmLink> {
  bool _asking = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final style = widget.style ?? look.type.text.copyWith(color: look.colors.detail);
    return MouseRegion(
      onExit: (_) {
        if (_asking) setState(() => _asking = false);
      },
      child: TextLink(
        _asking ? widget.confirm : widget.label,
        style: _asking ? style.copyWith(color: look.colors.ink) : style,
        onTap: _asking ? widget.onConfirmed : () => setState(() => _asking = true),
      ),
    );
  }
}

/// One of a few words to choose from, all in view: the chosen one in ink,
/// underlined in the accent; the others in detail until hovered. Used by the
/// settings page and a blog's level, so every choice looks the same.
class Choices<T> extends StatelessWidget {
  const Choices({
    super.key,
    required this.options,
    required this.chosen,
    required this.onChoose,
    this.style,
    this.styleOf,
  });

  final List<(T, String)> options;
  final T chosen;
  final void Function(T) onChoose;

  /// The size the words are set in; the interface's text size if null.
  final TextStyle? style;

  /// Each option's own look, to show what it does (a font in that font, an
  /// accent in that color).
  final TextStyle Function(T)? styleOf;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final base = style ?? look.type.text;
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final (value, name) in options)
          if (value == chosen)
            Text(
              name,
              style: base
                  .merge(styleOf?.call(value))
                  .copyWith(
                    color: styleOf?.call(value).color ?? look.colors.ink,
                    decoration: TextDecoration.underline,
                    decorationColor: look.colors.accent,
                    decorationThickness: 2,
                  ),
            )
          else
            TextLink(
              name,
              style: base
                  .merge(styleOf?.call(value))
                  .copyWith(color: styleOf?.call(value).color ?? look.colors.detail),
              onTap: () => onChoose(value),
            ),
      ],
    );
  }
}

class Hairline extends StatelessWidget {
  const Hairline({super.key, this.vertical = false});

  final bool vertical;

  static const thickness = 1.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: vertical ? thickness : double.infinity,
    height: vertical ? double.infinity : thickness,
    child: ColoredBox(color: Look.of(context).colors.rule),
  );
}

/// Thin scrollbars in the theme's colors, and drag-to-scroll with a mouse off
/// (a desktop selects text by dragging).
class QuietScrollBehavior extends ScrollBehavior {
  const QuietScrollBehavior({this.hidden = false});

  /// Keeps the scrollbar out of sight (while reading, with the chrome faded).
  final bool hidden;

  @override
  Set<PointerDeviceKind> get dragDevices => {PointerDeviceKind.touch, PointerDeviceKind.trackpad};

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    if (details.direction == AxisDirection.left || details.direction == AxisDirection.right) {
      return child;
    }
    return QuietScrollbar(controller: details.controller, hidden: hidden, child: child);
  }

  @override
  bool shouldNotify(QuietScrollBehavior oldDelegate) => hidden != oldDelegate.hidden;
}

/// The scrollbar: a thin thumb that shows while scrolling. [hidden]
/// keeps it out of sight (the thumb turns clear rather than going away, so the
/// scroll view under it keeps its place).
class QuietScrollbar extends StatelessWidget {
  const QuietScrollbar({
    super.key,
    required this.controller,
    required this.child,
    this.hidden = false,
  });

  final ScrollController? controller;
  final Widget child;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return RawScrollbar(
      controller: controller,
      thumbColor: hidden ? const Color(0x00000000) : look.colors.faint.withValues(alpha: 0.5),
      radius: const Radius.circular(3),
      thickness: 6,
      minThumbLength: 36,
      crossAxisMargin: 2,
      child: child,
    );
  }
}
