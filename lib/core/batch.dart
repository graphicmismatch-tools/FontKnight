// Operations on one or many glyphs: transforms, spacing, copy and paste, mark anchors.
import 'dart:math' as math;
import 'dart:typed_data';

import 'model.dart';
import 'unicode_data.dart' show belowMarks;

enum PixelTransform { left, right, up, down, flipH, flipV, rotateCw, rotateCcw, rotate180, bold, slant, unslant, outline, clear }

/// Apply [t] to [g]'s own pixels. Free columns are added around the glyph first, so nothing
/// is cut off at its edges. Returns false if there was no room (rotating a wide glyph).
bool transformGlyph(Project p, Glyph g, PixelTransform t, {int color = 1}) {
  final h = p.metrics.height;
  final pad = h + 2;
  final w = g.width + 2 * pad;
  final buf = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    buf.setRange(y * w + pad, y * w + pad + g.width, g.pixels, y * g.width);
  }
  final slope = p.metrics.slant > 0 ? p.metrics.slant : 3;
  final out = switch (t) {
    PixelTransform.left => BitmapOps.shift(buf, w, h, -1, 0),
    PixelTransform.right => BitmapOps.shift(buf, w, h, 1, 0),
    PixelTransform.up => BitmapOps.shift(buf, w, h, 0, -1),
    PixelTransform.down => BitmapOps.shift(buf, w, h, 0, 1),
    PixelTransform.flipH => BitmapOps.flipH(buf, w, h),
    PixelTransform.flipV => BitmapOps.flipV(buf, w, h),
    PixelTransform.rotateCw => _rotate(buf, w, h, 1),
    PixelTransform.rotate180 => _rotate(buf, w, h, 2),
    PixelTransform.rotateCcw => _rotate(buf, w, h, 3),
    PixelTransform.bold => BitmapOps.bold(buf, w, h),
    PixelTransform.slant => BitmapOps.slant(buf, w, h, p.metrics.baseline, slope),
    PixelTransform.unslant => BitmapOps.slant(buf, w, h, p.metrics.baseline, slope, reverse: true),
    PixelTransform.outline => BitmapOps.outline(buf, w, h, color),
    PixelTransform.clear => Uint8List(w * h),
  };
  if (out == null) return false;
  p.commitFrame(g, out, w, -pad);
  return true;
}

/// Turn the ink clockwise by [quarters] x 90 degrees about its own centre, kept inside the
/// line height. Null if the turned ink is taller than the line.
Uint8List? _rotate(Uint8List px, int w, int h, int quarters) {
  final b = bitmapBox(px, w, h);
  if (b == null) return px;
  final bw = b.x1 - b.x0 + 1, bh = b.y1 - b.y0 + 1;
  final nw = quarters.isOdd ? bh : bw, nh = quarters.isOdd ? bw : bh;
  if (nh > h) return null;
  final x0 = b.x0 + ((bw - nw) / 2).floor(), y0 = (b.y0 + ((bh - nh) / 2).floor()).clamp(0, h - nh);
  final out = Uint8List(w * h);
  for (var y = 0; y < bh; y++) {
    for (var x = 0; x < bw; x++) {
      final (nx, ny) = switch (quarters) {
        1 => (bh - 1 - y, x),
        2 => (bw - 1 - x, bh - 1 - y),
        _ => (y, bw - 1 - x),
      };
      out[(y0 + ny) * w + x0 + nx] = px[(b.y0 + y) * w + b.x0 + x];
    }
  }
  return out;
}

/// Ink columns of [g] measured from the pen, or null if it is blank.
({int left, int right})? inkSpan(Project p, Glyph g) {
  final bv = p.resolve(g);
  final b = bitmapBox(bv.pixels, bv.width, bv.height);
  return b == null ? null : (left: b.x0 + g.xOffset, right: b.x1 + 1 + g.xOffset);
}

/// Give [g] this much blank space before and/or after its ink.
void setBearings(Project p, Glyph g, {int? left, int? right}) {
  final span = inkSpan(p, g);
  if (span == null) return;
  final l = left ?? span.left, r = right ?? p.advanceOf(g) - span.right;
  g.xOffset += l - span.left;
  if (!p.metrics.monospace) g.advance = math.max(0, l + (span.right - span.left) + r);
}

/// Set the advance, keeping the drawing in place, or centred when [center] is true.
void setAdvance(Project p, Glyph g, int advance, {bool center = false}) {
  if (!p.metrics.monospace) g.advance = math.max(0, advance);
  if (center) centerInAdvance(p, g);
}

void centerInAdvance(Project p, Glyph g) {
  final span = inkSpan(p, g);
  if (span == null) return;
  final adv = p.advanceOf(g);
  g.xOffset += ((adv - (span.right - span.left)) / 2).floor() - span.left;
  if (!p.metrics.monospace) g.advance = adv; // the position is now deliberate: keep it
}

// ---------------------------------------------------------------- clipboard

