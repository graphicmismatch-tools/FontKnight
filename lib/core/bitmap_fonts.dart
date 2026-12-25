// Classic bitmap font formats, read and write: PCF (X11), FNT/FON (Windows) and bitmap
// strikes inside sfnt files (EBLC/EBDT in .ttf/.otf, and bitmap-only .otb).
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math' as math;
import 'dart:typed_data';

import 'binary.dart';
import 'codepages.dart';
import 'importers.dart' show importBdf;
import 'model.dart';

/// One glyph's ink, positioned relative to the pen origin on the baseline.
class InkGlyph {
  final String name;
  final List<int> unicodes;

  /// [left]: columns from the pen to the first column. [top]: rows from the baseline up to
  /// the top edge of the first row.
  final int w, h, left, top, advance;
  final Uint8List px; // w * h, 0 = blank
  InkGlyph(this.name, this.unicodes, this.w, this.h, this.left, this.top, this.advance, this.px);

  int get bottom => top - h;
  bool at(int x, int y) => x >= 0 && y >= 0 && x < w && y < h && px[y * w + x] != 0;

  factory InkGlyph.of(Project p, Glyph g) {
    final bv = p.resolve(g);
    final b = bitmapBox(bv.pixels, bv.width, bv.height);
    if (b == null) return InkGlyph(g.name, g.unicodes, 0, 0, 0, 0, p.advanceOf(g), Uint8List(0));
    final w = b.x1 - b.x0 + 1, h = b.y1 - b.y0 + 1;
    final px = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        px[y * w + x] = bv.get(b.x0 + x, b.y0 + y);
      }
    }
    return InkGlyph(g.name, g.unicodes, w, h, b.x0 + bv.xOffset, p.metrics.baseline - b.y0, p.advanceOf(g), px);
  }

  /// Rows packed most significant bit first, each padded to [pad] bytes.
  Uint8List packed([int pad = 1]) {
    final stride = ((w + 7) ~/ 8 + pad - 1) ~/ pad * pad;
    final out = Uint8List(stride * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (at(x, y)) out[y * stride + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
    return out;
  }
}

/// Build a project from imported bitmaps. Ink outside ascent/descent raises the grid so
/// nothing is lost; ink left of the pen becomes a negative X offset.
Project projectFromInk(String family, int ascent, int descent, List<InkGlyph> glyphs) {
  final p = Project();
  p.meta.family = family.trim().isEmpty ? 'Imported font' : family.trim();
  var asc = ascent, desc = descent;
  for (final g in glyphs) {
    if (g.w == 0 || g.h == 0) continue;
    asc = math.max(asc, g.top);
    desc = math.max(desc, -g.bottom);
  }
  asc = asc.clamp(1, 200);
  desc = desc.clamp(0, 200);
  p.metrics
    ..height = asc + desc
    ..baseline = asc
    ..spacing = 0
    ..lineGap = 0;
  final h = p.metrics.height;
  int? capH, xH;
  for (final ig in glyphs) {
    final left = math.min(0, ig.left);
    final right = [ig.advance, ig.left + ig.w, left + 1].reduce(math.max);
    final g = p.newGlyph(name: ig.unicodes.isEmpty ? ig.name : null, unicodes: ig.unicodes, width: right - left);
    g
      ..xOffset = left
      ..advance = ig.advance
      ..autoWidth = false; // keep the font's own bearings
    for (var y = 0; y < ig.h; y++) {
      for (var x = 0; x < ig.w; x++) {
        if (ig.at(x, y)) g.set(ig.left - left + x, asc - ig.top + y, h, 1);
      }
    }
    if (ig.unicodes.contains(0x48) && ig.h > 0) capH = ig.top;
    if (ig.unicodes.contains(0x78) && ig.h > 0) xH = ig.top;
    p.glyphs.add(g);
  }
  // unique names, then one index build (addGlyph re-indexes on every call)
  final seen = <String>{};
  for (final g in p.glyphs) {
    var n = g.name, i = 2;
    while (!seen.add(n)) {
      n = '${g.name}.${i++}';
    }
    g.name = n;
  }
  p.reindex();
  p.metrics
    ..capHeight = (capH ?? asc * 7 ~/ 10).clamp(1, asc)
    ..xHeight = (xH ?? asc ~/ 2).clamp(1, asc);
  final n = p.glyphForChar(0x6E) ?? p.glyphForChar(0x4E);
  if (n != null) p.metrics.defaultWidth = math.max(1, p.advanceOf(n));
  return p;
}

const bitmapFontExtensions = ['bdf', 'pcf', 'gz', 'fnt', 'fon', 'otb', 'ttf', 'otf'];

/// One project from the sizes in a file; the first size is the one to edit.
Project joinSizes(List<Project> sizes) {
  final heights = {sizes.first.metrics.height};
  for (final s in sizes.skip(1)) {
    if (heights.add(s.metrics.height)) sizes.first.strikes.add(s);
  }
  return sizes.first;
}

/// Open any supported font or project. Files that hold several pixel sizes return one
/// project per size, in file order.
List<Project> loadFontFile(String name, Uint8List data) {
  var b = data;
  if (b.length > 2 && b[0] == 0x1f && b[1] == 0x8b) b = Uint8List.fromList(gzip.decode(b));
  if (b.length < 4) throw const FormatException('The file is empty or cut short.');
  final fallback = name.split(RegExp(r'[/\\]')).last.split('.').first;
  final magic = ByteData.sublistView(b).getUint32(0);
  try {
    if (magic == 0x01666370) return [readPcf(b, fallback)];
    if (magic == 0x00010000 || magic == 0x4F54544F || magic == 0x74727565) return readSfntStrikes(b, fallback);
    if (b[0] == 0x4D && b[1] == 0x5A) return readFon(b, fallback);
    if (b[0] == 0 && (b[1] == 2 || b[1] == 3)) return [readFnt(b, fallback)];
  } on RangeError {
    throw const FormatException('The font file is damaged or cut short.');
  }
  final text = utf8.decode(b, allowMalformed: true);
  final head = text.trimLeft();
  if (head.startsWith('STARTFONT')) return [importBdf(text)];
  if (head.startsWith('{')) return [Project.fromJsonString(text)];
  if (head.startsWith('info ') || head.startsWith('<?xml') || head.startsWith('BMF')) {
    throw const FormatException('This is a BMFont file. Import its PNG as a sprite sheet instead.');
  }
  throw const FormatException('Not a font FontKnight can read.');
}

/// A copy of [p] drawn [height] pixels tall. Whole-number scales are exact; others pick the
/// nearest pixel, which is a starting point to clean up by hand. Kerning, ligatures and the
/// rest come along. With [blank] the glyphs are left empty.
Project resizedProject(Project p, int height, {bool blank = false}) {
  final out = p.clone()..strikes.clear();
  final oldH = p.metrics.height, r = height / oldH;
  final exact = height % oldH == 0;
  int s(int v) => (v * r).round();
  int cell(int v) => exact ? v * height ~/ oldH : ((v + 0.5) * r).floor();
  final m = out.metrics;
  m.height = height;
  m.baseline = s(p.metrics.baseline).clamp(1, height);
  m
    ..xHeight = s(m.xHeight).clamp(1, m.baseline)
    ..capHeight = s(m.capHeight).clamp(1, m.baseline)
    ..lineGap = s(m.lineGap)
    ..spacing = m.spacing == 0 ? 0 : math.max(1, s(m.spacing))
    ..defaultWidth = s(m.defaultWidth).clamp(1, 256);
  for (var i = 0; i < p.glyphs.length; i++) {
    final src = p.glyphs[i], g = out.glyphs[i];
    if (blank || !exact) g.components.clear();
    final from = blank || exact ? src.pixels : p.resolve(src).pixels;
    final w = s(src.width).clamp(1, 256);
    g
      ..width = w
      ..pixels = Uint8List(w * height)
      ..xOffset = s(src.xOffset);
    if (src.advance != null) g.advance = s(src.advance!);
    if (!blank) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < w; x++) {
          final sx = ((x + 0.5) / r).floor(), sy = ((y + 0.5) / r).floor();
          g.pixels[y * w + x] = sx < src.width && sy < oldH ? from[sy * src.width + sx] : 0;
        }
      }
    }
    for (final c in g.components) {
      c
        ..dx = s(c.dx)
        ..dy = s(c.dy);
    }
    for (final a in g.allAnchors) {
      a
        ..x = cell(a.x)
        ..y = cell(a.y);
    }
  }
  for (final k in out.kerning) {
    k.value = s(k.value);
  }
  out.kerning.removeWhere((k) => k.value == 0);
  return out;
}

