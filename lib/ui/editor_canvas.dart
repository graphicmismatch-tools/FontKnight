import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import 'app_state.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

/// The pixel editor. The drawing field is larger than the glyph: it fills the view and
/// always keeps free columns on both sides and free rows above and below. Ink drawn
/// outside the glyph's box widens the glyph (above/below, it asks before making the whole
/// font taller), and with automatic width the glyph is trimmed to its ink after every stroke.
class EditorCanvas extends StatefulWidget {
  /// Space available for the canvas; the field grows to fill it.
  final Size? viewport;
  const EditorCanvas({super.key, this.viewport});

  /// Free cells always shown around the glyph.
  static const int minPadX = 3, minPadY = 2;

  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> with SingleTickerProviderStateMixin {
  int? _activePointer;
  int _drawValue = 1;
  (int, int)? _start, _last;
  List<List<int>> _preview = [];
  final Set<int> _touches = {};

  // Layout of the field: glyph column 0 is field column _padX, glyph row 0 is field row _padY.
  int _padX = EditorCanvas.minPadX, _padY = EditorCanvas.minPadY;
  int _fieldW = 1, _fieldH = 1;
  int _glyphW = 1;

  // Stroke in progress: drawn into a field-sized buffer, committed on release.
  Uint8List? _work;
  Uint8List? _moveOrigin;

  // brief highlight of the glyph box when automatic width resizes it
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  bool _asking = false;

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  static const _workTools = {Tool.pencil, Tool.eraser, Tool.line, Tool.rect, Tool.rectFill, Tool.ellipse, Tool.move};

  (int, int) _cellAt(Offset local, AppState s) => ((local.dx / s.cellSize).floor(), (local.dy / s.cellSize).floor());

  void _layout(AppState s, Glyph g) {
    if (_work != null) return; // frozen while drawing
    final p = s.project;
    final cell = s.cellSize;
    final h = p.metrics.height;
    final vp = widget.viewport;
    final viewCols = vp == null ? 0 : (vp.width / cell).floor();
    final viewRows = vp == null ? 0 : (vp.height / cell).floor();
    final adv = p.advanceOf(g);
    // keep the pen origin and advance line inside the field
    final needLeft = math.max(0, g.xOffset > 0 ? 0 : -g.xOffset) + 1;
    final needRight = math.max(0, adv - g.xOffset - g.width) + 1;
    final padX = [EditorCanvas.minPadX, needLeft, needRight, ((viewCols - g.width) / 2).floor()].reduce(math.max);
    _padX = math.min(padX, 128);
    _padY = math.min(math.max(EditorCanvas.minPadY, ((viewRows - h) / 2).floor()), 64);
    _glyphW = g.width;
    _fieldW = g.width + 2 * _padX;
    _fieldH = h + 2 * _padY;
  }

  void _beginWork(AppState s, Glyph g) {
    final h = s.project.metrics.height;
    final w = Uint8List(_fieldW * _fieldH);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < g.width; x++) {
        w[(y + _padY) * _fieldW + x + _padX] = g.pixels[y * g.width + x];
      }
    }
    _work = w;
  }

  void _plot(AppState s, Iterable<List<int>> pts, int v) {
    final w = _work;
    if (w == null) return;
    void put(int x, int y) {
      if (x < 0 || y < 0 || x >= _fieldW || y >= _fieldH) return;
      w[y * _fieldW + x] = v;
    }

    for (final p in pts) {
      put(p[0], p[1]);
      if (s.mirrorX) put(2 * _padX + _glyphW - 1 - p[0], p[1]);
    }
  }

  void _cancelStroke() {
    _activePointer = null;
    _preview = [];
    _work = null;
    _moveOrigin = null;
    _start = null;
  }

  /// Write the stroke back: grow the line height if ink went above/below, then let the
  /// project pick the glyph's new frame (trim to ink, or grow to include it).
  Future<void> _commit(AppState s, Glyph g) async {
    final w = _work;
    if (w == null) return;
    final p = s.project;
    final m = p.metrics;
    final h = m.height;
    var top = 0, bottom = 0;
    final box = bitmapBox(w, _fieldW, _fieldH);
    if (box != null) {
      top = math.max(0, _padY - box.y0);
      bottom = math.max(0, box.y1 - (_padY + h - 1));
      top = math.min(top, 200 - m.baseline);
      bottom = math.min(bottom, 200 - m.descent);
    }
    if (top > 0 || bottom > 0) {
      // This changes every glyph, so never do it on a stray click.
      _asking = true;
      final grow = await _askGrow(top, bottom);
      _asking = false;
      if (!mounted) return;
      if (grow == null) {
        _work = null; // cancel the stroke
        setState(() {});
        return;
      }
      if (!grow) top = bottom = 0; // keep inside: rows outside are dropped
    }
    final grew = top > 0 || bottom > 0;
    if (grew) {
      s.beginProjectEdit();
      p.setVertical(m.baseline + top, m.descent + bottom);
    } else {
      s.beginGlyphEdit(g);
    }
    final nh = p.metrics.height;
    final buf = Uint8List(_fieldW * nh);
    for (var r = 0; r < nh; r++) {
      final wy = r - top + _padY;
      if (wy < 0 || wy >= _fieldH) continue;
      buf.setRange(r * _fieldW, (r + 1) * _fieldW, w, wy * _fieldW);
    }
    final oldWidth = g.width;
    p.commitFrame(g, buf, _fieldW, -_padX);
    _work = null;
    if (g.width != oldWidth && p.usesAutoWidth(g)) _flash.forward(from: 0);
    s.touch();
    if (grew && mounted) toast(context, 'Line height is now ${p.metrics.height} px (undo to revert)');
  }

  /// true = make the font taller, false = keep the drawing inside, null = cancel the stroke.
  Future<bool?> _askGrow(int top, int bottom) {
    final where = [
      if (top > 0) '$top row${top == 1 ? '' : 's'} above',
      if (bottom > 0) '$bottom row${bottom == 1 ? '' : 's'} below',
    ].join(' and ');
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.height),
        title: const Text('Make the font taller?'),
        content: Text('You drew outside the line height. Adding $where changes every glyph in the font.'),
        actions: [
          TextButton.icon(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.undo), label: const Text('Cancel stroke')),
          TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.crop), label: const Text('Keep inside')),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.height), label: const Text('Make taller')),
        ],
      ),
    );
  }

  void _down(PointerDownEvent e, AppState s, Glyph g) {
    if (_asking) return;
    _touches.add(e.pointer);
    if (_touches.length > 1) {
      // second finger: drop the stroke (lets the scroll view pan / zoom buttons be used)
      _cancelStroke();
      setState(() {});
      return;
    }
    _activePointer = e.pointer;
    final erase =
        (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) ||
        s.tool == Tool.eraser ||
        (e.kind == PointerDeviceKind.invertedStylus);
    _drawValue = erase ? 0 : s.color;
    final c = _cellAt(e.localPosition, s);
    _start = c;
    _last = c;
    final gx = c.$1 - _padX, gy = c.$2 - _padY;
    final h = s.project.metrics.height;
    if (_workTools.contains(s.tool)) _beginWork(s, g);
    switch (s.tool) {
      case Tool.picker:
        final v = s.project.resolve(g).get(gx, gy);
        if (v != 0) s.color = v;
        s.tool = Tool.pencil;
        s.touch(markDirty: false);
        _activePointer = null;
        return;
      case Tool.fill:
        if (gx < 0 || gy < 0 || gx >= g.width || gy >= h) return;
        s.beginGlyphEdit(g);
        g.pixels = BitmapOps.flood(g.pixels, g.width, h, gx, gy, _drawValue);
        s.project.autoFit(g);
        s.touch();
        _activePointer = null;
        return;
      case Tool.move:
        _moveOrigin = Uint8List.fromList(_work!);
        setState(() {});
        return;
      case Tool.entryAnchor:
      case Tool.exitAnchor:
        // tap a cell to place the anchor; tap it again (or right-click) to remove it
        s.beginGlyphEdit(g);
        final isEntry = s.tool == Tool.entryAnchor;
        final cur = isEntry ? g.entry : g.exit;
        final remove = _drawValue == 0 || (cur != null && cur.x == gx && cur.y == gy);
        final a = remove ? null : Anchor(gx, gy);
        if (isEntry) {
          g.entry = a;
        } else {
          g.exit = a;
        }
        s.touch();
        _activePointer = null;
        return;
      case Tool.markAnchor:
        s.beginGlyphEdit(g);
        final old = g.anchors[s.anchorName];
        if (_drawValue == 0 || (old != null && old.x == gx && old.y == gy)) {
          g.anchors.remove(s.anchorName);
        } else {
          g.anchors[s.anchorName] = Anchor(gx, gy);
        }
        s.touch();
        _activePointer = null;
        return;
      case Tool.pencil:
      case Tool.eraser:
        _plot(s, [
          [c.$1, c.$2],
        ], _drawValue);
        setState(() {});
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
    final c = _cellAt(e.localPosition, s);
    if (c == _last) return;
    switch (s.tool) {
      case Tool.pencil:
      case Tool.eraser:
        _plot(s, BitmapOps.line(_last!.$1, _last!.$2, c.$1, c.$2), _drawValue);
      case Tool.move:
        if (_moveOrigin != null) {
          _work = BitmapOps.shift(_moveOrigin!, _fieldW, _fieldH, c.$1 - _start!.$1, c.$2 - _start!.$2);
        }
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
    if (_preview.isNotEmpty) _plot(s, _preview, _drawValue);
    _preview = [];
    _start = null;
    _moveOrigin = null;
    if (_work != null) _commit(s, g);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = s.glyph;
    if (g == null) return const Center(child: Text('No glyph selected. Add one from the glyph list.'));
    if (_work != null && !_asking && g.width != _glyphW) _cancelStroke(); // glyph changed under us
    _layout(s, g);
    final size = Size(_fieldW * s.cellSize, _fieldH * s.cellSize);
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
        child: Semantics(
          label:
              'Pixel editor for ${g.unicodes.isEmpty ? g.name : '"${g.label}"'}, ${g.width} by ${s.project.metrics.height} pixels, '
              '${g.pixels.where((v) => v != 0).length} pixels set. Tool: ${s.tool.name}.',
          image: true,
          child: AnimatedBuilder(
            animation: _flash,
            builder: (context, _) => CustomPaint(
              size: size,
              painter: _EditorPainter(
                flash: _flash.isAnimating ? 1 - _flash.value : 0,
                p: s.project,
                g: g,
                cell: s.cellSize,
                padX: _padX,
                padY: _padY,
                fieldW: _fieldW,
                fieldH: _fieldH,
                work: _work,
                grid: s.showGrid,
                guides: s.showGuides,
                onion: s.onionGlyph == null ? null : s.project.glyph(s.onionGlyph!),
                preview: _preview,
                previewColor: _drawValue == 0 ? null : paletteColor(s.project, _drawValue, scheme.onSurface),
                mirror: s.mirrorX,
                autoWidth: s.project.usesAutoWidth(g),
                scheme: scheme,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorPainter extends CustomPainter {
  final Project p;
  final Glyph g;
  final double cell;
  final int padX, padY, fieldW, fieldH;
  final Uint8List? work;
  final bool grid, guides, mirror, autoWidth;
  final Glyph? onion;
  final List<List<int>> preview;
  final Color? previewColor;
  final ColorScheme scheme;
  final double flash;
  _EditorPainter({
    this.flash = 0,
    required this.p,
    required this.g,
    required this.cell,
    required this.padX,
    required this.padY,
    required this.fieldW,
    required this.fieldH,
    required this.work,
    required this.grid,
    required this.guides,
    required this.onion,
    required this.preview,
    required this.previewColor,
    required this.mirror,
    required this.autoWidth,
    required this.scheme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final m = p.metrics;
    final ox = padX * cell, oy = padY * cell;
    final ink = scheme.onSurface;
    final gridRect = Rect.fromLTWH(ox, oy, g.width * cell, m.height * cell);
    // field background; the glyph's box is a little brighter
    canvas.drawRect(Offset.zero & size, Paint()..color = scheme.surfaceContainerLow);
    canvas.drawRect(Rect.fromLTWH(0, oy, size.width, m.height * cell), Paint()..color = scheme.surfaceContainerLowest);
    canvas.drawRect(gridRect, Paint()..color = scheme.surface);
    // zones: descender + above cap
    final zone = Paint()..color = scheme.primary.withValues(alpha: 0.05);
    canvas.drawRect(Rect.fromLTWH(0, oy + m.baseline * cell, size.width, m.descent * cell), zone);
    canvas.drawRect(Rect.fromLTWH(0, oy, size.width, (m.baseline - m.capHeight) * cell), zone);

    // onion skin
    if (onion != null && onion != g) {
      paintBitmap(canvas, p, p.resolve(onion!), Offset(ox, oy), cell, scheme.tertiary, styled: false, opacity: 0.22);
    }
    // components (lighter) then own pixels
    if (g.components.isNotEmpty) {
      paintBitmap(canvas, p, p.resolve(g), Offset(ox, oy), cell, ink, styled: false, opacity: 0.45);
    }
    if (work != null) {
      paintBitmap(canvas, p, BitmapView(fieldW, fieldH, work!, 0), Offset.zero, cell, ink, styled: false);
    } else {
      paintBitmap(canvas, p, BitmapView(g.width, m.height, g.pixels, 0), Offset(ox, oy), cell, ink, styled: false);
    }

    // shape preview
    if (preview.isNotEmpty) {
      final pp = Paint()..color = (previewColor ?? scheme.error).withValues(alpha: previewColor == null ? 0.35 : 0.7);
      for (final pt in preview) {
        for (final x in mirror ? [pt[0], 2 * padX + g.width - 1 - pt[0]] : [pt[0]]) {
          if (x < 0 || pt[1] < 0 || x >= fieldW || pt[1] >= fieldH) continue;
          canvas.drawRect(Rect.fromLTWH(x * cell, pt[1] * cell, cell, cell), pp);
        }
      }
    }

    // grid over the whole field, stronger inside the glyph box
    if (grid && cell >= 6) {
      final outer = Paint()
        ..color = scheme.outlineVariant.withValues(alpha: 0.25)
        ..strokeWidth = 1;
      for (var x = 0; x <= fieldW; x++) {
        canvas.drawLine(Offset(x * cell, 0), Offset(x * cell, size.height), outer);
      }
      for (var y = 0; y <= fieldH; y++) {
        canvas.drawLine(Offset(0, y * cell), Offset(size.width, y * cell), outer);
      }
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
        Offset(ox + g.width * cell / 2, 0),
        Offset(ox + g.width * cell / 2, size.height),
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
          text: '${autoWidth ? 'auto ' : ''}advance ${p.advanceOf(g)}',
          style: TextStyle(color: scheme.error, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(advX + 3, size.height - tp.height - 2));
    }
    // glyph box: primary colour when the width is automatic, flashing when it just resized
    canvas.drawRect(
      gridRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = autoWidth ? Color.lerp(scheme.primary.withValues(alpha: 0.6), scheme.primary, flash)! : scheme.outline
        ..strokeWidth = 1.5 + 3 * flash,
    );
    if (autoWidth) {
      final tp = TextPainter(
        text: TextSpan(
          text: '↔ auto width',
          style: TextStyle(color: scheme.primary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(ox, oy - tp.height - 2));
    }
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
    g.anchors.forEach((name, a) => anchor(a, const Color(0xff8e5bd6), name));
  }

  @override
  bool shouldRepaint(_EditorPainter old) => true;
}
