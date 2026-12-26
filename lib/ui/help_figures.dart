// Small drawings for the help pages, drawn with the built-in fonts by the app's own shaper.
import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/bitmap_fonts.dart';
import '../core/model.dart';
import '../core/presets.dart';
import '../core/shaper.dart';
import '../core/starter.dart';
import 'help_content.dart';
import 'pixel_paint.dart';

final Project _latin = () {
  final p = createStarterProject();
  applyBlocks(p, ['latin1', 'combining']);
  autoAnchors(p, p.glyphs);
  return p;
}();
final Project _cursive = createCursiveDemo();
final Project _large = resizedProject(_latin, 24);
final Project _mono = () {
  final p = createStarterProject();
  p.metrics.monospace = true;
  return p;
}();
final Project _slanted = () {
  final p = createStarterProject();
  p.metrics.slant = 3;
  for (final g in p.glyphs) {
    transformGlyph(p, g, PixelTransform.slant);
  }
  return p;
}();

/// The rows a term is about: top, bottom (from the top of the grid).
(int, int) _rows(Metrics m, String term) => switch (term) {
  'x-height' => (m.baseline - m.xHeight, m.baseline),
  'cap-height' => (m.baseline - m.capHeight, m.baseline),
  'ascent' => (0, m.baseline),
  'descent' => (m.baseline, m.height),
  'line-height' => (0, m.height),
  'line-gap' => (m.height, m.height + m.lineGap),
  _ => (m.baseline, m.baseline),
};

/// Every line and height in one picture. Tapping a name calls [onTap] with the term id.
class LinesDiagram extends StatelessWidget {
  final ValueChanged<String> onTap;
  const LinesDiagram({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = _latin.metrics;
    return LayoutBuilder(
      builder: (context, c) {
        const labels = 112.0, pad = 14.0;
        final scale = ((c.maxWidth - labels) / 32).floorToDouble().clamp(6.0, 16.0);
        Widget name(String text, String term, double y) => Positioned(
          left: 0,
          top: pad + y - 14,
          width: labels - 4,
          height: 28,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onTap(term),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.primary),
              ),
            ),
          ),
        );
        return SizedBox(
          height: m.height * scale + 2 * pad,
          child: Stack(
            children: [
              Positioned(
                left: labels,
                right: 0,
                top: pad,
                height: m.height * scale,
                child: ClipRect(
                  child: CustomPaint(
                    painter: _LinesPainter(scheme, m, scale, null),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxWidth: double.infinity,
                        child: PixelText(project: _latin, text: 'Éxpdy', scale: scale, ink: scheme.onSurface, revision: 0),
                      ),
                    ),
                  ),
                ),
              ),
              name('ascent', 'ascent', 0),
              name('cap line', 'cap-height', (m.baseline - m.capHeight) * scale - (scale < 14 ? 4 : 0)),
              name('x-height', 'x-height', (m.baseline - m.xHeight) * scale + (scale < 14 ? 4 : 0)),
              name('baseline', 'baseline', m.baseline * scale - (scale < 14 ? 4 : 0)),
              name('descent', 'descent', m.height * scale + (scale < 14 ? 4 : 0)),
            ],
          ),
        );
      },
    );
  }
}

class _LinesPainter extends CustomPainter {
  final ColorScheme scheme;
  final Metrics m;
  final double scale;
  final String? term;
  _LinesPainter(this.scheme, this.m, this.scale, this.term);

  @override
  void paint(Canvas canvas, Size size) {
    void line(int row, {bool strong = false}) => canvas.drawLine(
      Offset(0, row * scale),
      Offset(size.width, row * scale),
      Paint()
        ..color = strong ? scheme.primary : scheme.outline.withValues(alpha: 0.6)
        ..strokeWidth = strong ? 2.5 : 1,
    );
    if (term == null) {
      for (final t in ['ascent', 'x-height', 'cap-height', 'descent']) {
        line(t == 'descent' ? m.height : _rows(m, t).$1);
      }
      line(m.baseline, strong: true);
      return;
    }
    final (a, b) = _rows(m, term!);
    canvas.drawRect(Rect.fromLTRB(0, a * scale, size.width, b * scale), Paint()..color = scheme.primary.withValues(alpha: 0.22));
    line(m.baseline);
    line(a, strong: true);
    line(b, strong: true);
  }

  @override
  bool shouldRepaint(_LinesPainter old) => old.scheme != scheme || old.scale != scale || old.term != term;
}