/// Make strike [i] the size being edited; the current size takes its place in the list.
Project switchStrike(Project p, int i) {
  final next = p.strikes.removeAt(i);
  next.meta.fromJson(p.meta.toJson());
  next.strikes
    ..clear()
    ..addAll(p.strikes)
    ..add(p..strikes.clear());
  next.strikes.sort((a, b) => a.metrics.height.compareTo(b.metrics.height));
  return next;
}

/// The glyph of [strike] that corresponds to [g] of the main size.
Glyph? strikeGlyph(Project strike, Glyph g) {
  for (final cp in g.unicodes) {
    final m = strike.glyphForChar(cp);
    if (m != null) return m;
  }
  final n = strike.glyph(g.name);
  return n != null && (g.unicodes.isEmpty || n.unicodes.isEmpty) ? n : null;
}

// ---------------------------------------------------------------- sfnt bitmap strikes

/// EBLC + EBDT tables. [glyphs] is indexed by glyph id for each strike; null = no bitmap.
({Uint8List eblc, Uint8List ebdt}) buildStrikeTables(List<({Project project, List<InkGlyph?> glyphs})> strikes) {
  final ebdt = ByteWriter()..u32(0x00020000);
  final loc = ByteWriter()
    ..u32(0x00020000)
    ..u32(strikes.length);
  final arrays = <Uint8List>[];
  final sizes = <ByteWriter>[];
  for (final s in strikes) {
    final m = s.project.metrics;
    final gl = s.glyphs;
    if (m.height > 127) throw StateError('Embedded bitmaps can be at most 127 px tall (this size is ${m.height} px).');
    final first = gl.indexWhere((g) => g != null), last = gl.lastIndexWhere((g) => g != null);
    if (first < 0) throw StateError('The ${m.height} px size has no glyphs in common with the font.');
    // one index subtable, format 1 (32-bit offsets); equal offsets mean "no bitmap here"
    final arr = ByteWriter()
      ..u16(first)
      ..u16(last)
      ..u32(8)
      ..u16(1)
      ..u16(1) // image format 1: small metrics, byte-aligned rows
      ..u32(ebdt.length);
    final base = ebdt.length;
    var widthMax = 0, minOrigin = 127, minAdv = 127, maxBefore = -127, minAfter = 127;
    for (var i = first; i <= last; i++) {
      arr.u32(ebdt.length - base);
      final g = gl[i];
      if (g == null) continue;
      if (g.w > 255 || g.h > 255 || g.advance > 255 || g.left < -128 || g.left > 127) {
        throw StateError('Glyph ${g.name} is too large for an embedded bitmap.');
      }
      final blank = g.w == 0; // a 1x1 blank image: some readers reject empty ones
      ebdt
        ..u8(blank ? 1 : g.h)
        ..u8(blank ? 1 : g.w)
        ..i8(g.left)
        ..i8(blank ? 1 : g.top)
        ..u8(g.advance)
        ..bytes(blank ? const [0] : g.packed());
      widthMax = math.max(widthMax, g.advance);
      if (!blank) {
        minOrigin = math.min(minOrigin, g.left);
        minAdv = math.min(minAdv, g.advance - g.left - g.w);
        maxBefore = math.max(maxBefore, g.top);
        minAfter = math.min(minAfter, g.bottom);
      }
    }
    arr.u32(ebdt.length - base);
    arrays.add(arr.toBytes());
    final sz = ByteWriter();
    sz
      ..u32(arr.length)
      ..u32(1)
      ..u32(0);
    void line(int a, int d) {
      sz
        ..i8(a)
        ..i8(d)
        ..u8(widthMax)
        ..i8(m.slant > 0 ? m.slant : 1)
        ..i8(m.slant > 0 ? 1 : 0)
        ..i8(0)
        ..i8(minOrigin.clamp(-128, 127))
        ..i8(minAdv.clamp(-128, 127))
        ..i8(maxBefore)
        ..i8(minAfter)
        ..u16(0);
    }

    line(m.baseline, -m.descent);
    line(0, 0);
    sz
      ..u16(first)
      ..u16(last)
      ..u8(m.height)
      ..u8(m.height)
      ..u8(1)
      ..u8(1); // 1 bit per pixel, horizontal metrics
    sizes.add(sz);
  }
  var off = 8 + 48 * strikes.length;
  for (var i = 0; i < strikes.length; i++) {
    loc.u32(off);
    loc.bytes(sizes[i].toBytes());
    off += arrays[i].length;
  }
  for (final a in arrays) {
    loc.bytes(a);
  }
  return (eblc: Uint8List.fromList(loc.toBytes()), ebdt: Uint8List.fromList(ebdt.toBytes()));
}

