// Raster exports: BMFont (.fnt text/XML/JSON + PNG atlas), BDF, fixed-grid sprite sheets, PNG encoder.
import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'model.dart';

// ---------------- PNG ----------------
final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data, [int crc = 0xffffffff]) {
  for (final b in data) {
    crc = _crcTable[(crc ^ b) & 0xff] ^ (crc >> 8);
  }
  return crc;
}

/// Encode RGBA8 pixels as a PNG.
Uint8List encodePng(int width, int height, Uint8List rgba) {
  final raw = Uint8List(height * (width * 4 + 1));
  for (var y = 0; y < height; y++) {
    raw[y * (width * 4 + 1)] = 0;
    raw.setRange(y * (width * 4 + 1) + 1, (y + 1) * (width * 4 + 1), rgba, y * width * 4);
  }
  final out = BytesBuilder();
  out.add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    out.add(len.buffer.asUint8List());
    final td = [...ascii.encode(type), ...data];
    out.add(td);
    final crc = ByteData(4)..setUint32(0, _crc32(td) ^ 0xffffffff);
    out.add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', ZLibEncoder(level: 9).convert(raw));
  chunk('IEND', []);
  return out.toBytes();
}

/// Paint a glyph's pixels into an RGBA buffer.
void _blit(Project p, BitmapView bv, Uint8List rgba, int stride, int dstX, int dstY, int sx0, int sy0, int sw, int sh, int scale, int ink) {
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      final v = bv.get(sx0 + x, sy0 + y);
      if (v == 0) continue;
      final c = p.colorOf(v, ink);
      for (var yy = 0; yy < scale; yy++) {
        for (var xx = 0; xx < scale; xx++) {
          final i = ((dstY + y * scale + yy) * stride + dstX + x * scale + xx) * 4;
          rgba[i] = (c >> 16) & 0xff;
          rgba[i + 1] = (c >> 8) & 0xff;
          rgba[i + 2] = c & 0xff;
          rgba[i + 3] = (c >> 24) & 0xff;
        }
      }
    }
  }
}

// ---------------- BMFont ----------------
enum BmFormat { text, xml, json }

class BmFontOptions {
  int scale;
  int padding;
  int maxWidth;
  BmFormat format;
  int inkColor; // ARGB used for palette index 1 (white lets engines tint the text)
  BmFontOptions({this.scale = 1, this.padding = 1, this.maxWidth = 1024, this.format = BmFormat.text, this.inkColor = 0xffffffff});
}

class ExportBundle {
  final Map<String, Uint8List> files;
  final List<String> notes;
  ExportBundle(this.files, [this.notes = const []]);
}

String _fileBase(Project p) {
  final s = p.meta.family.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  return s.isEmpty ? 'font' : s;
}

