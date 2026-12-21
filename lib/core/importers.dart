// Importers: BDF bitmap fonts, sprite-sheet slicing and raster (RGBA) to glyph conversion.
import 'dart:typed_data';

import 'model.dart';

/// Parse a BDF bitmap font into a new project.
Project importBdf(String text, {String? family}) {
  final lines = text.split(RegExp(r'\r?\n'));
  var ascent = 0, descent = 0, fbbH = 0, fbbY = 0;
  String? familyName;
  final chars = <_BdfChar>[];
  _BdfChar? cur;
  var inBitmap = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'\s+'));
    final kw = parts[0];
    if (inBitmap) {
      if (kw == 'ENDCHAR') {
        inBitmap = false;
        chars.add(cur!);
        cur = null;
      } else {
        cur!.rows.add(line);
      }
      continue;
    }
    switch (kw) {
      case 'FONTBOUNDINGBOX':
        fbbH = int.parse(parts[2]);
        fbbY = int.parse(parts[4]);
      case 'FONT_ASCENT':
        ascent = int.parse(parts[1]);
      case 'FONT_DESCENT':
        descent = int.parse(parts[1]);
      case 'FAMILY_NAME':
        familyName = line.substring(kw.length).trim().replaceAll('"', '');
      case 'STARTCHAR':
        cur = _BdfChar(parts.length > 1 ? parts.sublist(1).join('_') : 'glyph');
      case 'ENCODING':
        cur?.encoding = int.parse(parts[1]);
      case 'DWIDTH':
        cur?.dwidth = int.parse(parts[1]);
      case 'BBX':
        cur
          ?..w = int.parse(parts[1])
          ..h = int.parse(parts[2])
          ..xo = int.parse(parts[3])
          ..yo = int.parse(parts[4]);
      case 'BITMAP':
        inBitmap = true;
    }
  }
  if (ascent == 0 && descent == 0) {
    ascent = fbbH + fbbY;
    descent = -fbbY;
  }
  final p = Project();
  p.meta.family = family ?? familyName ?? 'Imported BDF';
  p.metrics
    ..height = (ascent + descent).clamp(1, 255)
    ..baseline = ascent.clamp(1, 255)
    ..spacing = 0
    ..lineGap = 0;
  final h = p.metrics.height;
  var capH = 0, xH = 0;
  for (final c in chars) {
    if (c.encoding < 0) continue;
    final width = [c.dwidth, c.xo + c.w, 1].reduce((a, b) => a > b ? a : b);
    final g = p.newGlyph(name: null, unicodes: [c.encoding], width: width);
    g.advance = c.dwidth;
    g.autoWidth = false; // keep the font's own bearings
    final top = ascent - (c.yo + c.h); // row of first bitmap line
    for (var r = 0; r < c.rows.length && r < c.h; r++) {
      final hex = c.rows[r];
      for (var x = 0; x < c.w; x++) {
        final byte = x ~/ 8;
        if (byte * 2 + 2 > hex.length) break;
        final v = int.parse(hex.substring(byte * 2, byte * 2 + 2), radix: 16);
        if ((v & (0x80 >> (x % 8))) != 0) g.set(c.xo + x, top + r, h, 1);
      }
    }
    if (c.encoding == 0x48) capH = c.yo + c.h;
    if (c.encoding == 0x78) xH = c.yo + c.h;
    p.addGlyph(g);
  }
  if (capH > 0) p.metrics.capHeight = capH;
  if (xH > 0) p.metrics.xHeight = xH;
  final mGlyph = p.glyphForChar(0x6E) ?? p.glyphForChar(0x4E);
  if (mGlyph != null) p.metrics.defaultWidth = mGlyph.width;
  p.reindex();
  return p;
}

class _BdfChar {
  final String name;
  int encoding = -1, dwidth = 0, w = 0, h = 0, xo = 0, yo = 0;
  final rows = <String>[];
  _BdfChar(this.name);
}

/// An RGBA image in memory.
class RgbaImage {
  final int width, height;
  final Uint8List data;
  RgbaImage(this.width, this.height, this.data);
  int pixel(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    final i = (y * width + x) * 4;
    return (data[i + 3] << 24) | (data[i] << 16) | (data[i + 1] << 8) | data[i + 2];
  }
}

enum InkMode { alpha, dark, light }

class SheetImportOptions {
  int cellW, cellH;
  int offsetX = 0, offsetY = 0, gapX = 0, gapY = 0;
  int columns = 0; // 0 = as many as fit
  String characters;
  int threshold = 128;
  InkMode mode = InkMode.alpha;
  bool keepColors = false;
  bool trim = true;
  int baselineInCell; // rows above baseline inside the cell
  bool replaceExisting = true;
  SheetImportOptions({required this.cellW, required this.cellH, required this.characters, required this.baselineInCell});
}

bool _isInk(int argb, InkMode mode, int threshold) {
  final a = (argb >> 24) & 0xff, r = (argb >> 16) & 0xff, g = (argb >> 8) & 0xff, b = argb & 0xff;
  final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;
  switch (mode) {
    case InkMode.alpha:
      return a >= threshold;
    case InkMode.dark:
      return a > 0 && lum < threshold;
    case InkMode.light:
      return a > 0 && lum >= threshold;
  }
}