Map<int, int> _readCmap(ByteData d, int at) {
  final n = d.getUint16(at + 2);
  int? best;
  var rank = -1;
  for (var i = 0; i < n; i++) {
    final r = at + 4 + i * 8;
    final pl = d.getUint16(r), enc = d.getUint16(r + 2), o = at + d.getUint32(r + 4);
    final fmt = d.getUint16(o);
    if (!const {0, 4, 6, 12}.contains(fmt)) continue;
    final k = fmt == 12
        ? 4
        : (pl == 3 && enc == 1) || pl == 0
        ? 3
        : pl == 3
        ? 2
        : 1;
    if (k > rank) {
      rank = k;
      best = o;
    }
  }
  final out = <int, int>{};
  if (best == null) return out;
  final o = best;
  switch (d.getUint16(o)) {
    case 0:
      for (var i = 0; i < 256; i++) {
        out[i] = d.getUint8(o + 6 + i);
      }
    case 6:
      final f = d.getUint16(o + 6), c = d.getUint16(o + 8);
      for (var i = 0; i < c; i++) {
        out[f + i] = d.getUint16(o + 10 + i * 2);
      }
    case 4:
      final sc = d.getUint16(o + 6) ~/ 2;
      for (var i = 0; i < sc; i++) {
        final end = d.getUint16(o + 14 + i * 2), start = d.getUint16(o + 16 + sc * 2 + i * 2);
        final delta = d.getUint16(o + 16 + sc * 4 + i * 2);
        final roAt = o + 16 + sc * 6 + i * 2, ro = d.getUint16(roAt);
        for (var c = start; c <= end && c != 0xffff; c++) {
          var g = ro == 0 ? c : d.getUint16(roAt + ro + (c - start) * 2);
          if (g != 0 || ro == 0) g = (g + delta) & 0xffff;
          if (g != 0) out[c] = g;
        }
      }
    case 12:
      final ng = d.getUint32(o + 12);
      for (var i = 0; i < ng; i++) {
        final r = o + 16 + i * 12;
        final a = d.getUint32(r), b = d.getUint32(r + 4), g = d.getUint32(r + 8);
        if (b > 0x10ffff) continue;
        for (var c = a; c <= b; c++) {
          out[c] = g + c - a;
        }
      }
  }
  out.removeWhere((_, g) => g == 0);
  return out;
}

String? _readFamily(ByteData d, int at) {
  final n = d.getUint16(at + 2), so = at + d.getUint16(at + 4);
  String? mac;
  for (var i = 0; i < n; i++) {
    final r = at + 6 + i * 12;
    if (d.getUint16(r + 6) != 1) continue;
    final len = d.getUint16(r + 8), o = so + d.getUint16(r + 10);
    if (d.getUint16(r) == 1) {
      mac = String.fromCharCodes([for (var k = 0; k < len; k++) d.getUint8(o + k)]);
    } else {
      return String.fromCharCodes([for (var k = 0; k + 1 < len; k += 2) d.getUint16(o + k)]);
    }
  }
  return mac;
}

/// Read every bitmap strike embedded in a .ttf / .otf / .otb.
List<Project> readSfntStrikes(Uint8List b, String fallback) {
  final d = ByteData.sublistView(b);
  final tab = <String, int>{};
  for (var i = 0; i < d.getUint16(4); i++) {
    final r = 12 + i * 16;
    if (d.getUint32(r + 12) > 0) tab[latin1.decode(b.sublist(r, r + 4))] = d.getUint32(r + 8);
  }
  final loc = tab['EBLC'] ?? tab['bloc'], dat = tab['EBDT'] ?? tab['bdat'];
  if (loc == null || dat == null) {
    throw const FormatException('This font has outlines only, no bitmaps. Use "Rasterize a TTF/OTF font" for it.');
  }
  final cps = <int, List<int>>{};
  if (tab['cmap'] != null) _readCmap(d, tab['cmap']!).forEach((c, g) => (cps[g] ??= []).add(c));
  final names = <int, String>{};
  final post = tab['post'];
  if (post != null && d.getUint32(post) == 0x00020000) {
    final n = d.getUint16(post + 32);
    final idx = [for (var i = 0; i < n; i++) d.getUint16(post + 34 + i * 2)];
    final count = idx.fold<int>(0, (a, v) => math.max(a, v - 257));
    var o = post + 34 + n * 2;
    final strs = <String>[];
    for (var i = 0; i < count; i++) {
      final l = d.getUint8(o);
      strs.add(latin1.decode(b.sublist(o + 1, o + 1 + l)));
      o += l + 1;
    }
    for (var i = 0; i < n; i++) {
      if (idx[i] >= 258) names[i] = strs[idx[i] - 258];
    }
  }
  final family = (tab['name'] == null ? null : _readFamily(d, tab['name']!)) ?? fallback;
  final out = <Project>[];
  for (var s = 0; s < d.getUint32(loc + 4); s++) {
    final r = loc + 8 + s * 48;
    final arr = loc + d.getUint32(r), nSub = d.getUint32(r + 8);
    final depth = d.getUint8(r + 46);
    if (!const {1, 2, 4, 8}.contains(depth)) continue;
    final glyphs = <InkGlyph>[];
    for (var k = 0; k < nSub; k++) {
      final first = d.getUint16(arr + k * 8), last = d.getUint16(arr + k * 8 + 2);
      final st = arr + d.getUint32(arr + k * 8 + 4);
      final idxFmt = d.getUint16(st), imgFmt = d.getUint16(st + 2), base = dat + d.getUint32(st + 4);
      final n = last - first + 1;
      // glyph id -> (data start, data end)
      final at = <(int, int, int)>[];
      switch (idxFmt) {
        case 1:
          for (var i = 0; i < n; i++) {
            at.add((first + i, d.getUint32(st + 8 + i * 4), d.getUint32(st + 12 + i * 4)));
          }
        case 3:
          for (var i = 0; i < n; i++) {
            at.add((first + i, d.getUint16(st + 8 + i * 2), d.getUint16(st + 10 + i * 2)));
          }
        case 2:
          final sz = d.getUint32(st + 8);
          for (var i = 0; i < n; i++) {
            at.add((first + i, i * sz, (i + 1) * sz));
          }
        case 4:
          for (var i = 0; i < d.getUint32(st + 8); i++) {
            at.add((d.getUint16(st + 12 + i * 4), d.getUint16(st + 14 + i * 4), d.getUint16(st + 18 + i * 4)));
          }
        case 5:
          final sz = d.getUint32(st + 8);
          for (var i = 0; i < d.getUint32(st + 20); i++) {
            at.add((d.getUint16(st + 24 + i * 2), i * sz, (i + 1) * sz));
          }
      }
      for (final (gid, a, e) in at) {
        if (e <= a) continue;
        var o = base + a;
        // shared metrics (index formats 2 and 5) come from the subtable, others precede the image
        final shared = imgFmt == 5;
        if (!const {1, 2, 5, 6, 7}.contains(imgFmt) || (shared && idxFmt != 2 && idxFmt != 5)) continue;
        final mo = shared ? st + 12 : o;
        final gh = d.getUint8(mo), gw = d.getUint8(mo + 1);
        final left = d.getInt8(mo + 2), top = d.getInt8(mo + 3), adv = d.getUint8(mo + 4);
        if (!shared) o += imgFmt <= 2 ? 5 : 8;
        final aligned = imgFmt == 1 || imgFmt == 6;
        final px = Uint8List(gw * gh);
        final stride = aligned ? (gw * depth + 7) ~/ 8 * 8 : gw * depth;
        for (var y = 0; y < gh; y++) {
          for (var x = 0; x < gw; x++) {
            final bit = y * stride + x * depth;
            final v = (d.getUint8(o + (bit >> 3)) >> (8 - depth - (bit & 7))) & ((1 << depth) - 1);
            if (v >= (1 << depth) / 2) px[y * gw + x] = 1;
          }
        }
        final u = cps[gid] ?? const <int>[];
        if (gid == 0 && u.isEmpty) continue; // .notdef is generated on export
        glyphs.add(trimInk(InkGlyph(names[gid] ?? 'glyph$gid', u, gw, gh, left, top, adv, px)));
      }
    }
    if (glyphs.isEmpty) continue;
    out.add(projectFromInk(family, d.getInt8(r + 16), d.getInt8(r + 17).abs(), glyphs));
  }
  if (out.isEmpty) throw const FormatException('The bitmaps in this font use a format FontKnight cannot read.');
  return out;
}