ExportBundle buildBmFont(Project p, BmFontOptions o) {
  final m = p.metrics;
  final s = o.scale.clamp(1, 16);
  final pad = o.padding;
  final chars = <Map<String, int>>[];
  final items = <(Glyph, BitmapView, Box?)>[];
  for (final g in p.glyphs) {
    if (g.unicodes.isEmpty) continue;
    final bv = p.resolve(g);
    items.add((g, bv, bitmapBox(bv.pixels, bv.width, bv.height)));
  }
  // shelf pack, tallest first
  final order = List.generate(items.length, (i) => i)
    ..sort((a, b) {
      final ha = items[a].$3 == null ? 0 : items[a].$3!.y1 - items[a].$3!.y0;
      final hb = items[b].$3 == null ? 0 : items[b].$3!.y1 - items[b].$3!.y0;
      return hb.compareTo(ha);
    });
  var texW = 64;
  int packH(int w) {
    var x = pad, y = pad, rowH = 0;
    for (final i in order) {
      final b = items[i].$3;
      if (b == null) continue;
      final gw = (b.x1 - b.x0 + 1) * s, gh = (b.y1 - b.y0 + 1) * s;
      if (x + gw + pad > w) {
        x = pad;
        y += rowH + pad;
        rowH = 0;
      }
      x += gw + pad;
      if (gh > rowH) rowH = gh;
    }
    return y + rowH + pad;
  }

  while (texW < o.maxWidth && packH(texW) > texW) {
    texW *= 2;
  }
  var texH = 1;
  final need = packH(texW);
  while (texH < need) {
    texH *= 2;
  }
  final rgba = Uint8List(texW * texH * 4);
  var x = pad, y = pad, rowH = 0;
  final placed = <int, (int, int)>{};
  for (final i in order) {
    final b = items[i].$3;
    if (b == null) continue;
    final gw = (b.x1 - b.x0 + 1) * s, gh = (b.y1 - b.y0 + 1) * s;
    if (x + gw + pad > texW) {
      x = pad;
      y += rowH + pad;
      rowH = 0;
    }
    placed[i] = (x, y);
    _blit(p, items[i].$2, rgba, texW, x, y, b.x0, b.y0, b.x1 - b.x0 + 1, b.y1 - b.y0 + 1, s, o.inkColor);
    x += gw + pad;
    if (gh > rowH) rowH = gh;
  }
  for (var i = 0; i < items.length; i++) {
    final (g, bv, b) = items[i];
    final pos = placed[i];
    for (final cp in g.unicodes) {
      chars.add({
        'id': cp,
        'x': pos?.$1 ?? 0,
        'y': pos?.$2 ?? 0,
        'width': b == null ? 0 : (b.x1 - b.x0 + 1) * s,
        'height': b == null ? 0 : (b.y1 - b.y0 + 1) * s,
        'xoffset': b == null ? 0 : (b.x0 + bv.xOffset) * s,
        'yoffset': b == null ? 0 : b.y0 * s,
        'xadvance': p.advanceOf(g) * s,
        'page': 0,
        'chnl': 15,
      });
    }
  }
  final kerns = <Map<String, int>>[];
  for (final k in p.expandKerning()) {
    final l = p.glyph(k.left), r = p.glyph(k.right);
    if (l == null || r == null || l.unicodes.isEmpty || r.unicodes.isEmpty) continue;
    kerns.add({'first': l.unicodes.first, 'second': r.unicodes.first, 'amount': k.value * s});
  }
  final base = _fileBase(p);
  final png = '${base}_0.png';
  final face = p.meta.family.replaceAll('"', "'");
  final info = {'face': face, 'size': m.height * s, 'bold': 0, 'italic': 0, 'unicode': 1, 'stretchH': 100, 'smooth': 0, 'aa': 1};
  final common = {
    'lineHeight': (m.height + m.lineGap) * s,
    'base': m.baseline * s,
    'scaleW': texW,
    'scaleH': texH,
    'pages': 1,
    'packed': 0,
  };
  String fnt;
  String ext = 'fnt';
  switch (o.format) {
    case BmFormat.text:
      final sb = StringBuffer();
      sb.writeln(
        'info face="$face" size=${m.height * s} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=1 padding=0,0,0,0 spacing=$pad,$pad outline=0',
      );
      sb.writeln(
        'common lineHeight=${common['lineHeight']} base=${common['base']} scaleW=$texW scaleH=$texH pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4',
      );
      sb.writeln('page id=0 file="$png"');
      sb.writeln('chars count=${chars.length}');
      for (final c in chars) {
        sb.writeln(
          'char id=${c['id']} x=${c['x']} y=${c['y']} width=${c['width']} height=${c['height']} xoffset=${c['xoffset']} yoffset=${c['yoffset']} xadvance=${c['xadvance']} page=0 chnl=15',
        );
      }
      sb.writeln('kernings count=${kerns.length}');
      for (final k in kerns) {
        sb.writeln('kerning first=${k['first']} second=${k['second']} amount=${k['amount']}');
      }
      fnt = sb.toString();
    case BmFormat.xml:
      final sb = StringBuffer('<?xml version="1.0"?>\n<font>\n');
      sb.writeln(
        '  <info face="${_xml(face)}" size="${m.height * s}" bold="0" italic="0" charset="" unicode="1" stretchH="100" smooth="0" aa="1" padding="0,0,0,0" spacing="$pad,$pad"/>',
      );
      sb.writeln(
        '  <common lineHeight="${common['lineHeight']}" base="${common['base']}" scaleW="$texW" scaleH="$texH" pages="1" packed="0"/>',
      );
      sb.writeln('  <pages>\n    <page id="0" file="$png"/>\n  </pages>');
      sb.writeln('  <chars count="${chars.length}">');
      for (final c in chars) {
        sb.writeln('    <char ${c.entries.map((e) => '${e.key}="${e.value}"').join(' ')}/>');
      }
      sb.writeln('  </chars>\n  <kernings count="${kerns.length}">');
      for (final k in kerns) {
        sb.writeln('    <kerning first="${k['first']}" second="${k['second']}" amount="${k['amount']}"/>');
      }
      sb.writeln('  </kernings>\n</font>');
      fnt = sb.toString();
      ext = 'xml.fnt';
    case BmFormat.json:
      fnt = const JsonEncoder.withIndent('  ').convert({
        'pages': [png],
        'chars': chars,
        'info': info,
        'common': common,
        'kernings': kerns,
      });
      ext = 'json';
  }
  final notes = <String>[];
  if (p.ligatures.isNotEmpty) notes.add('BMFont cannot store ligatures; use the TTF/OTF export (or the JSON metrics) for those.');
  return ExportBundle({'$base.$ext': utf8.encode(fnt), png: encodePng(texW, texH, rgba)}, notes);
}

