import 'package:flutter/material.dart';

/// Glyphs drawn from the canvas SVG paths (no icon-font dependency).
enum OnepayGlyph {
  close(14, 14),
  back(14, 14),
  chevron(16, 16),
  card(24, 24),
  lock(14, 16),
  shield(12, 14),
  cvv(22, 16),
  download(16, 16),
  tag(18, 18);

  const OnepayGlyph(this.w, this.h);
  final double w;
  final double h;
}

/// Decorative icon, excluded from semantics. Size is the glyph's natural size
/// unless [scale] is given.
class OnepayIcon extends StatelessWidget {
  const OnepayIcon(this.glyph, {required this.color, this.size, super.key});

  final OnepayGlyph glyph;
  final Color color;

  /// Rendered width; height follows the glyph's aspect ratio.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final width = size ?? glyph.w;
    final height = width * glyph.h / glyph.w;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(painter: _GlyphPainter(glyph, color)),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);

  final OnepayGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / glyph.w, size.height / glyph.h);
    final stroke =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    switch (glyph) {
      case OnepayGlyph.close:
        stroke.strokeWidth = 1.8;
        canvas
          ..drawLine(const Offset(2, 2), const Offset(12, 12), stroke)
          ..drawLine(const Offset(12, 2), const Offset(2, 12), stroke);
      case OnepayGlyph.back:
        stroke.strokeWidth = 1.8;
        canvas.drawPath(
          Path()
            ..moveTo(9, 2)
            ..lineTo(4, 7)
            ..lineTo(9, 12),
          stroke,
        );
      case OnepayGlyph.chevron:
        stroke.strokeWidth = 1.7;
        canvas.drawPath(
          Path()
            ..moveTo(6, 3)
            ..lineTo(11, 8)
            ..lineTo(6, 13),
          stroke,
        );
      case OnepayGlyph.card:
        stroke.strokeWidth = 1.7;
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(2.5, 5.5, 19, 13),
              const Radius.circular(2.5),
            ),
            stroke,
          )
          ..drawLine(const Offset(2.5, 10), const Offset(21.5, 10), stroke)
          ..drawLine(const Offset(6, 14.5), const Offset(10, 14.5), stroke);
      case OnepayGlyph.lock:
        stroke.strokeWidth = 1.6;
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(1, 7, 12, 8),
              const Radius.circular(2),
            ),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4, 7)
              ..lineTo(4, 5)
              ..arcToPoint(
                const Offset(10, 5),
                radius: const Radius.circular(3),
              )
              ..lineTo(10, 7),
            stroke,
          );
      case OnepayGlyph.shield:
        stroke.strokeWidth = 1.3;
        canvas.drawPath(
          Path()
            ..moveTo(6, 1)
            ..lineTo(11, 3)
            ..lineTo(11, 7)
            ..cubicTo(11, 10, 8.8, 12.3, 6, 13)
            ..cubicTo(3.2, 12.3, 1, 10, 1, 7)
            ..lineTo(1, 3)
            ..close(),
          stroke,
        );
      case OnepayGlyph.cvv:
        stroke.strokeWidth = 1.4;
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(1, 1, 20, 14),
              const Radius.circular(2),
            ),
            stroke,
          )
          ..drawLine(const Offset(1, 5), const Offset(21, 5), stroke)
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(13, 8.5, 5, 3),
              const Radius.circular(1),
            ),
            Paint()..color = color,
          );
      case OnepayGlyph.download:
        stroke.strokeWidth = 1.6;
        canvas
          ..drawLine(const Offset(8, 2), const Offset(8, 10), stroke)
          ..drawPath(
            Path()
              ..moveTo(5, 7)
              ..lineTo(8, 10)
              ..lineTo(11, 7),
            stroke,
          )
          ..drawLine(const Offset(3, 13), const Offset(13, 13), stroke);
      case OnepayGlyph.tag:
        stroke.strokeWidth = 1.5;
        const r = Radius.circular(1.5);
        canvas
          ..drawPath(
            Path()
              ..moveTo(2, 3.5)
              ..arcToPoint(const Offset(3.5, 2), radius: r)
              ..lineTo(8.7, 2)
              ..cubicTo(9.1, 2, 9.5, 2.16, 9.76, 2.44)
              ..lineTo(15.56, 8.24)
              ..arcToPoint(const Offset(15.56, 10.36), radius: r)
              ..lineTo(10.36, 15.56)
              ..arcToPoint(const Offset(8.24, 15.56), radius: r)
              ..lineTo(2.44, 9.76)
              ..arcToPoint(const Offset(2, 8.7), radius: r)
              ..close(),
            stroke,
          )
          ..drawCircle(const Offset(5.8, 5.8), 1.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