/// Drop blank border rows/columns so blank padding never affects metrics.
InkGlyph trimInk(InkGlyph g) {
  final b = bitmapBox(g.px, g.w, g.h);
  if (b == null) return InkGlyph(g.name, g.unicodes, 0, 0, 0, 0, g.advance, Uint8List(0));
  final w = b.x1 - b.x0 + 1, h = b.y1 - b.y0 + 1;
  return InkGlyph(
    g.name,
    g.unicodes,
    w,
    h,
    g.left + b.x0,
    g.top - b.y0,
    g.advance,
    Uint8List.fromList([
      for (var y = b.y0; y <= b.y1; y++)
        for (var x = b.x0; x <= b.x1; x++) g.px[y * g.w + x],
    ]),
  );
}

// ---------------------------------------------------------------- PCF

/// X11 properties shared by BDF and PCF: String or int values.
Map<String, Object> x11Properties(Project p, List<InkGlyph> glyphs) {
  final m = p.metrics, meta = p.meta;
  final adv = glyphs.where((g) => g.advance > 0).map((g) => g.advance).toList();
  final avg = adv.isEmpty ? 0 : (adv.reduce((a, b) => a + b) * 10 / adv.length).round();
  String field(String s) => s.replaceAll(RegExp(r'[^\x20-\x7e]|[-"*?,]'), ' ').trim();
  final foundry = field(meta.vendor).isEmpty ? 'FontKnight' : field(meta.vendor);
  final spacing = m.monospace || adv.toSet().length == 1 ? 'C' : 'P';
  final slant = meta.italic ? 'I' : 'R';
  // X11 calls the normal weight Medium
  final weight = meta.weight == 400 ? 'Medium' : weightNames[meta.weight] ?? 'Medium';
  final setw = meta.widthClass < 5 ? 'Condensed' : (meta.widthClass > 5 ? 'Expanded' : 'Normal');
  final q = p.glyphForChar(0xFFFD) != null ? 0xFFFD : (p.glyphForChar(0x3F) != null ? 0x3F : 0x20);
  return {
    'FONT': '-$foundry-${field(meta.family)}-$weight-$slant-$setw--${m.height}-${m.height * 10}-72-72-$spacing-$avg-ISO10646-1',
    'FOUNDRY': foundry,
    'FAMILY_NAME': meta.family,
    'WEIGHT_NAME': weight,
    'SLANT': slant,
    'SETWIDTH_NAME': setw,
    'ADD_STYLE_NAME': '',
    'PIXEL_SIZE': m.height,
    'POINT_SIZE': m.height * 10,
    'RESOLUTION_X': 72,
    'RESOLUTION_Y': 72,
    'SPACING': spacing,
    'AVERAGE_WIDTH': avg,
    'CHARSET_REGISTRY': 'ISO10646',
    'CHARSET_ENCODING': '1',
    'FONT_ASCENT': m.baseline,
    'FONT_DESCENT': m.descent,
    'X_HEIGHT': m.xHeight,
    'CAP_HEIGHT': m.capHeight,
    'DEFAULT_CHAR': q,
    if (meta.copyright.isNotEmpty) 'COPYRIGHT': meta.copyright,
  };
}

