import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import 'app_state.dart';
import 'pixel_paint.dart';

class EditorCanvas extends StatefulWidget {
  const EditorCanvas({super.key});
  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> {
  int? _activePointer;
  int _drawValue = 1;
  (int, int)? _start, _last;
  List<List<int>> _preview = [];
  Uint8List? _moveOrigin;
  final Set<int> _touches = {};

  static const int _marginCells = 2;

  (int, int) _cellAt(Offset local, AppState s, Glyph g) {
    final cell = s.cellSize;
    final x = (local.dx / cell).floor() - _marginCells;
    final y = (local.dy / cell).floor() - 1;
    return (x, y);
  }

  void _setPixels(AppState s, Glyph g, Iterable<List<int>> pts, int v) {
    final h = s.project.metrics.height;
    for (final p in pts) {
      g.set(p[0], p[1], h, v);
      if (s.mirrorX) g.set(g.width - 1 - p[0], p[1], h, v);
    }
  }

  void _down(PointerDownEvent e, AppState s, Glyph g) {
    _touches.add(e.pointer);
    if (_touches.length > 1) {
      // second finger: cancel the stroke (lets the scroll view pan / zoom buttons be used)
      if (_activePointer != null) s.undo();
      _activePointer = null;
      _preview = [];
      setState(() {});
      return;
    }
    _activePointer = e.pointer;
    final erase =
        (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) ||
        s.tool == Tool.eraser ||
        (e.kind == PointerDeviceKind.invertedStylus);
    _drawValue = erase ? 0 : s.color;
    final c = _cellAt(e.localPosition, s, g);
    _start = c;
    _last = c;
    final h = s.project.metrics.height;
    switch (s.tool) {
      case Tool.picker:
        final bv = s.project.resolve(g);
        final v = bv.get(c.$1, c.$2);
        if (v != 0) s.color = v;
        s.tool = Tool.pencil;
        s.touch(markDirty: false);
        _activePointer = null;
        return;
      case Tool.fill:
        if (c.$1 < 0 || c.$2 < 0 || c.$1 >= g.width || c.$2 >= h) return;
        s.beginGlyphEdit(g);
        g.pixels = BitmapOps.flood(g.pixels, g.width, h, c.$1, c.$2, _drawValue);
        s.touch();
        _activePointer = null;
        return;
      case Tool.move:
        s.beginGlyphEdit(g);
        _moveOrigin = Uint8List.fromList(g.pixels);
        return;
      case Tool.entryAnchor:
      case Tool.exitAnchor:
        // tap a cell to place the anchor; tap it again (or right-click) to remove it
        s.beginGlyphEdit(g);
        final isEntry = s.tool == Tool.entryAnchor;
        final cur = isEntry ? g.entry : g.exit;
        final remove = _drawValue == 0 || (cur != null && cur.x == c.$1 && cur.y == c.$2);
        final a = remove ? null : Anchor(c.$1, c.$2);
        if (isEntry) {
          g.entry = a;
        } else {
          g.exit = a;
        }
        s.touch();
        _activePointer = null;
        return;
      case Tool.pencil:
      case Tool.eraser:
        s.beginGlyphEdit(g);
        _setPixels(s, g, [
          [c.$1, c.$2],
        ], _drawValue);
        s.touch();
        return;
      default:
        _preview = [
          [c.$1, c.$2],
        ];
        setState(() {});
    }
  }

  void _move(PointerMoveEvent e, AppState s, Glyph g) {
    if (e.pointer != _activePointer || _start == null) return;
    final c = _cellAt(e.localPosition, s, g);
    if (c == _last) return;
    final h = s.project.metrics.height;
    switch (s.tool) {
      case Tool.pencil:
      case Tool.eraser:
        _setPixels(s, g, BitmapOps.line(_last!.$1, _last!.$2, c.$1, c.$2), _drawValue);
        s.touch();
      case Tool.move:
        g.pixels = BitmapOps.shift(_moveOrigin!, g.width, h, c.$1 - _start!.$1, c.$2 - _start!.$2);
        s.touch();
      case Tool.line:
        _preview = BitmapOps.line(_start!.$1, _start!.$2, c.$1, c.$2);
      case Tool.rect:
      case Tool.rectFill:
        _preview = BitmapOps.rect(_start!.$1, _start!.$2, c.$1, c.$2, s.tool == Tool.rectFill);
      case Tool.ellipse:
        _preview = BitmapOps.ellipse(_start!.$1, _start!.$2, c.$1, c.$2, false);
      default:
    }
    _last = c;
    setState(() {});
  }

  void _up(PointerEvent e, AppState s, Glyph g) {
    _touches.remove(e.pointer);
    if (e.pointer != _activePointer) return;
    _activePointer = null;
    if (_preview.isNotEmpty && {Tool.line, Tool.rect, Tool.rectFill, Tool.ellipse}.contains(s.tool)) {
      s.beginGlyphEdit(g);
      _setPixels(s, g, _preview, _drawValue);
      s.touch();
    }
    _preview = [];
    _start = null;
    _moveOrigin = null;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = s.glyph;
    if (g == null) return const Center(child: Text('No glyph selected. Add one from the glyph list.'));
    final m = s.project.metrics;
    final adv = s.project.advanceOf(g);
    final cols = [g.width, adv - g.xOffset, -g.xOffset + adv].reduce((a, b) => a > b ? a : b) + _marginCells * 2;
    final size = Size(cols * s.cellSize, (m.height + 2) * s.cellSize);
    final scheme = Theme.of(context).colorScheme;
    return Listener(
      onPointerSignal: (e) {
        if (e is PointerScrollEvent && HardwareKeyboard.instance.isControlPressed) {
          s.autoZoom = false;
          s.cellSize = (s.cellSize * (e.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15)).clamp(6, 96);
          s.touch(markDirty: false);
        }
      },
      onPointerDown: (e) => _down(e, s, g),
      onPointerMove: (e) => _move(e, s, g),
      onPointerUp: (e) => _up(e, s, g),
      onPointerCancel: (e) => _up(e, s, g),
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: CustomPaint(
          size: size,
          painter: _EditorPainter(
            s.project,
            g,
            s.revision,
            s.cellSize,
            s.showGrid,
            s.showGuides,
            s.onionGlyph == null ? null : s.project.glyph(s.onionGlyph!),
            _preview,
            _drawValue == 0 ? null : paletteColor(s.project, _drawValue, scheme.onSurface),
            s.mirrorX,
            scheme,
          ),
        ),
      ),
    );
  }
}