String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');

// ---------------- BDF ----------------
String buildBdf(Project p) {
  final m = p.metrics;
  final glyphs = p.glyphs.where((g) => g.unicodes.isNotEmpty).toList();
  final sb = StringBuffer();
  final fam = p.meta.family.replaceAll('-', ' ');
  var maxW = 1;
  for (final g in glyphs) {
    if (g.width > maxW) maxW = g.width;
  }
  sb.writeln('STARTFONT 2.1');
  sb.writeln(
    'FONT -FontKnight-$fam-Medium-R-Normal--${m.height}-${m.height * 10}-75-75-${m.monospace ? 'C' : 'P'}-${maxW * 10}-ISO10646-1',
  );
  sb.writeln('SIZE ${m.height} 75 75');
  sb.writeln('FONTBOUNDINGBOX $maxW ${m.height} 0 ${-m.descent}');
  sb.writeln('STARTPROPERTIES 8');
  sb.writeln('FAMILY_NAME "${p.meta.family}"');
  sb.writeln('WEIGHT_NAME "Medium"');
  sb.writeln('FONT_ASCENT ${m.baseline}');
  sb.writeln('FONT_DESCENT ${m.descent}');
  sb.writeln('X_HEIGHT ${m.xHeight}');
  sb.writeln('CAP_HEIGHT ${m.capHeight}');
  sb.writeln('DEFAULT_CHAR 32');
  sb.writeln('COPYRIGHT "${p.meta.copyright.replaceAll('"', "'")}"');
  sb.writeln('ENDPROPERTIES');
  final entries = <(int, Glyph)>[];
  for (final g in glyphs) {
    for (final cp in g.unicodes) {
      entries.add((cp, g));
    }
  }
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  sb.writeln('CHARS ${entries.length}');
  for (final (cp, g) in entries) {
    final bv = p.resolve(g);
    final b = bitmapBox(bv.pixels, bv.width, bv.height);
    final adv = p.advanceOf(g);
    sb.writeln('STARTCHAR ${g.name}');
    sb.writeln('ENCODING $cp');
    sb.writeln('SWIDTH ${(adv * 1000 / m.height).round()} 0');
    sb.writeln('DWIDTH $adv 0');
    if (b == null) {
      sb.writeln('BBX 0 0 0 0');
      sb.writeln('BITMAP');
    } else {
      final w = b.x1 - b.x0 + 1, h = b.y1 - b.y0 + 1;
      sb.writeln('BBX $w $h ${b.x0 + bv.xOffset} ${m.baseline - b.y1 - 1}');
      sb.writeln('BITMAP');
      final bytesPerRow = (w + 7) >> 3;
      for (var y = b.y0; y <= b.y1; y++) {
        final row = Uint8List(bytesPerRow);
        for (var x = 0; x < w; x++) {
          if (bv.get(b.x0 + x, y) != 0) row[x >> 3] |= 0x80 >> (x & 7);
        }
        sb.writeln(row.map((v) => v.toRadixString(16).padLeft(2, '0').toUpperCase()).join());
      }
    }
    sb.writeln('ENDCHAR');
  }
  sb.writeln('ENDFONT');
  return sb.toString();
}

// ---------------- Fixed-grid sprite sheet ----------------
class SheetOptions {
  int columns;
  int scale;
  bool monoCell; // all cells as wide as the widest glyph
  int inkColor;
  SheetOptions({this.columns = 16, this.scale = 1, this.monoCell = true, this.inkColor = 0xffffffff});
}