/// Glyphs in the order X11 formats want them: encoded ones by code point, then the rest.
List<(int, InkGlyph)> x11Glyphs(Project p) {
  final out = <(int, InkGlyph)>[];
  final loose = <(int, InkGlyph)>[];
  final seen = <int>{};
  for (final g in p.glyphs) {
    final ink = InkGlyph.of(p, g);
    if (g.unicodes.isEmpty) loose.add((-1, ink));
    for (final cp in g.unicodes) {
      if (seen.add(cp)) out.add((cp, ink));
    }
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [...out, ...loose];
}

Uint8List buildPcf(Project p) {
  final m = p.metrics;
  final glyphs = x11Glyphs(p).where((e) => e.$1 <= 0xffff).toList();
  if (glyphs.isEmpty) throw StateError('The font has no glyphs.');
  const fmt = 0x0000000E; // big-endian bytes and bits, rows padded to 4 bytes
  ByteWriter table([int f = fmt]) => ByteWriter()..bytes([f & 0xff, f >> 8 & 0xff, 0, 0]);
  void metric(ByteWriter w, int l, int r, int adv, int a, int d) {
    for (final v in [l, r, adv, a, d, 0]) {
      w.i16(v);
    }
  }

  final tables = <(int, Uint8List)>[];
  // properties
  final props = x11Properties(p, [for (final e in glyphs) e.$2]);
  final strs = ByteWriter();
  int str(String s) {
    final at = strs.length;
    strs
      ..bytes(utf8.encode(s))
      ..u8(0);
    return at;
  }

  final pr = table()..u32(props.length);
  for (final e in props.entries) {
    pr.u32(str(e.key));
    final v = e.value;
    pr.u8(v is String ? 1 : 0);
    pr.u32(v is String ? str(v) : v as int);
  }
  while (pr.length % 4 != 0) {
    pr.u8(0);
  }
  pr
    ..u32(strs.length)
    ..bytes(strs.toBytes());
  tables.add((1, pr.toBytes()));

  // accelerators
  final ig = [for (final e in glyphs) e.$2];
  int lo(int Function(InkGlyph) f) => ig.map(f).reduce(math.min);
  int hi(int Function(InkGlyph) f) => ig.map(f).reduce(math.max);
  int right(InkGlyph g) => g.left + g.w;
  final sameWidth = lo((g) => g.advance) == hi((g) => g.advance);
  final overlap = hi((g) => right(g) - g.advance);
  final inside = ig.every((g) => g.left >= 0 && right(g) <= g.advance && g.top <= m.baseline && -g.bottom <= m.descent);
  final ac = table()
    ..u8(overlap <= lo((g) => g.left) ? 1 : 0)
    ..u8(0)
    ..u8(0)
    ..u8(sameWidth ? 1 : 0)
    ..u8(inside ? 1 : 0)
    ..u8(0)
    ..u8(0)
    ..u8(0)
    ..u32(m.baseline)
    ..u32(m.descent)
    ..i32(overlap);
  metric(ac, lo((g) => g.left), lo(right), lo((g) => g.advance), lo((g) => g.top), lo((g) => -g.bottom));
  metric(ac, hi((g) => g.left), hi(right), hi((g) => g.advance), hi((g) => g.top), hi((g) => -g.bottom));
  tables.add((2, ac.toBytes()));

  final me = table()..u32(ig.length);
  for (final g in ig) {
    metric(me, g.left, right(g), g.advance, g.top, -g.bottom);
  }
  tables.add((4, me.toBytes()));

  final bm = table()..u32(ig.length);
  final bits = ByteWriter();
  for (final g in ig) {
    bm.u32(bits.length);
    bits.bytes(g.packed(4));
  }
  for (final pad in [1, 2, 4, 8]) {
    bm.u32(ig.fold<int>(0, (a, g) => a + ((g.w + 7) ~/ 8 + pad - 1) ~/ pad * pad * g.h));
  }
  bm.bytes(bits.toBytes());
  tables.add((8, bm.toBytes()));

  // encodings: a rectangle of (high byte, low byte)
  final enc = <int, int>{
    for (var i = 0; i < glyphs.length; i++)
      if (glyphs[i].$1 >= 0) glyphs[i].$1: i,
  };
  if (enc.isEmpty) throw StateError('PCF needs at least one glyph with a Unicode value.');
  final lows = enc.keys.map((c) => c & 0xff), highs = enc.keys.map((c) => c >> 8);
  final l0 = lows.reduce(math.min), l1 = lows.reduce(math.max), h0 = highs.reduce(math.min), h1 = highs.reduce(math.max);
  final en = table()
    ..u16(l0)
    ..u16(l1)
    ..u16(h0)
    ..u16(h1)
    ..u16(props['DEFAULT_CHAR'] as int);
  for (var h = h0; h <= h1; h++) {
    for (var l = l0; l <= l1; l++) {
      en.u16(enc[h << 8 | l] ?? 0xffff);
    }
  }
  tables.add((32, en.toBytes()));

  final sw = table()..u32(ig.length);
  for (final g in ig) {
    sw.u32((g.advance * 1000 / m.height).round());
  }
  tables.add((64, sw.toBytes()));

  final nm = table()..u32(ig.length);
  final ns = ByteWriter();
  for (final g in ig) {
    nm.u32(ns.length);
    ns
      ..bytes(utf8.encode(g.name))
      ..u8(0);
  }
  nm
    ..u32(ns.length)
    ..bytes(ns.toBytes());
  tables.add((128, nm.toBytes()));
  tables.add((256, ac.toBytes()));

  final toc = BytesBuilder();
  void le(int v) => toc.add([v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff, v >> 24 & 0xff]);
  toc.add([1, 0x66, 0x63, 0x70]);
  le(tables.length);
  var off = 8 + 16 * tables.length;
  for (final (type, data) in tables) {
    le(type);
    le(fmt);
    le(data.length);
    le(off);
    off += (data.length + 3) & ~3;
  }
  for (final (_, data) in tables) {
    toc.add(data);
    toc.add(Uint8List(-data.length & 3));
  }
  return toc.toBytes();
}

Project readPcf(Uint8List b, String fallback) {
  final d = ByteData.sublistView(b);
  final toc = <int, int>{};
  for (var i = 0; i < d.getUint32(4, Endian.little); i++) {
    final r = 8 + i * 16;
    toc[d.getUint32(r, Endian.little)] = d.getUint32(r + 12, Endian.little);
  }
  for (final need in [4, 8, 32]) {
    if (toc[need] == null) throw const FormatException('This PCF file is missing a required table.');
  }
  (int, int, Endian) open(int type) {
    final o = toc[type]!;
    final f = d.getUint32(o, Endian.little);
    return (o + 4, f, f & 4 != 0 ? Endian.big : Endian.little);
  }

  String cstr(int o) {
    var e = o;
    while (b[e] != 0) {
      e++;
    }
    return utf8.decode(b.sublist(o, e), allowMalformed: true);
  }

  final props = <String, Object>{};
  if (toc[1] != null) {
    final (o, _, en) = open(1);
    final n = d.getUint32(o, en);
    final strs = o + 4 + ((n * 9 + 3) & ~3) + 4;
    for (var i = 0; i < n; i++) {
      final r = o + 4 + i * 9;
      final v = d.getInt32(r + 5, en);
      props[cstr(strs + d.getUint32(r, en))] = d.getUint8(r + 4) != 0 ? cstr(strs + v) : v;
    }
  }

  // metrics: (left, right, advance, ascent, descent)
  final (mo, mf, me) = open(4);
  final mets = <(int, int, int, int, int)>[];
  if (mf & 0x100 != 0) {
    for (var i = 0; i < d.getUint16(mo, me); i++) {
      int v(int k) => d.getUint8(mo + 2 + i * 5 + k) - 0x80;
      mets.add((v(0), v(1), v(2), v(3), v(4)));
    }
  } else {
    for (var i = 0; i < d.getUint32(mo, me); i++) {
      int v(int k) => d.getInt16(mo + 4 + i * 12 + k * 2, me);
      mets.add((v(0), v(1), v(2), v(3), v(4)));
    }
  }

  final (bo, bf, be) = open(8);
  final n = d.getUint32(bo, be);
  final pad = 1 << (bf & 3), unit = 1 << (bf >> 4 & 3);
  final msbBit = bf & 8 != 0, msbByte = bf & 4 != 0;
  final data = bo + 4 + n * 4 + 16;

  List<int>? nameAt;
  if (toc[128] != null) {
    final (no, _, ne) = open(128);
    final c = d.getUint32(no, ne);
    nameAt = [for (var i = 0; i < c; i++) no + 8 + c * 4 + d.getUint32(no + 4 + i * 4, ne)];
  }

  final (eo, _, ee) = open(32);
  final l0 = d.getUint16(eo, ee), l1 = d.getUint16(eo + 2, ee), h0 = d.getUint16(eo + 4, ee), h1 = d.getUint16(eo + 6, ee);
  final page = x11CodePage(props);
  final cps = <int, List<int>>{};
  var k = eo + 10;
  for (var h = h0; h <= h1; h++) {
    for (var l = l0; l <= l1; l++, k += 2) {
      final g = d.getUint16(k, ee);
      final cp = decodeCodePage(page, h << 8 | l);
      if (g != 0xffff && (page == null || cp != 0)) (cps[g] ??= []).add(cp);
    }
  }

  final glyphs = <InkGlyph>[];
  for (var i = 0; i < math.min(n, mets.length); i++) {
    final (l, r, adv, a, de) = mets[i];
    final w = math.max(0, r - l), h = math.max(0, a + de);
    final stride = ((w + 7) ~/ 8 + pad - 1) ~/ pad * pad;
    final o = data + d.getUint32(bo + 4 + i * 4, be);
    final px = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var by = x >> 3;
        // bytes inside a scan unit are swapped when byte and bit order differ
        if (msbBit != msbByte && unit > 1) by = (by & ~(unit - 1)) + (unit - 1 - (by & (unit - 1)));
        final v = d.getUint8(o + y * stride + by);
        if (v & (msbBit ? 0x80 >> (x & 7) : 1 << (x & 7)) != 0) px[y * w + x] = 1;
      }
    }
    glyphs.add(trimInk(InkGlyph(nameAt == null ? 'glyph$i' : cstr(nameAt[i]), cps[i] ?? const [], w, h, l, a, adv, px)));
  }

  var asc = props['FONT_ASCENT'], desc = props['FONT_DESCENT'];
  final acc = toc.containsKey(256) ? 256 : 2;
  if (toc[acc] != null) {
    final (o, _, e) = open(acc);
    asc = d.getInt32(o + 8, e);
    desc = d.getInt32(o + 12, e);
  }
  final p = projectFromInk('${props['FAMILY_NAME'] ?? fallback}', asc is int ? asc : 1, desc is int ? desc : 0, glyphs);
  applyX11Properties(p, props);
  return p;
}