/// Map a colour to the nearest palette entry (adding new entries if there is room).
int paletteIndexFor(Project p, int argb, int inkArgb) {
  final rgb = argb & 0xffffff;
  if ((inkArgb & 0xffffff) == rgb) return 1;
  var best = 1, bestD = 1 << 30;
  for (var i = 2; i < p.palette.length; i++) {
    final c = p.palette[i];
    if (c == null || c == 'ink') continue;
    final v = parseHexColor(c) & 0xffffff;
    final dr = ((v >> 16) & 0xff) - ((rgb >> 16) & 0xff);
    final dg = ((v >> 8) & 0xff) - ((rgb >> 8) & 0xff);
    final db = (v & 0xff) - (rgb & 0xff);
    final d = dr * dr + dg * dg + db * db;
    if (d < bestD) {
      bestD = d;
      best = i;
    }
  }
  if (bestD < 24 * 24 * 3) return best;
  if (p.palette.length < pixelChars.length) {
    p.palette.add(toHexColor(argb));
    return p.palette.length - 1;
  }
  return best;
}

/// Slice a sprite sheet into glyphs. Returns the number of glyphs imported.
int importSpriteSheet(Project p, RgbaImage img, SheetImportOptions o) {
  final h = p.metrics.height;
  final cols = o.columns > 0 ? o.columns : ((img.width - o.offsetX + o.gapX) ~/ (o.cellW + o.gapX)).clamp(1, 100000);
  final dy = p.metrics.baseline - o.baselineInCell;
  // most common opaque colour = ink (for keepColors)
  final counts = <int, int>{};
  if (o.keepColors) {
    for (var i = 0; i < img.width * img.height; i++) {
      final a = img.data[i * 4 + 3];
      if (a < 128) continue;
      final c = (img.data[i * 4] << 16) | (img.data[i * 4 + 1] << 8) | img.data[i * 4 + 2];
      counts[c] = (counts[c] ?? 0) + 1;
    }
  }
  var ink = 0;
  var bestCount = -1;
  counts.forEach((c, n) {
    if (n > bestCount) {
      bestCount = n;
      ink = c;
    }
  });
  var count = 0;
  final chars = o.characters.runes.toList();
  for (var i = 0; i < chars.length; i++) {
    final cp = chars[i];
    final cx = o.offsetX + (i % cols) * (o.cellW + o.gapX);
    final cy = o.offsetY + (i ~/ cols) * (o.cellH + o.gapY);
    if (cy + o.cellH > img.height + o.cellH) break;
    final cell = Uint8List(o.cellW * h);
    for (var y = 0; y < o.cellH; y++) {
      final gy = y + dy;
      if (gy < 0 || gy >= h) continue;
      for (var x = 0; x < o.cellW; x++) {
        final argb = img.pixel(cx + x, cy + y);
        if (!_isInk(argb, o.mode, o.threshold)) continue;
        cell[gy * o.cellW + x] = o.keepColors ? paletteIndexFor(p, argb, ink) : 1;
      }
    }
    var x0 = 0, x1 = o.cellW - 1;
    final box = bitmapBox(cell, o.cellW, h);
    if (o.trim) {
      if (box == null) {
        x0 = 0;
        x1 = (p.metrics.defaultWidth * 0.6).round().clamp(1, o.cellW) - 1;
      } else {
        x0 = box.x0;
        x1 = box.x1;
      }
    }
    final w = x1 - x0 + 1;
    var g = p.glyphForChar(cp);
    if (g != null && !o.replaceExisting) continue;
    g ??= p.addGlyph(p.newGlyph(unicodes: [cp], width: w));
    g.components.clear();
    g.autoWidth = o.trim;
    g.width = w;
    g.pixels = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        g.pixels[y * w + x] = cell[y * o.cellW + x + x0];
      }
    }
    count++;
  }
  p.reindex();
  return count;
}

/// Convert an anti-aliased rendering of one glyph (alpha channel) into pixels.
/// [img] must be exactly glyph-width x project height, top row = row 0.
void rasterToGlyph(Project p, Glyph g, RgbaImage img, int threshold) {
  final h = p.metrics.height;
  g.components.clear();
  g.width = img.width.clamp(1, 256);
  g.pixels = Uint8List(g.width * h);
  for (var y = 0; y < h && y < img.height; y++) {
    for (var x = 0; x < g.width; x++) {
      if (img.data[(y * img.width + x) * 4 + 3] >= threshold) g.pixels[y * g.width + x] = 1;
    }
  }
}

/// Suggest kerning for pairs of glyphs by comparing their pixel profiles.
/// Returns pairs whose visual gap exceeds [targetGap] (negative values) .
List<KernPair> suggestKerning(Project p, List<Glyph> glyphs, {int targetGap = 1, int maxKern = 3}) {
  final h = p.metrics.height;
  final right = <String, List<int?>>{}, left = <String, List<int?>>{};
  for (final g in glyphs) {
    final bv = p.resolve(g);
    final r = List<int?>.filled(h, null), l = List<int?>.filled(h, null);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < bv.width; x++) {
        if (bv.get(x, y) != 0) {
          l[y] ??= x + bv.xOffset;
          r[y] = p.advanceOf(g) - (x + bv.xOffset) - 1; // blank space to the right of the pixel
        }
      }
    }
    right[g.name] = r;
    left[g.name] = l;
  }
  final out = <KernPair>[];
  for (final a in glyphs) {
    for (final b in glyphs) {
      final ra = right[a.name]!, lb = left[b.name]!;
      int? gap;
      // compare each row with its neighbours (+-1) so diagonal shapes don't collide
      for (var y = 0; y < h; y++) {
        if (ra[y] == null) continue;
        for (var d = -1; d <= 1; d++) {
          final yy = y + d;
          if (yy < 0 || yy >= h || lb[yy] == null) continue;
          final gg = ra[y]! + lb[yy]!;
          if (gap == null || gg < gap) gap = gg;
        }
      }
      if (gap == null) continue;
      final k = -(gap - targetGap).clamp(0, maxKern);
      if (k < 0) out.add(KernPair(a.name, b.name, k));
    }
  }
  return out;
}