/// A copied drawing, independent of the project it came from.
class GlyphClip {
  final String name;
  final int width, xOffset, baseline, height;
  final int? advance;
  final bool autoWidth;
  final Uint8List pixels;
  GlyphClip.of(Project p, Glyph g)
    : name = g.name,
      width = g.width,
      xOffset = g.xOffset,
      baseline = p.metrics.baseline,
      height = p.metrics.height,
      advance = g.advance,
      autoWidth = g.autoWidth,
      pixels = Uint8List.fromList(p.resolve(g).pixels);
}

/// Replace [g]'s drawing with [c], lined up on the baseline.
void pasteClip(Project p, Glyph g, GlyphClip c) {
  final h = p.metrics.height, dy = p.metrics.baseline - c.baseline;
  g
    ..components.clear()
    ..width = c.width
    ..xOffset = c.xOffset
    ..advance = c.advance
    ..autoWidth = c.autoWidth
    ..pixels = Uint8List(c.width * h);
  for (var y = 0; y < c.height; y++) {
    if (y + dy < 0 || y + dy >= h) continue;
    g.pixels.setRange((y + dy) * c.width, (y + dy + 1) * c.width, c.pixels, y * c.width);
  }
}

/// Make [g] a live copy of the glyph called [source]. False if that would loop.
bool pasteReference(Project p, Glyph g, String source) {
  final src = p.glyph(source);
  if (src == null || refersTo(p, source, g.name)) return false;
  g
    ..components = [Component(source, 0, 0)]
    ..width = src.width
    ..xOffset = src.xOffset
    ..advance = src.advance
    ..autoWidth = src.autoWidth
    ..pixels = Uint8List(src.width * p.metrics.height);
  return true;
}

/// True if [name] is [target] or is built from it, directly or through other glyphs.
bool refersTo(Project p, String name, String target, [int depth = 0]) {
  if (name == target) return true;
  if (depth > 16) return true;
  return p.glyph(name)?.components.any((c) => refersTo(p, c.glyph, target, depth + 1)) ?? false;
}

// ---------------------------------------------------------------- mark anchors

/// Place "top"/"bottom" anchors on letters and "_top"/"_bottom" on combining marks, with
/// one blank row between letter and accent. Existing anchors are kept unless [replace].
/// Returns how many glyphs changed.
int autoAnchors(Project p, Iterable<Glyph> glyphs, {bool replace = false}) {
  final h = p.metrics.height;
  var n = 0;
  for (final g in glyphs) {
    final bv = p.resolve(g);
    final b = bitmapBox(bv.pixels, bv.width, h);
    if (b == null) continue;
    final mark = p.isMark(g);
    final letter =
        g.unicodes.any((c) => _isLetter(c)) || (g.unicodes.isEmpty && (p.glyph(g.name.split('.').first)?.unicodes.any(_isLetter) ?? false));
    if (!mark && !letter) continue;
    final w = b.x1 - b.x0 + 1;
    final add = <String, Anchor>{};
    if (mark) {
      final x = b.x0 + w ~/ 2;
      if (g.unicodes.any(_isBelow)) {
        add['_bottom'] = Anchor(x, b.y0);
        add['bottom'] = Anchor(x, b.y1 + 2);
      } else {
        add['_top'] = Anchor(x, b.y1);
        add['top'] = Anchor(x, b.y0 - 2);
      }
    } else {
      final x = b.x0 + (w - 1) ~/ 2;
      add['top'] = Anchor(x, b.y0 - 2);
      add['bottom'] = Anchor(x, b.y1 + 1);
    }
    var changed = false;
    add.forEach((k, a) {
      if (!replace && g.anchors.containsKey(k)) return;
      g.anchors[k] = a;
      changed = true;
    });
    if (changed) n++;
  }
  return n;
}

bool _isBelow(int cp) =>
    belowMarks.contains(cp) ||
    const {0x64D, 0x650, 0x655, 0x656, 0x65F, 0x5B0, 0x5B1, 0x5B2, 0x5B3, 0x5B4, 0x5B5, 0x5B6, 0x5B7, 0x5B8, 0x5BB}.contains(cp) ||
    (cp >= 0xE38 && cp <= 0xE3A);

bool _isLetter(int c) =>
    !isCombiningMark(c) &&
    ((c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        (c >= 0xC0 && c <= 0x24F && c != 0xD7 && c != 0xF7) ||
        (c >= 0x250 && c <= 0x2AF) ||
        (c >= 0x370 && c <= 0x52F) ||
        (c >= 0x531 && c <= 0x587) ||
        (c >= 0x5D0 && c <= 0x5F2) ||
        (c >= 0x620 && c <= 0x6D3) ||
        (c >= 0x904 && c <= 0x939) ||
        (c >= 0xE01 && c <= 0xE2E) ||
        (c >= 0x10A0 && c <= 0x10FF) ||
        (c >= 0x1E00 && c <= 0x1FFF) ||
        (c >= 0xFB50 && c <= 0xFEFC));