/// The code page a BDF/PCF font uses, or null if its codes are Unicode, Latin-1 or its own.
String? x11CodePage(Map<String, Object> props) => x11CodePages['${props['CHARSET_REGISTRY']}-${props['CHARSET_ENCODING']}'.toUpperCase()];

/// Copy what X11 properties say about the design into the project.
void applyX11Properties(Project p, Map<String, Object> props) {
  final weight = '${props['WEIGHT_NAME'] ?? ''}'.toLowerCase().replaceAll(RegExp('[ -]'), '');
  for (final e in weightNames.entries) {
    if (e.value.toLowerCase().replaceAll(' ', '') == weight) p.meta.weight = e.key;
  }
  if (p.meta.weight == 500 || weight == 'medium') p.meta.weight = 400; // X11 "Medium" is the normal weight
  p.meta.italic = const {'I', 'O'}.contains('${props['SLANT']}'.toUpperCase());
  p.meta.style = [if (p.meta.weight >= 700) 'Bold', if (p.meta.italic) 'Italic'].join(' ');
  if (p.meta.style.isEmpty) p.meta.style = 'Regular';
  if (props['COPYRIGHT'] is String) p.meta.copyright = props['COPYRIGHT'] as String;
}

// ---------------------------------------------------------------- Windows FNT / FON

enum FonCharset {
  windows1252('Windows Western (CP1252)', 0),
  dos437('DOS / OEM (CP437)', 255);

  final String label;
  final int id;
  const FonCharset(this.label, this.id);

  int unicodeOf(int byte) => switch (this) {
    windows1252 => byte >= 0x80 && byte < 0xA0 ? _cp1252[byte - 0x80] : byte,
    dos437 =>
      byte < 0x20
          ? _cp437low.codeUnitAt(byte)
          : byte == 0x7F
          ? 0x2302
          : byte < 0x80
          ? byte
          : _cp437high.codeUnitAt(byte - 0x80),
  };
}

const _cp1252 = [
  0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F, //
  0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
];
const _cp437low = '\u0000☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼';
const _cp437high =
    'ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u00A0';

/// Little-endian writer for the DOS/Windows structures.
class _Le {
  final _b = BytesBuilder();
  int get length => _b.length;
  void u8(int v) => _b.addByte(v & 0xff);
  void u16(int v) => _b.add([v & 0xff, v >> 8 & 0xff]);
  void u32(int v) => _b.add([v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff, v >> 24 & 0xff]);
  void bytes(List<int> v) => _b.add(v);
  void padTo(int n) => _b.add(Uint8List(math.max(0, n - _b.length)));
  Uint8List done() => _b.toBytes();
}

