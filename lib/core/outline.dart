// Pixel bitmap -> vector contours (TrueType conventions: quadratic, clockwise outer
// contours, y-up font units).
import 'dart:math' as math;

import 'model.dart';

class Pt {
  final int x, y;
  final bool on;
  const Pt(this.x, this.y, [this.on = true]);
  @override
  String toString() => '($x,$y${on ? '' : ' off'})';
}

typedef Contour = List<Pt>;

class Bounds {
  int xMin = 0, yMin = 0, xMax = 0, yMax = 0;
  bool empty = true;
  void add(int x, int y) {
    if (empty) {
      xMin = xMax = x;
      yMin = yMax = y;
      empty = false;
      return;
    }
    if (x < xMin) xMin = x;
    if (x > xMax) xMax = x;
    if (y < yMin) yMin = y;
    if (y > yMax) yMax = y;
  }

  static Bounds of(List<Contour> cs) {
    final b = Bounds();
    for (final c in cs) {
      for (final p in c) {
        b.add(p.x, p.y);
      }
    }
    return b;
  }
}

/// Build contours for [bv]. If [color] is given only pixels of that palette index
/// are used (for colour layers), otherwise every non-empty pixel.
List<Contour> buildContours(BitmapView bv, int baseline, RenderStyle style, int unitsPerPixel, {int? color}) {
  bool filled(int x, int y) {
    final v = bv.get(x, y);
    return color == null ? v != 0 : v == color;
  }

  final u = unitsPerPixel;
  final ox = bv.xOffset;
  final size = style.pixelSize.clamp(0.2, 1.0);
  if (style.shape == PixelShape.square && size >= 0.999) {
    return _traceMerged(bv.width, bv.height, filled, (x) => (x + ox) * u, (row) => (baseline - row) * u);
  }
  final out = <Contour>[];
  final half = size * u / 2;
  for (var y = 0; y < bv.height; y++) {
    for (var x = 0; x < bv.width; x++) {
      if (!filled(x, y)) continue;
      final cx = (x + ox + 0.5) * u;
      final cy = (baseline - y - 0.5) * u;
      switch (style.shape) {
        case PixelShape.square:
          out.add(_rect(cx - half, cy - half, cx + half, cy + half));
        case PixelShape.circle:
          out.add(_circle(cx, cy, half));
        case PixelShape.rounded:
          out.add(_roundRect(cx - half, cy - half, cx + half, cy + half, half * 0.6));
        case PixelShape.diamond:
          out.add([
            Pt(cx.round(), (cy - half).round()),
            Pt((cx - half).round(), cy.round()),
            Pt(cx.round(), (cy + half).round()),
            Pt((cx + half).round(), cy.round()),
          ]);
      }
    }
  }
  return out;
}

Contour _rect(double x0, double y0, double x1, double y1) => [
  Pt(x0.round(), y0.round()),
  Pt(x0.round(), y1.round()),
  Pt(x1.round(), y1.round()),
  Pt(x1.round(), y0.round()),
];

Contour _circle(double cx, double cy, double r) {
  // 8 off-curve control points; implied on-curve midpoints lie exactly on the circle.
  final d = r / math.cos(math.pi / 8);
  final pts = <Pt>[];
  for (var k = 0; k < 8; k++) {
    final a = -k * math.pi / 4; // clockwise
    pts.add(Pt((cx + d * math.cos(a)).round(), (cy + d * math.sin(a)).round(), false));
  }
  return pts;
}

Contour _roundRect(double x0, double y0, double x1, double y1, double r) {
  int R(double v) => v.round();
  return [
    Pt(R(x0), R(y0 + r)),
    Pt(R(x0), R(y1 - r)),
    Pt(R(x0), R(y1), false),
    Pt(R(x0 + r), R(y1)),
    Pt(R(x1 - r), R(y1)),
    Pt(R(x1), R(y1), false),
    Pt(R(x1), R(y1 - r)),
    Pt(R(x1), R(y0 + r)),
    Pt(R(x1), R(y0), false),
    Pt(R(x1 - r), R(y0)),
    Pt(R(x0 + r), R(y0)),
    Pt(R(x0), R(y0), false),
  ];
}