/// The drawing for [term], or nothing if it has none.
class TermFigure extends StatelessWidget {
  final HelpTerm term;
  const TermFigure(this.term, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final figure = term.figure;
    if (figure == null) return const SizedBox.shrink();
    Widget text(Project p, String s, {double scale = 4, ShapeOptions? options}) =>
        PixelText(project: p, text: s, scale: scale, ink: scheme.onSurface, revision: 0, options: options);
    Widget captioned(String caption, Widget child) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        child,
        const SizedBox(height: 4),
        Text(caption, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
    final parts = switch (figure) {
      HelpFigure.lines => [
        CustomPaint(
          painter: _LinesPainter(scheme, _latin.metrics, 5, term.id),
          child: text(_latin, term.id == 'line-gap' ? 'Éxpdy\nÉxpdy' : 'Éxpdy', scale: 5),
        ),
      ],
      HelpFigure.widths => [_WidthsFigure(term.id)],
      HelpFigure.kerning => [
        captioned('without', text(_latin, 'AVATAR To', options: ShapeOptions(kerning: false))),
        captioned('with kerning', text(_latin, 'AVATAR To')),
      ],
      HelpFigure.ligature => [
        captioned('off', text(_latin, 'fi', options: ShapeOptions(features: {}))),
        captioned('on', text(_latin, 'fi')),
        captioned(':heart:', text(_latin, ':heart:')),
      ],
      HelpFigure.components => [
        captioned('part', text(_latin, 'e')),
        captioned('part', text(_latin, '\u0301')),
        captioned('result', text(_latin, 'é')),
      ],
      HelpFigure.cursive => [captioned('letters joined by their anchors', text(_cursive, 'moon'))],
      HelpFigure.marks => [captioned('accents placed by anchors', text(_latin, 'x\u0301 q\u0308 m\u0303'))],
      HelpFigure.sizes => [captioned('12 px', text(_latin, 'Abc', scale: 2)), captioned('24 px', text(_large, 'Abc', scale: 2))],
      HelpFigure.monospace => [
        captioned('proportional', text(_latin, 'ill.\nWWW.', scale: 3)),
        captioned('monospace', text(_mono, 'ill.\nWWW.', scale: 3)),
      ],
      HelpFigure.slant => [captioned('upright', text(_latin, 'Hill')), captioned('slanted', text(_slanted, 'Hill'))],
    };
    return ExcludeSemantics(
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: scheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(8)),
        child: Wrap(spacing: 28, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: parts),
      ),
    );
  }
}

/// One letter with its bearings, width and advance measured underneath.
class _WidthsFigure extends StatelessWidget {
  final String term;
  const _WidthsFigure(this.term);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(size: const Size(236, 158), painter: _WidthsPainter(scheme, term, Directionality.of(context)));
  }
}

class _WidthsPainter extends CustomPainter {
  final ColorScheme scheme;
  final String term;
  final TextDirection direction;
  _WidthsPainter(this.scheme, this.term, this.direction);

  @override
  void paint(Canvas canvas, Size size) {
    const s = 14.0;
    final g = _latin.glyphForChar(0x48)!; // H, shown with 1 empty column on each side
    final m = _latin.metrics;
    final top = m.baseline - m.capHeight;
    final bottom = m.capHeight * s;
    final cols = g.width + 2;
    canvas.drawRect(Rect.fromLTWH(0, 0, cols * s, bottom), Paint()..color = scheme.primary.withValues(alpha: 0.08));
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, cols * s, bottom));
    paintBitmap(canvas, _latin, _latin.resolve(g), Offset(s, -top * s), s, scheme.onSurface);
    canvas.restore();
    void bar(double y, int from, int to, String label, String id) {
      final on = term == id;
      final paint = Paint()
        ..color = on ? scheme.primary : scheme.outline
        ..strokeWidth = on ? 4 : 2;
      canvas.drawLine(Offset(from * s + 1, y), Offset(to * s - 1, y), paint);
      if (label.isEmpty) return;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(fontSize: 12, color: on ? scheme.primary : scheme.onSurfaceVariant, fontWeight: on ? FontWeight.w700 : null),
        ),
        textDirection: direction,
      )..layout();
      tp.paint(canvas, Offset(cols * s + 12, y - tp.height / 2));
      tp.dispose();
    }

    bar(bottom + 14, 0, 1, '', 'bearing');
    bar(bottom + 14, cols - 1, cols, 'side bearings', 'bearing');
    bar(bottom + 32, 1, cols - 1, 'glyph width', 'width');
    bar(bottom + 50, 0, cols, 'advance', 'advance');
  }

  @override
  bool shouldRepaint(_WidthsPainter old) => old.scheme != scheme || old.term != term;
}
