// OpenType layout (GSUB / GPOS) serialisation.
import 'dart:typed_data';

import 'binary.dart';

class Lookup {
  final int type;
  final int flag;
  final List<Uint8List> subtables;
  Lookup(this.type, this.subtables, {this.flag = 0});
}

class FeatureDef {
  final String tag;
  final List<int> lookups;
  FeatureDef(this.tag, this.lookups);
}

Uint8List coverageTable(List<int> gids) {
  final w = ByteWriter();
  w.u16(1);
  w.u16(gids.length);
  for (final g in gids) {
    w.u16(g);
  }
  return w.toBytes();
}

/// GSUB lookup type 1, format 2.
Uint8List singleSubst(Map<int, int> map) {
  final keys = map.keys.toList()..sort();
  final w = ByteWriter();
  w.u16(2);
  final covAt = w.length;
  w.u16(0);
  w.u16(keys.length);
  for (final k in keys) {
    w.u16(map[k]!);
  }
  w.setU16(covAt, w.length);
  w.bytes(coverageTable(keys));
  return w.toBytes();
}

class LigRule {
  final List<int> components; // full sequence, first included
  final int glyph;
  LigRule(this.components, this.glyph);
}

/// GSUB lookup type 4, format 1.
Uint8List ligatureSubst(List<LigRule> rules) {
  final byFirst = <int, List<LigRule>>{};
  for (final r in rules) {
    if (r.components.length < 2) continue;
    byFirst.putIfAbsent(r.components.first, () => []).add(r);
  }
  final firsts = byFirst.keys.toList()..sort();
  final w = ByteWriter();
  w.u16(1);
  final covAt = w.length;
  w.u16(0);
  w.u16(firsts.length);
  final setOffsetPos = <int>[];
  for (var i = 0; i < firsts.length; i++) {
    setOffsetPos.add(w.length);
    w.u16(0);
  }
  for (var i = 0; i < firsts.length; i++) {
    final setStart = w.length;
    w.setU16(setOffsetPos[i], setStart);
    // longest ligatures first so they win
    final ligs = byFirst[firsts[i]]!..sort((a, b) => b.components.length.compareTo(a.components.length));
    w.u16(ligs.length);
    final ligPos = <int>[];
    for (var j = 0; j < ligs.length; j++) {
      ligPos.add(w.length);
      w.u16(0);
    }
    for (var j = 0; j < ligs.length; j++) {
      w.setU16(ligPos[j], w.length - setStart);
      w.u16(ligs[j].glyph);
      w.u16(ligs[j].components.length);
      for (final c in ligs[j].components.skip(1)) {
        w.u16(c);
      }
    }
  }
  w.setU16(covAt, w.length);
  w.bytes(coverageTable(firsts));
  return w.toBytes();
}

/// GPOS lookup type 2, format 1 (glyph pairs, XAdvance on the first glyph).
/// Right-to-left text also needs the glyph itself moved ([rtl]: XPlacement + XAdvance), or the
/// space would change on its far side.
/// Split into several subtables if needed to keep 16-bit offsets valid.
List<Uint8List> pairPos(List<(int, int, int)> pairs, {bool rtl = false}) {
  final byFirst = <int, List<(int, int)>>{};
  for (final (l, r, v) in pairs) {
    byFirst.putIfAbsent(l, () => []).add((r, v));
  }
  final firsts = byFirst.keys.toList()..sort();
  final out = <Uint8List>[];
  var chunk = <int>[];
  var size = 0;
  void flush() {
    if (chunk.isEmpty) return;
    final w = ByteWriter();
    w.u16(1);
    final covAt = w.length;
    w.u16(0);
    w.u16(rtl ? 0x0005 : 0x0004); // valueFormat1
    w.u16(0); // valueFormat2
    w.u16(chunk.length);
    final pos = <int>[];
    for (var i = 0; i < chunk.length; i++) {
      pos.add(w.length);
      w.u16(0);
    }
    for (var i = 0; i < chunk.length; i++) {
      w.setU16(pos[i], w.length);
      final recs = byFirst[chunk[i]]!..sort((a, b) => a.$1.compareTo(b.$1));
      w.u16(recs.length);
      for (final (r, v) in recs) {
        w.u16(r);
        if (rtl) w.i16(v);
        w.i16(v);
      }
    }
    w.setU16(covAt, w.length);
    w.bytes(coverageTable(chunk));
    out.add(w.toBytes());
    chunk = [];
    size = 0;
  }

  for (final f in firsts) {
    final s = 4 + (rtl ? 6 : 4) * byFirst[f]!.length;
    if (size + s > 60000) flush();
    chunk.add(f);
    size += s;
  }
  flush();
  return out;
}