/// Trace the union of filled pixels into clean, non-overlapping contours.
List<Contour> _traceMerged(int w, int h, bool Function(int, int) filled, int Function(int) xu, int Function(int) yu) {
  // Corner coordinates in pixel space: column c in [0..w], row line r in [0..h] (r = top edge of row r).
  // Edges go clockwise in y-up space (interior on the right).
  final edges = <int, List<int>>{}; // start key -> list of end keys
  int key(int c, int r) => (r + 1) * 4096 + (c + 1);
  void add(int c0, int r0, int c1, int r1) => edges.putIfAbsent(key(c0, r0), () => []).add(key(c1, r1));
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!filled(x, y)) continue;
      if (!filled(x - 1, y)) add(x, y + 1, x, y); // left side, going up (row lines grow downward)
      if (!filled(x, y - 1)) add(x, y, x + 1, y); // top side, going right
      if (!filled(x + 1, y)) add(x + 1, y, x + 1, y + 1); // right side, going down
      if (!filled(x, y + 1)) add(x + 1, y + 1, x, y + 1); // bottom side, going left
    }
  }
  int kc(int k) => k % 4096 - 1;
  int kr(int k) => k ~/ 4096 - 1;
  final contours = <Contour>[];
  while (edges.isNotEmpty) {
    final startKey = edges.keys.first;
    final pts = <int>[startKey];
    var cur = startKey;
    var dirX = 0, dirY = 0;
    while (true) {
      final outs = edges[cur]!;
      int next;
      if (outs.length == 1) {
        next = outs.removeAt(0);
      } else {
        // choose a right turn (in screen space, y down): right of (dx,dy) is (-dy,dx)
        var idx = 0;
        for (var i = 0; i < outs.length; i++) {
          final ndx = kc(outs[i]) - kc(cur), ndy = kr(outs[i]) - kr(cur);
          if (ndx == -dirY && ndy == dirX) idx = i;
        }
        next = outs.removeAt(idx);
      }
      if (outs.isEmpty) edges.remove(cur);
      dirX = kc(next) - kc(cur);
      dirY = kr(next) - kr(cur);
      cur = next;
      if (cur == startKey) break;
      pts.add(cur);
    }
    // drop collinear points
    final simp = <int>[];
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final a = pts[(i - 1 + n) % n], b = pts[i], c = pts[(i + 1) % n];
      final dx1 = kc(b) - kc(a), dy1 = kr(b) - kr(a), dx2 = kc(c) - kc(b), dy2 = kr(c) - kr(b);
      if (dx1 * dy2 - dy1 * dx2 != 0) simp.add(b);
    }
    contours.add([for (final k in simp) Pt(xu(kc(k)), yu(kr(k)))]);
  }
  return contours;
}

/// Reverse a contour's direction (for CFF, which wants counter-clockwise outer contours).
Contour reverseContour(Contour c) => c.reversed.toList();

/// Split a TrueType quadratic contour into segments: each is [p0, p1] (line) or [p0, ctrl, p2] (quad).
List<List<List<double>>> contourSegments(Contour c) {
  if (c.isEmpty) return [];
  final pts = c.map((p) => [p.x.toDouble(), p.y.toDouble(), p.on ? 1.0 : 0.0]).toList();
  // find / synthesise a starting on-curve point
  var start = pts.indexWhere((p) => p[2] == 1.0);
  List<List<double>> seq;
  if (start < 0) {
    final a = pts[0], b = pts[1 % pts.length];
    seq = [
      [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 1.0],
      ...pts.sublist(1),
      pts[0],
    ];
  } else {
    seq = [...pts.sublist(start), ...pts.sublist(0, start)];
  }
  final segs = <List<List<double>>>[];
  final first = seq[0];
  var cur = first;
  var i = 1;
  final n = seq.length;
  while (i <= n) {
    final p = i < n ? seq[i] : first;
    if (p[2] == 1.0) {
      segs.add([cur.sublist(0, 2), p.sublist(0, 2)]);
      cur = p;
      i++;
    } else {
      final q = i + 1 < n ? seq[i + 1] : first;
      List<double> end;
      if (q[2] == 1.0) {
        end = q;
        i += 2;
      } else {
        end = [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2, 1.0];
        i += 1;
      }
      segs.add([cur.sublist(0, 2), p.sublist(0, 2), end.sublist(0, 2)]);
      cur = end;
    }
  }
  return segs;
}
