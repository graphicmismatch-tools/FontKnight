import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/bitmap_export.dart' show PositionedGlyph;
import '../core/model.dart';
import '../core/shaper.dart';
import 'app_state.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

/// Kern and space glyphs inside real words: tap a letter, change the numbers.
class SpacingCard extends StatefulWidget {
  const SpacingCard({super.key});
  @override
  State<SpacingCard> createState() => _SpacingCardState();
}

class _SpacingCardState extends State<SpacingCard> {
  final _text = TextEditingController(text: 'AVATAR To. Wave');
  int _at = 1;
  double _scale = 5;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _kern(AppState s, String l, String r, int v) {
    final p = s.project;
    s.beginProjectEdit();
    // an explicit pair wins over class kerning, so this changes just these two glyphs
    final k = p.kerning.where((k) => k.left == l && k.right == r).firstOrNull;
    if (k != null) {
      k.value = v;
    } else {
      p.kerning.insert(0, KernPair(l, r, v));
    }
    s.touch();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    final line = shapeLine(p, _text.text.replaceAll('\n', ' '), ShapeOptions());
    final glyphs = line.glyphs;
    final at = glyphs.isEmpty ? -1 : _at.clamp(0, glyphs.length - 1);
    final g = at < 0 ? null : glyphs[at].glyph;
    // glyphs are listed left to right; in Hebrew and Arabic the letter read before is the next one
    final other = line.rtl ? at + 1 : at - 1;
    final before = g != null && other >= 0 && other < glyphs.length ? glyphs[other].glyph : null;
    final span = g == null ? null : inkSpan(p, g);

    void glyphEdit(void Function() f) {
      s.beginGlyphEdit(g);
      f();
      s.touch();
    }

    return SectionCard(
      title: 'Space letters in a word',
      help: 'bearing',
      subtitle: 'Tap a letter, then adjust it here. Kerning changes only that pair; space before and after changes the letter everywhere.',
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                decoration: const InputDecoration(labelText: 'Text', isDense: true, border: OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
            ),
            IconButton(tooltip: 'Smaller', icon: const Icon(Icons.zoom_out), onPressed: _scale > 2 ? () => setState(() => _scale--) : null),
            IconButton(tooltip: 'Larger', icon: const Icon(Icons.zoom_in), onPressed: _scale < 12 ? () => setState(() => _scale++) : null),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          color: scheme.surfaceContainerLowest,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Semantics(
              label: 'Spacing text. Tap a letter to select it.',
              child: GestureDetector(
                key: const ValueKey('spacing-text'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  final x = d.localPosition.dx / _scale - _margin;
                  for (var i = 0; i < glyphs.length; i++) {
                    if (x >= glyphs[i].x && x < glyphs[i].x + p.advanceOf(glyphs[i].glyph)) setState(() => _at = i);
                  }
                },
                child: CustomPaint(
                  size: Size((line.width + 2 * _margin) * _scale, p.metrics.height * _scale),
                  painter: _SpacingPainter(p, glyphs, at, _scale, scheme),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (g != null) ...[
          IntStepper(
            label: before == null ? 'Kerning (needs a letter before it)' : 'Kerning  ${before.label} ${g.label}',
            icon: Icons.compare_arrows,
            // no letter before it: nothing to kern
            value: before == null ? 0 : p.kernValue(before.name, g.name),
            min: before == null ? 0 : -64,
            max: before == null ? 0 : 64,
            onChanged: (v) => _kern(s, before!.name, g.name, v),
          ),
          if (span != null) ...[
            IntStepper(
              label: 'Space before ${g.label}',
              icon: Icons.align_horizontal_left,
              value: span.left,
              min: -64,
              max: 64,
              onChanged: (v) => glyphEdit(() => setBearings(p, g, left: v)),
            ),
            if (!p.metrics.monospace)
              IntStepper(
                label: 'Space after ${g.label}',
                icon: Icons.align_horizontal_right,
                value: p.advanceOf(g) - span.right,
                min: -64,
                max: 64,
                onChanged: (v) => glyphEdit(() => setBearings(p, g, right: v)),
              ),
          ],
        ],
      ],
    );
  }

  static const _margin = 3;
}

class _SpacingPainter extends CustomPainter {
  final Project p;
  final List<PositionedGlyph> glyphs;
  final int at;
  final double scale;
  final ColorScheme scheme;
  _SpacingPainter(this.p, this.glyphs, this.at, this.scale, this.scheme);

  @override
  void paint(Canvas canvas, Size size) {
    const m = _SpacingCardState._margin;
    for (var i = 0; i < glyphs.length; i++) {
      final pg = glyphs[i];
      final x = (pg.x + m) * scale;
      if (i == at) {
        canvas.drawRect(Rect.fromLTWH(x, 0, p.advanceOf(pg.glyph) * scale, size.height), Paint()..color = scheme.primaryContainer);
      }
    }
    for (final pg in glyphs) {
      final bv = p.resolve(pg.glyph);
      paintBitmap(canvas, p, bv, Offset((pg.x + m + bv.xOffset) * scale, pg.y * scale), scale, scheme.onSurface);
    }
  }

  @override
  bool shouldRepaint(_SpacingPainter old) => true;
}
