// Minimal CFF (Compact Font Format, Type 2 charstrings) writer for OpenType/CFF (.otf).
import 'dart:convert';
import 'dart:typed_data';

import 'binary.dart';
import 'outline.dart';

class CffGlyph {
  final String name;
  final int advance;
  final List<Contour> contours; // TrueType-style (clockwise); reversed here
  CffGlyph(this.name, this.advance, this.contours);
}

Uint8List _index(List<List<int>> items) {
  final w = ByteWriter();
  w.u16(items.length);
  if (items.isEmpty) return w.toBytes();
  var total = 1;
  for (final it in items) {
    total += it.length;
  }
  final offSize = total < 0x100
      ? 1
      : total < 0x10000
      ? 2
      : total < 0x1000000
      ? 3
      : 4;
  w.u8(offSize);
  void off(int v) {
    for (var i = offSize - 1; i >= 0; i--) {
      w.u8((v >> (8 * i)) & 0xff);
    }
  }

  var o = 1;
  off(o);
  for (final it in items) {
    o += it.length;
    off(o);
  }
  for (final it in items) {
    w.bytes(it);
  }
  return w.toBytes();
}

List<int> _dictInt(int v) {
  if (v >= -107 && v <= 107) return [v + 139];
  if (v >= 108 && v <= 1131) {
    v -= 108;
    return [(v >> 8) + 247, v & 0xff];
  }
  if (v >= -1131 && v <= -108) {
    v = -v - 108;
    return [(v >> 8) + 251, v & 0xff];
  }
  if (v >= -32768 && v <= 32767) return [28, (v >> 8) & 0xff, v & 0xff];
  return _dictInt32(v);
}

List<int> _dictInt32(int v) => [29, (v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

List<int> _dictReal(double v) {
  var s = v.toStringAsExponential(10).toUpperCase().replaceAll('E+', 'E');
  // strip trailing zeros of the mantissa
  final parts = s.split('E');
  var mant = parts[0];
  if (mant.contains('.')) mant = mant.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  s = parts[1] == '0' ? mant : '${mant}E${parts[1]}';
  final nibbles = <int>[];
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == 'E' && i + 1 < s.length && s[i + 1] == '-') {
      nibbles.add(0xc);
      i++;
    } else if (c == 'E') {
      nibbles.add(0xb);
    } else if (c == '.') {
      nibbles.add(0xa);
    } else if (c == '-') {
      nibbles.add(0xe);
    } else {
      nibbles.add(int.parse(c));
    }
  }
  nibbles.add(0xf);
  if (nibbles.length.isOdd) nibbles.add(0xf);
  final out = <int>[30];
  for (var i = 0; i < nibbles.length; i += 2) {
    out.add((nibbles[i] << 4) | nibbles[i + 1]);
  }
  return out;
}

List<int> _csInt(int v) {
  if (v >= -107 && v <= 107) return [v + 139];
  if (v >= 108 && v <= 1131) {
    v -= 108;
    return [(v >> 8) + 247, v & 0xff];
  }
  if (v >= -1131 && v <= -108) {
    v = -v - 108;
    return [(v >> 8) + 251, v & 0xff];
  }
  return [28, (v >> 8) & 0xff, v & 0xff];
}