/// Serialise a complete GSUB or GPOS table.
Uint8List buildLayoutTable({
  required bool gpos,
  required List<String> scripts,
  required List<FeatureDef> features,
  required List<Lookup> lookups,
}) {
  try {
    return _build(gpos, scripts, features, lookups, false);
  } on OffsetOverflow {
    return _build(gpos, scripts, features, lookups, true);
  }
}

Uint8List _build(bool gpos, List<String> scripts, List<FeatureDef> featuresIn, List<Lookup> lookups, bool useExt) {
  // merge features with the same tag, sort by tag
  final merged = <String, List<int>>{};
  for (final f in featuresIn) {
    merged.putIfAbsent(f.tag, () => []).addAll(f.lookups);
  }
  final tags = merged.keys.toList()..sort();
  final scriptTags = scripts.toSet().toList()..sort();

  final w = ByteWriter();
  w.u16(1);
  w.u16(0);
  final slAt = w.length;
  w.u16(0);
  final flAt = w.length;
  w.u16(0);
  final llAt = w.length;
  w.u16(0);

  // ScriptList
  final sl = w.length;
  w.setU16(slAt, sl);
  w.u16(scriptTags.length);
  final scriptPos = <int>[];
  for (final t in scriptTags) {
    w.tag(t);
    scriptPos.add(w.length);
    w.u16(0);
  }
  for (var i = 0; i < scriptTags.length; i++) {
    final scriptStart = w.length;
    w.setU16(scriptPos[i], scriptStart - sl);
    w.u16(4); // defaultLangSys offset
    w.u16(0); // langSysCount
    w.u16(0); // lookupOrder
    w.u16(0xffff); // requiredFeatureIndex
    w.u16(tags.length);
    for (var f = 0; f < tags.length; f++) {
      w.u16(f);
    }
  }

  // FeatureList
  final fl = w.length;
  w.setU16(flAt, fl);
  w.u16(tags.length);
  final featPos = <int>[];
  for (final t in tags) {
    w.tag(t);
    featPos.add(w.length);
    w.u16(0);
  }
  for (var i = 0; i < tags.length; i++) {
    w.setU16(featPos[i], w.length - fl);
    final ls = merged[tags[i]]!.toSet().toList()..sort();
    w.u16(0); // featureParams
    w.u16(ls.length);
    for (final l in ls) {
      w.u16(l);
    }
  }

  // LookupList
  final ll = w.length;
  w.setU16(llAt, ll);
  w.u16(lookups.length);
  final lookupPos = <int>[];
  for (var i = 0; i < lookups.length; i++) {
    lookupPos.add(w.length);
    w.u16(0);
  }
  final extType = gpos ? 9 : 7;
  final deferred = <(int, Uint8List)>[]; // (position of ext offset field, subtable) for extension mode
  for (var i = 0; i < lookups.length; i++) {
    final lk = lookups[i];
    final start = w.length;
    w.setU16(lookupPos[i], start - ll);
    w.u16(useExt ? extType : lk.type);
    w.u16(lk.flag);
    w.u16(lk.subtables.length);
    final subPos = <int>[];
    for (var s = 0; s < lk.subtables.length; s++) {
      subPos.add(w.length);
      w.u16(0);
    }
    for (var s = 0; s < lk.subtables.length; s++) {
      w.setU16(subPos[s], w.length - start);
      if (useExt) {
        final extStart = w.length;
        w.u16(1);
        w.u16(lk.type);
        deferred.add((extStart, lk.subtables[s]));
        w.u32(0);
      } else {
        w.bytes(lk.subtables[s]);
        if (w.length % 2 == 1) w.u8(0);
      }
    }
  }
  for (final (extStart, sub) in deferred) {
    w.setU32(extStart + 4, w.length - extStart);
    w.bytes(sub);
    if (w.length % 2 == 1) w.u8(0);
  }
  return w.toBytes();
}

