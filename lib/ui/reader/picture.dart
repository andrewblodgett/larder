/// Pictures in a post: loaded from the cache, no wider than the column
/// (unless wide pictures are on, see blocks.dart),
/// space kept for them while they load when the page says how big they are.
/// One that cannot load leaves its description in a thin outline.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/document.dart';
import '../../platform/picture_cache.dart';
import '../reading.dart';
import 'scope.dart';

/// The widest a picture gets inside a table cell.
const _tableWidth = 280.0;

/// The tallest a picture set among words gets: about a line and a half, like
/// an emoji or an icon.
const _inlineHeight = 28.0;

class PictureView extends StatefulWidget {
  const PictureView(this.picture, {super.key, this.inline = false, this.link});

  final Picture picture;

  /// Set among words rather than on its own line.
  final bool inline;

  /// A link around the picture, which clicking follows instead of showing the
  /// picture full-window.
  final Link? link;

  @override
  State<PictureView> createState() => _PictureViewState();
}

class _PictureViewState extends State<PictureView> {
  Future<PictureData>? _data;
  PictureCache? _cache;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cache = ReaderScope.of(context).pictures;
    if (cache != _cache) {
      _cache = cache;
      _data = cache.load(widget.picture.url);
    }
  }

  @override
  void didUpdateWidget(PictureView old) {
    super.didUpdateWidget(old);
    if (old.picture.url != widget.picture.url) _data = _cache!.load(widget.picture.url);
  }

  @override
  Widget build(BuildContext context) {
    final scope = ReaderScope.of(context);
    final picture = widget.picture;
    final link = widget.link ?? picture.link;
    return FutureBuilder<PictureData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _Missing(picture, reason: '${snapshot.error}');
        final data = snapshot.data;
        final shown = data == null ? _placeholder(context) : _image(data);
        // A picture among words (an icon, a formula) is as big as it gets
        // already: clicking it opens nothing, unless it is a link.
        final VoidCallback? onTap = link != null
            ? () => scope.onLink(link)
            : (data == null || widget.inline ? null : () => scope.onPicture(picture));
        if (onTap == null) return shown;
        return Clickable(onTap: onTap, builder: (context, hovered, focused) => shown);
      },
    );
  }

  Widget _image(PictureData data) {
    final picture = widget.picture;
    final inTable = ReaderScope.of(context).inTable;
    final look = Look.of(context);
    if (widget.inline) {
      return onLightGround(
        look,
        data,
        data.svg
            ? SvgPicture.memory(data.bytes, height: _inlineHeight)
            : Image.memory(data.bytes, height: _inlineHeight, gaplessPlayback: true),
      );
    }
    final Widget image = data.svg
        ? SvgPicture.memory(data.bytes, width: inTable ? _tableWidth : picture.width)
        : Image.memory(
            data.bytes,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            semanticLabel: picture.alt.isEmpty ? null : picture.alt,
          );
    final dim = look.colors.isDark && Reading.of(context).appearance.dimPictures;
    final grounded = onLightGround(look, data, image);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: inTable ? _tableWidth : double.infinity),
      // On a dark theme a bright picture glares; a little of the ground
      // showing through calms it.
      child: dim ? Opacity(opacity: 0.85, child: grounded) : grounded,
    );
  }

  /// While loading: the picture's own shape, faintly, if the page gave its
  /// size, so the text below does not jump when it arrives.
  Widget _placeholder(BuildContext context) {
    final look = Look.of(context);
    final ratio = widget.picture.aspectRatio;
    final box = DecoratedBox(
      decoration: BoxDecoration(color: look.colors.rule.withValues(alpha: 0.35)),
    );
    if (widget.inline) return const SizedBox(width: _inlineHeight, height: _inlineHeight);
    final width = ReaderScope.of(context).inTable ? _tableWidth : widget.picture.width;
    if (ratio == null) return SizedBox(height: 120, width: width, child: box);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width ?? double.infinity),
      child: AspectRatio(aspectRatio: ratio, child: box),
    );
  }
}

/// The light ground a see-through picture stands on, on a dark theme, as it
/// would on the white page it was drawn for: black lines or a black formula
/// on the theme's dark ground cannot be seen.
const _lightGround = Color(0xFFF4F1EA);

/// [image], on a light ground if it is see-through and the theme is dark.
/// The ground is exactly the picture's size: an opaque picture hides it.
Widget onLightGround(Look look, PictureData data, Widget image) {
  if (!look.colors.isDark || !data.seeThrough) return image;
  return DecoratedBox(
    decoration: BoxDecoration(color: _lightGround, borderRadius: BorderRadius.circular(2)),
    child: image,
  );
}

/// A picture that could not load: its description, in a thin outline, and a
/// way to try it in the browser.
class _Missing extends StatelessWidget {
  const _Missing(this.picture, {required this.reason});

  final Picture picture;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final scope = ReaderScope.of(context);
    return Clickable(
      onTap: () => scope.onLink(Link(picture.url)),
      builder: (context, hovered, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: hovered ? look.colors.detail : look.colors.rule),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          picture.alt.isEmpty ? 'A picture that did not load ($reason)' : picture.alt,
          style: look.type.small.copyWith(fontStyle: FontStyle.italic),
        ),
      ),
    );
  }
}

/// A picture filling the window, over the frosted background. Scroll or
/// pinch to zoom, drag to move; Esc, a click, or Close at the top closes it.
class FullPicture extends StatefulWidget {
  const FullPicture({super.key, required this.picture, required this.data, required this.onClose});

  final Picture picture;
  final PictureData data;
  final VoidCallback onClose;

  @override
  State<FullPicture> createState() => _FullPictureState();
}

class _FullPictureState extends State<FullPicture> {
  /// Where the pointer went down, to tell a click (which closes) from a drag
  /// (which moves the zoomed picture).
  Offset? _down;

  /// How far a click may wander and still be a click.
  static const _clickSlop = 8.0;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final data = widget.data;
    final image = data.svg
        ? SvgPicture.memory(data.bytes, fit: BoxFit.contain)
        : Image.memory(data.bytes, fit: BoxFit.contain, filterQuality: FilterQuality.high);
    return Stack(
      children: [
        Positioned.fill(
          // A Listener, not a tap recognizer: the zooming below takes part in
          // gestures, and would win any tap that moved a pixel.
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) => _down = event.position,
            onPointerUp: (event) {
              final down = _down;
              _down = null;
              if (down != null && (event.position - down).distance <= _clickSlop) {
                widget.onClose();
              }
            },
            child: ColoredBox(
              color: look.colors.ground.withValues(alpha: 0.94),
              child: InteractiveViewer(
                maxScale: 8,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(48),
                    child: onLightGround(look, data, image),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 52,
          right: 24,
          child: TextLink('Close (Esc)', style: look.type.small, onTap: widget.onClose),
        ),
      ],
    );
  }
}