List<int> _ansi(String s, int max) => [for (final r in s.runes.take(max)) r < 256 ? r : 0x3F];

/// A raw Windows bitmap font resource (.fnt). FNT has no side bearings, so ink outside the
/// advance is clipped; [warnings] says which characters that affected.
Uint8List buildFnt(Project p, {FonCharset charset = FonCharset.windows1252, List<String>? warnings}) {
  final m = p.metrics;
  final cells = <int, InkGlyph>{};
  for (var c = 0; c < 256; c++) {
    final u = charset.unicodeOf(c);
    final g = u == 0 || (charset == FonCharset.windows1252 && c < 0x20) ? null : p.glyphForChar(u);
    if (g != null) cells[c] = InkGlyph.of(p, g);
  }
  if (cells.isEmpty) throw StateError('None of the glyphs belong to ${charset.label}.');
  final first = cells.keys.reduce(math.min), last = cells.keys.reduce(math.max);
  final fallback = cells[0x3F] ?? cells[0x20] ?? cells.values.first;
  final clipped = <String>[];
  final widths = <int>[], images = <Uint8List>[];
  for (var c = first; c <= last; c++) {
    final g = cells[c] ?? fallback;
    if (cells[c] != null && (g.left < 0 || g.left + g.w > g.advance)) clipped.add(String.fromCharCode(charset.unicodeOf(c)));
    final cols = (g.advance + 7) ~/ 8;
    final img = Uint8List(cols * m.height); // stored one 8-pixel-wide column at a time
    for (var y = 0; y < g.h; y++) {
      final row = m.baseline - g.top + y;
      for (var x = 0; x < g.w; x++) {
        final cx = g.left + x;
        if (g.at(x, y) && cx >= 0 && cx < g.advance && row >= 0 && row < m.height) img[(cx >> 3) * m.height + row] |= 0x80 >> (cx & 7);
      }
    }
    widths.add(g.advance);
    images.add(img);
  }
  if (clipped.isNotEmpty)
    warnings?.add('Windows bitmap fonts have no side bearings: ink outside the advance was cut from ${clipped.join(' ')}');
  // sentinel entry: a blank, absolute-space glyph as Windows expects
  widths.add(8);
  images.add(Uint8List(m.height));

  final total = images.fold<int>(0, (a, i) => a + i.length);
  final v3 = 118 + widths.length * 4 + total > 0xffff;
  final hdr = v3 ? 148 : 118;
  final bitsAt = hdr + widths.length * (v3 ? 6 : 4);
  final faceAt = bitsAt + total;
  final face = _ansi(p.meta.family, 31);
  final real = widths.sublist(0, widths.length - 1);
  final fixed = real.toSet().length == 1;
  final h = _Le()
    ..u16(v3 ? 0x300 : 0x200)
    ..u32(faceAt + face.length + 1)
    ..bytes(_ansi(p.meta.copyright, 59))
    ..padTo(66)
    ..u16(0) // raster font
    ..u16((m.height * 72 / 96).round())
    ..u16(96)
    ..u16(96)
    ..u16(m.baseline)
    ..u16(0)
    ..u16(m.lineGap)
    ..u8(p.meta.italic ? 1 : 0)
    ..u8(0)
    ..u8(0)
    ..u16(p.meta.weight)
    ..u8(charset.id)
    ..u16(fixed ? real.first : 0)
    ..u16(m.height)
    ..u8(fixed ? 0x30 : 0x21) // FF_MODERN fixed / FF_SWISS variable pitch
    ..u16((real.reduce((a, b) => a + b) / real.length).round())
    ..u16(real.reduce(math.max))
    ..u8(first)
    ..u8(last)
    ..u8((cells[0x3F] != null ? 0x3F : first) - first)
    ..u8((cells[0x20] != null ? 0x20 : first) - first)
    ..u16((total ~/ m.height + 1) & ~1)
    ..u32(0)
    ..u32(faceAt)
    ..u32(0)
    ..u32(bitsAt)
    ..u8(0);
  if (v3) {
    h.u32(fixed ? 1 : 2); // DFF_FIXED / DFF_PROPORTIONAL
    h.padTo(148);
  }
  var off = bitsAt;
  for (var i = 0; i < widths.length; i++) {
    h.u16(widths[i]);
    v3 ? h.u32(off) : h.u16(off);
    off += images[i].length;
  }
  images.forEach(h.bytes);
  h
    ..bytes(face)
    ..u8(0);
  return h.done();
}