class _EditorPainter extends CustomPainter {
  final Project p;
  final Glyph g;
  final int revision;
  final double cell;
  final bool grid, guides, mirror;
  final Glyph? onion;
  final List<List<int>> preview;
  final Color? previewColor;
  final ColorScheme scheme;
  _EditorPainter(
    this.p,
    this.g,
    this.revision,
    this.cell,
    this.grid,
    this.guides,
    this.onion,
    this.preview,
    this.previewColor,
    this.mirror,
    this.scheme,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final m = p.metrics;
    final ox = _EditorCanvasState._marginCells * cell, oy = cell;
    final ink = scheme.onSurface;
    final gridRect = Rect.fromLTWH(ox, oy, g.width * cell, m.height * cell);
    // canvas background
    canvas.drawRect(Offset.zero & size, Paint()..color = scheme.surfaceContainerLowest);
    canvas.drawRect(gridRect, Paint()..color = scheme.surface);
    // zones: descender + above cap
    final zone = Paint()..color = scheme.primary.withValues(alpha: 0.05);
    canvas.drawRect(Rect.fromLTWH(ox, oy + m.baseline * cell, g.width * cell, m.descent * cell), zone);
    canvas.drawRect(Rect.fromLTWH(ox, oy, g.width * cell, (m.baseline - m.capHeight) * cell), zone);

    // onion skin
    if (onion != null && onion != g) {
      paintBitmap(canvas, p, p.resolve(onion!), Offset(ox, oy), cell, scheme.tertiary, styled: false, opacity: 0.22);
    }
    // components (lighter) then own pixels
    if (g.components.isNotEmpty) {
      paintBitmap(canvas, p, p.resolve(g), Offset(ox, oy), cell, ink, styled: false, opacity: 0.45);
    }
    paintBitmap(canvas, p, BitmapView(g.width, m.height, g.pixels, 0), Offset(ox, oy), cell, ink, styled: false);

    // shape preview
    if (preview.isNotEmpty) {
      final pp = Paint()..color = (previewColor ?? scheme.error).withValues(alpha: previewColor == null ? 0.35 : 0.7);
      for (final pt in preview) {
        for (final x in mirror ? [pt[0], g.width - 1 - pt[0]] : [pt[0]]) {
          if (x < 0 || pt[1] < 0 || x >= g.width || pt[1] >= m.height) continue;
          canvas.drawRect(Rect.fromLTWH(ox + x * cell, oy + pt[1] * cell, cell, cell), pp);
        }
      }
    }

    // grid
    if (grid && cell >= 6) {
      final gp = Paint()
        ..color = scheme.outlineVariant.withValues(alpha: 0.6)
        ..strokeWidth = 1;
      for (var x = 0; x <= g.width; x++) {
        canvas.drawLine(Offset(ox + x * cell, oy), Offset(ox + x * cell, oy + m.height * cell), gp);
      }
      for (var y = 0; y <= m.height; y++) {
        canvas.drawLine(Offset(ox, oy + y * cell), Offset(ox + g.width * cell, oy + y * cell), gp);
      }
    }
    if (mirror) {
      canvas.drawLine(
        Offset(ox + g.width * cell / 2, oy - cell * 0.5),
        Offset(ox + g.width * cell / 2, oy + (m.height + 0.5) * cell),
        Paint()
          ..color = scheme.tertiary
          ..strokeWidth = 2,
      );
    }
    if (guides) {
      void hLine(int row, Color c, String label) {
        final y = oy + row * cell;
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y),
          Paint()
            ..color = c
            ..strokeWidth = 2,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(color: c, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(2, y - tp.height));
      }

      hLine(m.baseline, scheme.primary, 'baseline');
      hLine(m.baseline - m.xHeight, scheme.secondary.withValues(alpha: 0.8), 'x-height');
      hLine(m.baseline - m.capHeight, scheme.secondary.withValues(alpha: 0.5), 'cap');
      // pen origin and advance
      final originX = ox - g.xOffset * cell;
      final advX = originX + p.advanceOf(g) * cell;
      final vp = Paint()
        ..color = scheme.error.withValues(alpha: 0.7)
        ..strokeWidth = 2;
      canvas.drawLine(Offset(originX, 0), Offset(originX, size.height), vp);
      canvas.drawLine(Offset(advX, 0), Offset(advX, size.height), vp);
      final tp = TextPainter(
        text: TextSpan(
          text: 'advance ${p.advanceOf(g)}',
          style: TextStyle(color: scheme.error, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(advX + 3, size.height - tp.height - 2));
    }
    canvas.drawRect(
      gridRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = scheme.outline
        ..strokeWidth = 1.5,
    );
    // cursive anchors
    void anchor(Anchor? a, Color c, String label) {
      if (a == null) return;
      final r = Rect.fromLTWH(ox + a.x * cell, oy + a.y * cell, cell, cell).deflate(cell * 0.12);
      canvas.drawOval(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (cell * 0.12).clamp(2, 5)
          ..color = c,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: c, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(r.center.dx - tp.width / 2, r.top - tp.height - 1));
    }

    anchor(g.entry, const Color(0xff2e9e44), 'entry');
    anchor(g.exit, const Color(0xffe0442c), 'exit');
  }

  @override
  bool shouldRepaint(_EditorPainter old) => true;
}