/// GPOS lookup type 3 (cursive attachment), format 1.
/// [records]: glyph id -> (entry x,y or null, exit x,y or null), in font units.
Uint8List cursivePos(Map<int, ((int, int)?, (int, int)?)> records) {
  final gids = records.keys.toList()..sort();
  final w = ByteWriter();
  w.u16(1);
  final covAt = w.length;
  w.u16(0);
  w.u16(gids.length);
  final fieldPos = <int>[];
  for (var i = 0; i < gids.length; i++) {
    fieldPos.add(w.length);
    w.u16(0); // entry anchor offset
    w.u16(0); // exit anchor offset
  }
  for (var i = 0; i < gids.length; i++) {
    final (entry, exit) = records[gids[i]]!;
    for (final (k, a) in [(0, entry), (2, exit)]) {
      if (a == null) continue;
      w.setU16(fieldPos[i] + k, w.length);
      w.u16(1);
      w.i16(a.$1);
      w.i16(a.$2);
    }
  }
  w.setU16(covAt, w.length);
  w.bytes(coverageTable(gids));
  return w.toBytes();
}

/// GSUB lookup type 6 (chaining context), format 3: one input position.
/// [backtrack] is in logical order (furthest first); it is reversed as the spec requires.
Uint8List chainContextSubst({
  required List<List<int>> backtrack,
  required List<int> input,
  required List<List<int>> lookahead,
  required int substLookupIndex,
}) {
  final w = ByteWriter();
  w.u16(3);
  final covs = <List<int>>[];
  final covPos = <int>[];
  void covList(List<List<int>> sets) {
    w.u16(sets.length);
    for (final s in sets) {
      covPos.add(w.length);
      covs.add((s.toSet().toList()..sort()));
      w.u16(0);
    }
  }

  covList(backtrack.reversed.toList());
  covList([input]);
  covList(lookahead);
  w.u16(1); // seqLookupCount
  w.u16(0); // sequenceIndex
  w.u16(substLookupIndex);
  for (var i = 0; i < covs.length; i++) {
    w.setU16(covPos[i], w.length);
    w.bytes(coverageTable(covs[i]));
  }
  return w.toBytes();
}

/// GPOS lookup type 4 (mark to base) or 6 (mark to mark), format 1, for one anchor name.
/// Both maps: glyph id -> anchor in font units.
Uint8List markPos(Map<int, (int, int)> marks, Map<int, (int, int)> bases) {
  final mk = marks.keys.toList()..sort(), bs = bases.keys.toList()..sort();
  void anchor(ByteWriter w, (int, int) a) {
    w
      ..u16(1)
      ..i16(a.$1)
      ..i16(a.$2);
  }

  final markArray = ByteWriter()..u16(mk.length);
  for (var i = 0; i < mk.length; i++) {
    markArray
      ..u16(0) // class
      ..u16(2 + mk.length * 4 + i * 6);
  }
  for (final g in mk) {
    anchor(markArray, marks[g]!);
  }
  final baseArray = ByteWriter()..u16(bs.length);
  for (var i = 0; i < bs.length; i++) {
    baseArray.u16(2 + bs.length * 2 + i * 6);
  }
  for (final g in bs) {
    anchor(baseArray, bases[g]!);
  }
  final mc = coverageTable(mk), bc = coverageTable(bs);
  final w = ByteWriter()
    ..u16(1)
    ..u16(12)
    ..u16(12 + mc.length)
    ..u16(1)
    ..u16(12 + mc.length + bc.length)
    ..u16(12 + mc.length + bc.length + markArray.length)
    ..bytes(mc)
    ..bytes(bc)
    ..bytes(markArray.toBytes())
    ..bytes(baseArray.toBytes());
  return w.toBytes();
}

/// GDEF with glyph classes only (1 = base, 2 = ligature, 3 = mark).
Uint8List gdefTable(Map<int, int> classes) {
  final gids = classes.keys.toList()..sort();
  final ranges = <List<int>>[];
  for (final g in gids) {
    if (ranges.isNotEmpty && ranges.last[1] == g - 1 && ranges.last[2] == classes[g]) {
      ranges.last[1] = g;
    } else {
      ranges.add([g, g, classes[g]!]);
    }
  }
  final w = ByteWriter()
    ..u32(0x00010000)
    ..u16(12)
    ..u16(0)
    ..u16(0)
    ..u16(0)
    ..u16(2)
    ..u16(ranges.length);
  for (final r in ranges) {
    r.forEach(w.u16);
  }
  return w.toBytes();
}