List<int> _charstring(CffGlyph g) {
  final out = <int>[];
  var first = true;
  void args(List<int> a) {
    if (first) {
      if (g.advance != 0) out.addAll(_csInt(g.advance)); // nominalWidthX = 0
      first = false;
    }
    for (final v in a) {
      out.addAll(_csInt(v));
    }
  }

  var cx = 0, cy = 0;
  for (final c in g.contours) {
    final segs = contourSegments(reverseContour(c));
    if (segs.isEmpty) continue;
    final sx = segs.first[0][0].round(), sy = segs.first[0][1].round();
    args([sx - cx, sy - cy]);
    out.add(21); // rmoveto
    cx = sx;
    cy = sy;
    for (var i = 0; i < segs.length; i++) {
      final s = segs[i];
      if (s.length == 2) {
        final x = s[1][0].round(), y = s[1][1].round();
        if (i == segs.length - 1 && x == sx && y == sy) break; // implicit close
        if (x == cx && y == cy) continue;
        args([x - cx, y - cy]);
        out.add(5); // rlineto
        cx = x;
        cy = y;
      } else {
        final p0 = s[0], q = s[1], p2 = s[2];
        final c1x = (p0[0] + 2 / 3 * (q[0] - p0[0])).round(), c1y = (p0[1] + 2 / 3 * (q[1] - p0[1])).round();
        final c2x = (p2[0] + 2 / 3 * (q[0] - p2[0])).round(), c2y = (p2[1] + 2 / 3 * (q[1] - p2[1])).round();
        final ex = p2[0].round(), ey = p2[1].round();
        args([c1x - cx, c1y - cy, c2x - c1x, c2y - c1y, ex - c2x, ey - c2y]);
        out.add(8); // rrcurveto
        cx = ex;
        cy = ey;
      }
    }
  }
  if (first) args([]);
  out.add(14); // endchar
  return out;
}

Uint8List buildCff({
  required String psName,
  required String fullName,
  required String familyName,
  required int unitsPerEm,
  required List<int> bbox,
  required List<CffGlyph> glyphs,
}) {
  // strings: custom SIDs start at 391
  final strings = <String>[];
  int sid(String s) {
    final i = strings.indexOf(s);
    if (i >= 0) return 391 + i;
    strings.add(s);
    return 391 + strings.length - 1;
  }

  final versionSid = sid('1.0');
  final fullSid = sid(fullName);
  final familySid = sid(familyName);
  final glyphSids = <int>[for (final g in glyphs.skip(1)) sid(g.name)];

  final charstrings = glyphs.map(_charstring).toList();
  final privateDict = <int>[..._dictInt(0), 20, ..._dictInt(0), 21]; // defaultWidthX, nominalWidthX

  List<int> topDict(int charsetOff, int csOff, int privOff) => [
    ..._dictInt(versionSid),
    0,
    ..._dictInt(fullSid),
    2,
    ..._dictInt(familySid),
    3,
    ..._dictReal(1 / unitsPerEm),
    ..._dictInt(0),
    ..._dictInt(0),
    ..._dictReal(1 / unitsPerEm),
    ..._dictInt(0),
    ..._dictInt(0),
    12,
    7,
    for (final v in bbox) ..._dictInt(v),
    5,
    ..._dictInt32(charsetOff),
    15,
    ..._dictInt32(csOff),
    17,
    ..._dictInt32(privateDict.length),
    ..._dictInt32(privOff),
    18,
  ];

  final header = [1, 0, 4, 4];
  final nameIndex = _index([latin1.encode(psName)]);
  final stringIndex = _index(strings.map((s) => utf8.encode(s)).toList());
  final gsubrIndex = _index([]);
  final topLen = _index([topDict(0, 0, 0)]).length;
  final charset = <int>[0];
  for (final s in glyphSids) {
    charset
      ..add(s >> 8)
      ..add(s & 0xff);
  }
  final csIndex = _index(charstrings);

  final charsetOff = header.length + nameIndex.length + topLen + stringIndex.length + gsubrIndex.length;
  final csOff = charsetOff + charset.length;
  final privOff = csOff + csIndex.length;
  final topIndex = _index([topDict(charsetOff, csOff, privOff)]);
  assert(topIndex.length == topLen);

  final w = ByteWriter();
  w.bytes(header);
  w.bytes(nameIndex);
  w.bytes(topIndex);
  w.bytes(stringIndex);
  w.bytes(gsubrIndex);
  w.bytes(charset);
  w.bytes(csIndex);
  w.bytes(privateDict);
  return w.toBytes();
}
