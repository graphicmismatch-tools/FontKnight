import 'package:material_ui/material_ui.dart';

import '../core/bitmap_export.dart' show PositionedGlyph;
import '../core/model.dart';
import '../core/shaper.dart';

Color paletteColor(Project p, int index, Color ink) {
  if (index <= 0) return Colors.transparent;
  if (index >= p.palette.length) return ink;
  final c = p.palette[index];
  if (c == null || c == 'ink') return ink;
  return Color(parseHexColor(c));
}

/// Draw one bitmap at [origin] (top-left of the glyph grid) with [cell] px per pixel.
void paintBitmap(Canvas canvas, Project p, BitmapView bv, Offset origin, double cell, Color ink, {bool styled = true, double opacity = 1}) {
  final paint = Paint()..isAntiAlias = styled && p.render.shape != PixelShape.square;
  final size = styled ? p.render.pixelSize.clamp(0.2, 1.0) : 1.0;
  final shape = styled ? p.render.shape : PixelShape.square;
  final inset = (1 - size) * cell / 2;
  // tiny overlap avoids hairline seams between square pixels
  final grow = shape == PixelShape.square && size >= 0.999 ? 0.35 : 0.0;
  for (var y = 0; y < bv.height; y++) {
    for (var x = 0; x < bv.width; x++) {
      final v = bv.pixels[y * bv.width + x];
      if (v == 0) continue;
      final c = paletteColor(p, v, ink);
      paint.color = opacity < 1 ? c.withValues(alpha: c.a * opacity) : c;
      final r = Rect.fromLTWH(origin.dx + x * cell + inset, origin.dy + y * cell + inset, cell - 2 * inset + grow, cell - 2 * inset + grow);
      switch (shape) {
        case PixelShape.square:
          canvas.drawRect(r, paint);
        case PixelShape.circle:
          canvas.drawOval(r, paint);
        case PixelShape.rounded:
          canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.3)), paint);
        case PixelShape.diamond:
          canvas.drawPath(
            Path()
              ..moveTo(r.center.dx, r.top)
              ..lineTo(r.right, r.center.dy)
              ..lineTo(r.center.dx, r.bottom)
              ..lineTo(r.left, r.center.dy)
              ..close(),
            paint,
          );
      }
    }
  }
}

/// Small glyph thumbnail.
class GlyphThumb extends StatelessWidget {
  final Project project;
  final Glyph glyph;
  final int revision;
  final Color ink;
  const GlyphThumb({super.key, required this.project, required this.glyph, required this.revision, required this.ink});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ThumbPainter(project, glyph, revision, ink), size: Size.infinite);
}

class _ThumbPainter extends CustomPainter {
  final Project p;
  final Glyph g;
  final int revision;
  final Color ink;
  _ThumbPainter(this.p, this.g, this.revision, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final bv = p.resolve(g);
    final h = p.metrics.height;
    final cell = (size.height / h).clamp(0.5, size.width / (bv.width.clamp(1, 999)));
    final w = bv.width * cell;
    final origin = Offset((size.width - w) / 2, (size.height - h * cell) / 2);
    // baseline hint
    canvas.drawLine(
      Offset(0, origin.dy + p.metrics.baseline * cell),
      Offset(size.width, origin.dy + p.metrics.baseline * cell),
      Paint()
        ..color = ink.withValues(alpha: 0.08)
        ..strokeWidth = 1,
    );
    paintBitmap(canvas, p, bv, origin, cell, ink, styled: false);
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => old.revision != revision || old.g != g || old.ink != ink;
}

/// Renders text with the project's own shaper (pixel-exact, like a game engine would).
class PixelText extends StatelessWidget {
  final Project project;
  final String text;
  final double scale;
  final Color ink;
  final ShapeOptions? options;
  final int revision;
  final bool styled;
  const PixelText({
    super.key,
    required this.project,
    required this.text,
    required this.scale,
    required this.ink,
    required this.revision,
    this.options,
    this.styled = true,
  });

  @override
  Widget build(BuildContext context) {
    final lines = shapeText(project, text, options);
    final m = project.metrics;
    var maxW = 1;
    for (final l in lines) {
      if (l.width > maxW) maxW = l.width;
    }
    final lineH = m.height + m.lineGap;
    return CustomPaint(
      size: Size(maxW * scale + scale * 2, (lines.length * lineH - m.lineGap).clamp(1, 1 << 20) * scale),
      painter: _TextPainter(project, lines, scale, ink, revision, lineH, styled),
    );
  }
}

class _TextPainter extends CustomPainter {
  final Project p;
  final List<ShapedLine> lines;
  final double scale;
  final Color ink;
  final int revision;
  final int lineH;
  final bool styled;
  _TextPainter(this.p, this.lines, this.scale, this.ink, this.revision, this.lineH, this.styled);

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final dxLine = line.rtl ? size.width - line.width * scale - scale : scale;
      for (final PositionedGlyph pg in line.glyphs) {
        final bv = p.resolve(pg.glyph);
        paintBitmap(canvas, p, bv, Offset(dxLine + (pg.x + bv.xOffset) * scale, (i * lineH + pg.y) * scale), scale, ink, styled: styled);
      }
    }
  }

  @override
  bool shouldRepaint(_TextPainter old) => true;
}
