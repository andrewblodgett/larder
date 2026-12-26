/// Your rating of a post, out of five stars with halves, at the end of the
/// article. Pointing shows what a click would give (the left half of a star is
/// the half star); clicking the rating it already has takes it away.
///
/// The stars are drawn, not typed: a star character can come out of the color
/// emoji font.
library;

import 'dart:math' as math;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

class StarRating extends StatefulWidget {
  const StarRating({super.key, required this.stars, required this.onChanged});

  /// 0.5 to 5 in halves, or null if unrated.
  final double? stars;

  /// Called with the new rating, or null when it is taken away.
  final ValueChanged<double?> onChanged;

  static const starSize = 22.0;
  static const gap = 6.0;

  @override
  State<StarRating> createState() => _StarRatingState();
}

class _StarRatingState extends State<StarRating> {
  /// The rating under the pointer, while it is over the stars.
  double? _pointing;

  /// The rating at a point [dx] pixels from the left: halves, from 0.5 to 5.
  double _ratingAt(double dx) {
    const pitch = StarRating.starSize + StarRating.gap;
    final star = (dx / pitch).floor().clamp(0, 4);
    final within = dx - star * pitch;
    final half = within < StarRating.starSize / 2 ? 0.5 : 1.0;
    return star + half;
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final shown = _pointing ?? widget.stars ?? 0;
    const width = 5 * StarRating.starSize + 4 * StarRating.gap;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (event) => setState(() => _pointing = _ratingAt(event.localPosition.dx)),
      onExit: (_) => setState(() => _pointing = null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final chosen = _ratingAt(details.localPosition.dx);
          widget.onChanged(chosen == widget.stars ? null : chosen);
        },
        child: Semantics(
          label: widget.stars == null ? 'Not rated' : 'Rated ${widget.stars} of 5 stars',
          child: CustomPaint(
            size: const Size(width, StarRating.starSize),
            painter: _StarsPainter(
              filled: shown,
              fill: _pointing == null ? look.colors.detail : look.colors.ink,
              outline: look.colors.faint,
            ),
          ),
        ),
      ),
    );
  }
}

class _StarsPainter extends CustomPainter {
  _StarsPainter({required this.filled, required this.fill, required this.outline});

  /// How many stars are filled, in halves.
  final double filled;
  final Color fill;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    const s = StarRating.starSize;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = outline;
    final paint = Paint()..color = fill;
    for (var i = 0; i < 5; i++) {
      final left = i * (s + StarRating.gap);
      final star = _star(Rect.fromLTWH(left, 0, s, s));
      final amount = (filled - i).clamp(0.0, 1.0);
      if (amount > 0) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(left, 0, s * amount, s));
        canvas.drawPath(star, paint);
        canvas.restore();
      }
      canvas.drawPath(star, stroke);
    }
  }

  /// A five-pointed star filling [box], point up.
  Path _star(Rect box) {
    final center = box.center.translate(0, box.height * 0.04);
    final outer = box.width / 2;
    final inner = outer * 0.42;
    final path = Path();
    for (var k = 0; k < 10; k++) {
      final radius = k.isEven ? outer : inner;
      final angle = -math.pi / 2 + k * math.pi / 5;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      k == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_StarsPainter old) =>
      old.filled != filled || old.fill != fill || old.outline != outline;
}