/// A Windows .fon file (16-bit NE resource library) holding one or more pixel sizes.
Uint8List buildFon(List<Project> sizes, {FonCharset charset = FonCharset.windows1252, List<String>? warnings}) {
  final fnts = [for (final p in sizes) buildFnt(p, charset: charset, warnings: warnings)];
  const shift = 4, align = 1 << shift;
  int up(int v) => (v + align - 1) & ~(align - 1);
  final face = _ansi(sizes.first.meta.family, 31);

  final dir = _Le()..u16(fnts.length);
  for (var i = 0; i < fnts.length; i++) {
    dir
      ..u16(i + 1)
      ..bytes(fnts[i].sublist(0, 113))
      ..u8(0)
      ..bytes(face)
      ..u8(0);
  }
  final fontDir = dir.done();

  // DOS stub: prints a message and exits
  final msg = latin1.encode('This is a Windows font file.\r\n\$');
  final code = [0xBA, 0x0E, 0x00, 0x0E, 0x1F, 0xB4, 0x09, 0xCD, 0x21, 0xB8, 0x01, 0x4C, 0xCD, 0x21, ...msg];
  final stubLen = up(0x40 + code.length);
  final mz = _Le()
    ..bytes([0x4D, 0x5A])
    ..u16(stubLen % 512)
    ..u16((stubLen + 511) ~/ 512)
    ..u16(0)
    ..u16(4)
    ..u16(0)
    ..u16(0xffff)
    ..u16(0)
    ..u16(0xB8)
    ..u16(0)
    ..u16(0)
    ..u16(0)
    ..u16(0x40)
    ..padTo(0x3C)
    ..u32(stubLen)
    ..bytes(code)
    ..padTo(stubLen);

  final module = _ansi(sizes.first.meta.family.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '').padRight(1, 'F'), 8);
  final resident = [module.length, ...module, 0, 0, 0];
  final desc = _ansi('FONTRES 100,96,96 : ${sizes.first.meta.family} ${sizes.map((p) => p.metrics.height).join(',')}', 250);
  final nonResident = [desc.length, ...desc, 0, 0, 0];

  // resource table size: shift + FONTDIR block + FONT block + end + name + end
  final resSize = 2 + (8 + 12) + (8 + 12 * fnts.length) + 2 + 8 + 1;
  final resAt = 64, residentAt = resAt + resSize, importAt = residentAt + resident.length, entryAt = importAt + 1;
  final nonResAt = entryAt + 2;
  var data = up(stubLen + nonResAt + nonResident.length);

  final res = _Le()..u16(shift);
  void block(int type, List<Uint8List> items, int flags, int Function(int) id) {
    res
      ..u16(type)
      ..u16(items.length)
      ..u32(0);
    for (var i = 0; i < items.length; i++) {
      res
        ..u16(data >> shift)
        ..u16(up(items[i].length) >> shift)
        ..u16(flags)
        ..u16(id(i))
        ..u32(0);
      data += up(items[i].length);
      if (data >> shift > 0xffff) throw StateError('The font is too large for a .fon file.');
    }
  }

  block(0x8007, [fontDir], 0x0C50, (_) => resSize - 9);
  block(0x8008, fnts, 0x1C30, (i) => 0x8001 + i);
  res
    ..u16(0)
    ..u8(7)
    ..bytes(latin1.encode('FONTDIR'))
    ..u8(0);

  final ne = _Le()
    ..bytes([0x4E, 0x45, 5, 10])
    ..u16(entryAt)
    ..u16(2)
    ..u32(0)
    ..u16(0x8308) // library, self-loading data none
    ..u16(0)
    ..u16(0)
    ..u16(0)
    ..u32(0)
    ..u32(0)
    ..u16(0)
    ..u16(0)
    ..u16(nonResident.length)
    ..u16(resAt)
    ..u16(resAt)
    ..u16(residentAt)
    ..u16(importAt)
    ..u16(importAt)
    ..u32(stubLen + nonResAt)
    ..u16(0)
    ..u16(shift)
    ..u16(0)
    ..u8(2) // Windows
    ..u8(8)
    ..u16(0)
    ..u16(0)
    ..u16(0)
    ..u16(0x300)
    ..bytes(res.done())
    ..bytes(resident)
    ..u8(0)
    ..u16(0)
    ..bytes(nonResident);

  final out = _Le()
    ..bytes(mz.done())
    ..bytes(ne.done());
  out.padTo(up(out.length));
  for (final item in [fontDir, ...fnts]) {
    out.bytes(item);
    out.padTo(up(out.length));
  }
  return out.done();
}

Project readFnt(Uint8List b, String fallback) {
  final d = ByteData.sublistView(b);
  int u16(int o) => d.getUint16(o, Endian.little);
  int u32(int o) => d.getUint32(o, Endian.little);
  final v3 = u16(0) == 0x300;
  if (u16(66) & 1 != 0) throw const FormatException('This is a Windows vector font, not a bitmap font.');
  final h = u16(88), first = b[95], last = b[96], ascent = u16(74);
  final cs = b[85] == 255 ? FonCharset.dos437 : FonCharset.windows1252;
  final page = windowsCodePages[b[85]];
  final glyphs = <InkGlyph>[];
  final defaultChar = first + b[97];
  Uint8List? missing;
  final raw = <(int, int, Uint8List)>[];
  for (var c = first; c <= last; c++) {
    final r = (v3 ? 148 : 118) + (c - first) * (v3 ? 6 : 4);
    final w = u16(r), o = v3 ? u32(r + 2) : u16(r + 2);
    final px = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (b[o + (x >> 3) * h + y] & (0x80 >> (x & 7)) != 0) px[y * w + x] = 1;
      }
    }
    if (c == defaultChar) missing = px;
    raw.add((c, w, px));
  }
  bool same(Uint8List a, Uint8List? o) {
    if (o == null || a.length != o.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != o[i]) return false;
    }
    return true;
  }

  for (final (c, w, px) in raw) {
    final u = page == null ? cs.unicodeOf(c) : decodeCodePage(page, c);
    // codes without a character of their own repeat the default glyph: leave them out
    if (u == 0 || (c != defaultChar && same(px, missing) && px.any((v) => v != 0))) continue;
    glyphs.add(trimInk(InkGlyph('char$c', [u], w, h, 0, ascent, w, px)));
  }
  final fo = u32(105);
  var family = '';
  for (var i = fo; fo > 0 && i < b.length && b[i] != 0; i++) {
    family += String.fromCharCode(b[i]);
  }
  final p = projectFromInk(family.isEmpty ? fallback : family, ascent, h - ascent, glyphs);
  p.meta
    ..weight = u16(83).clamp(100, 900) ~/ 100 * 100
    ..italic = b[80] != 0
    ..copyright = latin1.decode(b.sublist(6, 66)).split('\u0000').first.trim();
  p.meta.style = [if (p.meta.weight >= 700) 'Bold', if (p.meta.italic) 'Italic'].join(' ');
  if (p.meta.style.isEmpty) p.meta.style = 'Regular';
  p.metrics.lineGap = u16(78).clamp(0, 64);
  return p;
}

List<Project> readFon(Uint8List b, String fallback) {
  final d = ByteData.sublistView(b);
  int u16(int o) => d.getUint16(o, Endian.little);
  final ne = d.getUint32(0x3C, Endian.little);
  if (b[ne] != 0x4E || b[ne + 1] != 0x45) throw const FormatException('Only classic 16-bit .fon files are supported.');
  var r = ne + u16(ne + 0x24);
  final shift = u16(r);
  r += 2;
  final out = <Project>[];
  while (u16(r) != 0) {
    final type = u16(r), n = u16(r + 2);
    r += 8;
    for (var i = 0; i < n; i++, r += 12) {
      if (type != 0x8008) continue;
      final o = u16(r) << shift;
      out.add(readFnt(Uint8List.sublistView(b, o, math.min(b.length, o + (u16(r + 2) << shift))), fallback));
    }
  }
  if (out.isEmpty) throw const FormatException('No bitmap fonts in this .fon file.');
  return out;
}