/// A grid sprite sheet (one glyph per cell) + a JSON description with per-glyph metrics,
/// ligatures and kerning: easy to consume from any engine or custom renderer.
ExportBundle buildSpriteSheet(Project p, SheetOptions o) {
  final m = p.metrics;
  final s = o.scale.clamp(1, 16);
  final glyphs = p.glyphs;
  var cellW = 1;
  for (final g in glyphs) {
    if (g.width > cellW) cellW = g.width;
  }
  final cols = o.columns.clamp(1, 256);
  final rows = (glyphs.length / cols).ceil().clamp(1, 1 << 20);
  final w = cols * cellW * s, h = rows * m.height * s;
  final rgba = Uint8List(w * h * 4);
  final meta = <Map<String, dynamic>>[];
  for (var i = 0; i < glyphs.length; i++) {
    final g = glyphs[i];
    final bv = p.resolve(g);
    final cx = (i % cols) * cellW * s, cy = (i ~/ cols) * m.height * s;
    _blit(p, bv, rgba, w, cx, cy, 0, 0, bv.width, bv.height, s, o.inkColor);
    meta.add({
      'name': g.name,
      'unicodes': g.unicodes,
      'char': g.unicodes.isEmpty ? null : String.fromCharCode(g.unicodes.first),
      'x': cx,
      'y': cy,
      'w': g.width * s,
      'h': m.height * s,
      'advance': p.advanceOf(g) * s,
      'xOffset': g.xOffset * s,
      if (g.entry != null) 'entry': {'x': g.entry!.x * s, 'y': g.entry!.y * s},
      if (g.exit != null) 'exit': {'x': g.exit!.x * s, 'y': g.exit!.y * s},
    });
  }
  final base = _fileBase(p);
  final json = const JsonEncoder.withIndent('  ').convert({
    'image': '${base}_sheet.png',
    'family': p.meta.family,
    'scale': s,
    'cellWidth': cellW * s,
    'cellHeight': m.height * s,
    'columns': cols,
    'baseline': m.baseline * s,
    'lineHeight': (m.height + m.lineGap) * s,
    'glyphs': meta,
    'kerning': [
      for (final k in p.expandKerning()) {'left': k.left, 'right': k.right, 'value': k.value * s},
    ],
    'ligatures': [
      for (final l in p.ligatures) {'components': l.components, 'glyph': l.glyph, 'feature': l.feature},
    ],
    'substitutions': [
      for (final sub in p.substitutions) {'from': sub.from, 'to': sub.to, 'feature': sub.feature},
    ],
    'contextRules': [for (final r in p.contextRules) r.toJson()],
    'classes': p.kernClasses,
  });
  return ExportBundle({'${base}_sheet.png': encodePng(w, h, rgba), '${base}_sheet.json': utf8.encode(json)});
}

/// Render a whole string with the project's own shaping (for previews / screenshots).
/// Returns RGBA pixels.
(int, int, Uint8List) renderTextRgba(Project p, List<PositionedGlyph> run, {int scale = 1, int ink = 0xff000000, int bg = 0}) {
  final m = p.metrics;
  var width = 1;
  for (final pg in run) {
    final e = pg.x + p.advanceOf(pg.glyph);
    if (e > width) width = e;
  }
  final w = width * scale, h = m.height * scale;
  final rgba = Uint8List(w * h * 4);
  if (bg != 0) {
    for (var i = 0; i < w * h; i++) {
      rgba[i * 4] = (bg >> 16) & 0xff;
      rgba[i * 4 + 1] = (bg >> 8) & 0xff;
      rgba[i * 4 + 2] = bg & 0xff;
      rgba[i * 4 + 3] = (bg >> 24) & 0xff;
    }
  }
  for (final pg in run) {
    final bv = p.resolve(pg.glyph);
    final dx = (pg.x + bv.xOffset) * scale;
    if (dx < 0) continue;
    final rows = (bv.height - pg.y.abs()).clamp(0, bv.height);
    if (rows == 0) continue;
    _blit(p, bv, rgba, w, dx, pg.y > 0 ? pg.y * scale : 0, 0, pg.y < 0 ? -pg.y : 0, bv.width.clamp(0, (w - dx) ~/ scale), rows, scale, ink);
  }
  return (w, h, rgba);
}

class PositionedGlyph {
  final Glyph glyph;
  final int x;
  final int y; // vertical shift in pixels (down = positive), from cursive attachment
  PositionedGlyph(this.glyph, this.x, [this.y = 0]);
}
