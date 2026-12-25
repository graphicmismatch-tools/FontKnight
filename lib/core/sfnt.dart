// TrueType (.ttf) / OpenType-CFF (.otf) / WOFF font builder.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'binary.dart';
import 'bitmap_fonts.dart';
import 'cff.dart';
import 'layout.dart';
import 'model.dart';
import 'outline.dart';
import 'presets.dart' show scriptOf;

enum OutlineFormat { truetype, cff }

class FontBuildOptions {
  OutlineFormat format;
  bool includeKernTable; // legacy 'kern' table for older engines
  bool includeColor; // COLR/CPAL colour layers
  bool includeLayout; // GSUB/GPOS
  bool includeBitmaps; // EBLC/EBDT strikes: this size and every other pixel size
  bool bitmapOnly; // no outlines at all (.otb)
  FontBuildOptions({
    this.format = OutlineFormat.truetype,
    this.includeKernTable = true,
    this.includeColor = true,
    this.includeLayout = true,
    this.includeBitmaps = false,
    this.bitmapOnly = false,
  });
}

class BuiltFont {
  final Uint8List bytes;
  final Map<String, Uint8List> tables;
  final bool isCff;
  final List<String> warnings;
  BuiltFont(this.bytes, this.tables, this.isCff, this.warnings);
}

class _G {
  final String name;
  final List<int> unicodes;
  final int advance;
  final List<Contour> contours;
  final Bounds bounds;
  _G(this.name, this.unicodes, this.advance, this.contours) : bounds = Bounds.of(contours);
}

String postscriptName(Project p) {
  final s = '${p.meta.family}-${p.meta.style}'.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
  return s.isEmpty ? 'FontKnight-Regular' : (s.length > 63 ? s.substring(0, 63) : s);
}

BuiltFont buildFont(Project p, [FontBuildOptions? opts]) {
  opts ??= FontBuildOptions();
  final warnings = <String>[];
  final m = p.metrics;
  final u = m.effectiveUnitsPerPixel;
  final upm = m.unitsPerEm;
  final isCff = opts.format == OutlineFormat.cff && !opts.bitmapOnly;

  // ---- glyph set ----
  final glyphs = <_G>[];
  {
    // .notdef: hollow box
    final w = (m.defaultWidth * u), hgt = m.capHeight * u;
    final t = u;
    glyphs.add(
      _G('.notdef', [], (m.defaultWidth + m.spacing) * u, [
        [Pt(0, 0), Pt(0, hgt), Pt(w, hgt), Pt(w, 0)],
        [Pt(t, t), Pt(w - t, t), Pt(w - t, hgt - t), Pt(t, hgt - t)],
      ]),
    );
  }
  final nameToGid = <String, int>{'.notdef': 0};
  final usedNames = <String>{'.notdef'};
  final resolved = <String, BitmapView>{};
  for (final g in p.glyphs) {
    final bv = p.resolve(g);
    resolved[g.name] = bv;
    var name = g.name;
    while (usedNames.contains(name)) {
      name = '${name}_';
    }
    usedNames.add(name);
    nameToGid[g.name] = glyphs.length;
    glyphs.add(_G(name, g.unicodes, p.advanceOf(g) * u, buildContours(bv, m.baseline, p.render, u)));
  }

  // ---- colour layers (COLR v0) ----
  final colrBase = <int, List<(int, int)>>{}; // base gid -> [(layer gid, palette idx)]
  if (opts.includeColor && !opts.bitmapOnly && p.usesColor) {
    for (final g in p.glyphs) {
      final bv = resolved[g.name]!;
      final colors = bv.pixels.where((v) => v != 0).toSet().toList()..sort();
      if (colors.length == 1 && colors.first == 1) continue;
      final layers = <(int, int)>[];
      for (final c in colors) {
        final lname = '${glyphs[nameToGid[g.name]!].name}.layer$c';
        final lgid = glyphs.length;
        glyphs.add(_G(lname, const [], p.advanceOf(g) * u, buildContours(bv, m.baseline, p.render, u, color: c)));
        layers.add((lgid, (c == 1 || c >= p.palette.length || p.palette[c] == 'ink') ? 0xffff : c));
      }
      colrBase[nameToGid[g.name]!] = layers;
    }
  }
  if (glyphs.length > 65535) throw StateError('Too many glyphs (${glyphs.length}); the limit is 65535.');

  final cmap = <int, int>{};
  for (var gid = 0; gid < glyphs.length; gid++) {
    for (final cp in glyphs[gid].unicodes) {
      cmap.putIfAbsent(cp, () => gid);
    }
  }

  final all = Bounds();
  var maxPoints = 0, maxContours = 0, advMax = 0, minLsb = 1 << 30, minRsb = 1 << 30, xMaxExtent = -(1 << 30);
  var totalAdv = 0, nonZeroAdv = 0;
  for (final g in glyphs) {
    if (g.advance > advMax) advMax = g.advance;
    if (g.advance > 0) {
      totalAdv += g.advance;
      nonZeroAdv++;
    }
    if (g.bounds.empty) continue;
    all.add(g.bounds.xMin, g.bounds.yMin);
    all.add(g.bounds.xMax, g.bounds.yMax);
    var pts = 0;
    for (final c in g.contours) {
      pts += c.length;
    }
    if (pts > maxPoints) maxPoints = pts;
    if (g.contours.length > maxContours) maxContours = g.contours.length;
    if (g.bounds.xMin < minLsb) minLsb = g.bounds.xMin;
    final rsb = g.advance - g.bounds.xMax;
    if (rsb < minRsb) minRsb = rsb;
    if (g.bounds.xMax > xMaxExtent) xMaxExtent = g.bounds.xMax;
  }
  if (minLsb == 1 << 30) minLsb = 0;
  if (minRsb == 1 << 30) minRsb = 0;
  if (xMaxExtent == -(1 << 30)) xMaxExtent = 0;

  final ascender = m.baseline * u;
  final descender = -m.descent * u;
  final lineGap = m.lineGap * u;

  final tables = <String, Uint8List>{};

  // ---- outlines ----
  if (isCff) {
    tables['CFF '] = buildCff(
      psName: postscriptName(p),
      fullName: '${p.meta.family} ${p.meta.style}',
      familyName: p.meta.family,
      unitsPerEm: upm,
      bbox: [all.xMin, all.yMin, all.xMax, all.yMax],
      glyphs: [for (final g in glyphs) CffGlyph(g.name, g.advance, g.contours)],
    );
  } else {
    final glyf = ByteWriter();
    final loca = ByteWriter();
    for (final g in glyphs) {
      loca.u32(glyf.length);
      if (g.contours.isEmpty || opts.bitmapOnly) continue;
      _writeSimpleGlyph(glyf, g);
      glyf.pad4();
    }
    loca.u32(glyf.length);
    tables['glyf'] = glyf.toBytes();
    tables['loca'] = loca.toBytes();
  }

  // ---- bitmap strikes ----
  if (opts.includeBitmaps || opts.bitmapOnly) {
    final sizes = <int, Project>{};
    for (final s in [p, ...p.strikes]) {
      if (sizes.containsKey(s.metrics.height)) {
        warnings.add('Two sizes are ${s.metrics.height} px tall; only the first was embedded.');
      }
      sizes.putIfAbsent(s.metrics.height, () => s);
    }
    final t = buildStrikeTables([
      for (final h in sizes.keys.toList()..sort())
        (
          project: sizes[h]!,
          glyphs: [
            _notdefInk(sizes[h]!.metrics),
            for (final g in p.glyphs)
              switch (identical(sizes[h], p) ? g : strikeGlyph(sizes[h]!, g)) {
                null => null,
                final sg => InkGlyph.of(sizes[h]!, sg),
              },
          ],
        ),
    ]);
    tables['EBLC'] = t.eblc;
    tables['EBDT'] = t.ebdt;
    if (colrBase.isNotEmpty) warnings.add('Embedded bitmaps are one colour; some programs show them instead of the colour layers.');
  }

  // ---- head ----
  final head = ByteWriter();
  head.u32(0x00010000);
  head.fixed(double.tryParse(p.meta.version) ?? 1.0);
  head.u32(0); // checkSumAdjustment (patched later)
  head.u32(0x5F0F3CF5);
  head.u16(0x000B); // baseline at y=0, lsb at x=0, integer scaling
  head.u16(upm);
  final now = DateTime.now().toUtc().difference(DateTime.utc(1904, 1, 1)).inSeconds;
  head.u64(now);
  head.u64(now);
  head.i16(all.xMin);
  head.i16(all.yMin);
  head.i16(all.xMax);
  head.i16(all.yMax);
  head.u16((p.meta.weight >= 700 ? 1 : 0) | (p.meta.italic ? 2 : 0)); // macStyle
  head.u16(m.height.clamp(6, 255)); // lowestRecPPEM: native pixel size
  head.i16(2);
  head.i16(1); // long loca
  head.i16(0);
  tables['head'] = head.toBytes();

  // ---- hhea ----
  final hhea = ByteWriter();
  hhea.u32(0x00010000);
  hhea.i16(ascender);
  hhea.i16(descender);
  hhea.i16(lineGap);
  hhea.u16(advMax);
  hhea.i16(minLsb);
  hhea.i16(minRsb);
  hhea.i16(xMaxExtent);
  hhea.i16(m.slant > 0 ? m.slant : 1); // caretSlopeRise
  hhea.i16(m.slant > 0 ? 1 : 0); // caretSlopeRun
  hhea.i16(0);
  for (var i = 0; i < 4; i++) {
    hhea.i16(0);
  }
  hhea.i16(0);
  hhea.u16(glyphs.length);
  tables['hhea'] = hhea.toBytes();

  // ---- hmtx ----
  final hmtx = ByteWriter();
  for (final g in glyphs) {
    hmtx.u16(g.advance);
    hmtx.i16(g.bounds.empty ? 0 : g.bounds.xMin);
  }
  tables['hmtx'] = hmtx.toBytes();

  // ---- maxp ----
  final maxp = ByteWriter();
  if (isCff) {
    maxp.u32(0x00005000);
    maxp.u16(glyphs.length);
  } else {
    maxp.u32(0x00010000);
    maxp.u16(glyphs.length);
    maxp.u16(maxPoints);
    maxp.u16(maxContours);
    maxp.u16(0);
    maxp.u16(0);
    maxp.u16(2);
    for (var i = 0; i < 8; i++) {
      maxp.u16(0);
    }
  }
  tables['maxp'] = maxp.toBytes();

  // ---- OS/2 ----
  tables['OS/2'] = _os2(p, cmap.keys, u, all, nonZeroAdv == 0 ? 0 : totalAdv ~/ nonZeroAdv, ascender, descender, lineGap);

  // ---- cmap ----
  tables['cmap'] = _cmap(cmap);

  // ---- name ----
  tables['name'] = _name(p);

  // ---- post ----
  final post = ByteWriter();
  post.u32(isCff ? 0x00030000 : 0x00020000);
  post.fixed(m.slant > 0 ? -math.atan(1 / m.slant) * 180 / math.pi : 0); // italic angle
  post.i16(-u); // underline position
  post.i16(u); // underline thickness
  post.u32(m.monospace ? 1 : 0);
  post.u32(0);
  post.u32(0);
  post.u32(0);
  post.u32(0);
  if (!isCff) {
    post.u16(glyphs.length);
    for (var i = 0; i < glyphs.length; i++) {
      post.u16(i == 0 ? 0 : 258 + i - 1);
    }
    for (final g in glyphs.skip(1)) {
      final b = latin1.encode(g.name);
      post.u8(b.length);
      post.bytes(b);
    }
  }
  tables['post'] = post.toBytes();

  // ---- gasp: crisp rendering ----
  final gasp = ByteWriter();
  gasp.u16(1);
  gasp.u16(1);
  gasp.u16(0xffff);
  gasp.u16(0x000F);
  tables['gasp'] = gasp.toBytes();

  // ---- scripts used ----
  final scripts = <String>{'DFLT'};
  for (final cp in cmap.keys) {
    scripts.add(scriptOf(cp));
  }
  final scriptList = scripts.toList();
  if (scriptList.contains('dev2')) scriptList.add('deva');

  // ---- kerning ----
  final pairs = <(int, int, int)>[];
  for (final k in p.expandKerning()) {
    final l = nameToGid[k.left], r = nameToGid[k.right];
    if (l == null || r == null) continue;
    pairs.add((l, r, k.value * u));
  }
  pairs.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  if (opts.includeLayout) {
    final gposLookups = <Lookup>[];
    final gposFeatures = <FeatureDef>[];
    // glyph classes, so text engines know which glyphs are combining marks
    final markGids = {
      for (final g in p.glyphs)
        if (p.isMark(g)) nameToGid[g.name]!,
    };
    final hasAnchors = p.glyphs.any((g) => g.anchors.isNotEmpty);
    if (hasAnchors) {
      final ligGids = p.ligatures.map((l) => nameToGid[l.glyph]).toSet();
      tables['GDEF'] = gdefTable({
        for (final g in p.glyphs)
          nameToGid[g.name]!: markGids.contains(nameToGid[g.name])
              ? 3
              : ligGids.contains(nameToGid[g.name])
              ? 2
              : 1,
      });
    }
    // with marks attached, letters kern and join across them (IgnoreMarks)
    final skipMarks = hasAnchors && !pairs.any((k) => markGids.contains(k.$1) || markGids.contains(k.$2)) ? 0x0008 : 0;
    if (pairs.isNotEmpty) {
      final rtlGids = {
        for (final g in p.glyphs)
          if (isRtlGlyph(p, g)) nameToGid[g.name]!,
      };
      final ids = <int>[];
      for (final rtl in [false, true]) {
        final part = pairs.where((k) => rtlGids.contains(k.$1) == rtl).toList();
        if (part.isEmpty) continue;
        ids.add(gposLookups.length);
        gposLookups.add(Lookup(2, pairPos(part, rtl: rtl), flag: skipMarks));
      }
      gposFeatures.add(FeatureDef('kern', ids));
    }
    // cursive attachment: entry/exit anchors (cell bottom-left corners, so pixels coincide)
    final ltr = <int, ((int, int)?, (int, int)?)>{}, rtl = <int, ((int, int)?, (int, int)?)>{};
    for (final g in p.glyphs) {
      if (g.entry == null && g.exit == null) continue;
      (int, int)? conv(Anchor? a) => a == null ? null : ((a.x + g.xOffset) * u, (m.baseline - a.y - 1) * u);
      final isRtl = isRtlGlyph(p, g);
      (isRtl ? rtl : ltr)[nameToGid[g.name]!] = (conv(g.entry), conv(g.exit));
    }
    final cursLookups = <int>[];
    if (ltr.isNotEmpty) {
      cursLookups.add(gposLookups.length);
      gposLookups.add(Lookup(3, [cursivePos(ltr)], flag: skipMarks));
    }
    if (rtl.isNotEmpty) {
      cursLookups.add(gposLookups.length);
      gposLookups.add(Lookup(3, [cursivePos(rtl)], flag: 0x0001 | skipMarks)); // RightToLeft
    }
    if (cursLookups.isNotEmpty) gposFeatures.add(FeatureDef('curs', cursLookups));
    // mark attachment: "_top" on a mark meets "top" on a letter (mark) or another mark (mkmk)
    for (final onMarks in [false, true]) {
      final ids = <int>[];
      for (final name in markAnchorNames(p)) {
        final marks = <int, (int, int)>{}, bases = <int, (int, int)>{};
        for (final g in p.glyphs) {
          final gid = nameToGid[g.name]!;
          (int, int) conv(Anchor a) => ((a.x + g.xOffset) * u, (m.baseline - a.y - 1) * u);
          final a = g.anchors['_$name'], b = g.anchors[name];
          if (a != null) marks[gid] = conv(a);
          if (b != null && markGids.contains(gid) == onMarks) bases[gid] = conv(b);
        }
        if (marks.isEmpty || bases.isEmpty) continue;
        ids.add(gposLookups.length);
        gposLookups.add(Lookup(onMarks ? 6 : 4, [markPos(marks, bases)]));
      }
      if (ids.isNotEmpty) gposFeatures.add(FeatureDef(onMarks ? 'mkmk' : 'mark', ids));
    }
    if (gposLookups.isNotEmpty) {
      tables['GPOS'] = buildLayoutTable(gpos: true, scripts: scriptList, features: gposFeatures, lookups: gposLookups);
    }
  }
  if (opts.includeKernTable && pairs.isNotEmpty) {
    final kp = pairs.length > 10920 ? pairs.sublist(0, 10920) : pairs;
    if (kp.length < pairs.length) warnings.add('Legacy kern table truncated to 10920 pairs (GPOS has all).');
    final kern = ByteWriter();
    kern.u16(0);
    kern.u16(1);
    kern.u16(0);
    kern.u16(14 + kp.length * 6);
    kern.u16(0x0001);
    kern.u16(kp.length);
    var sr = 1, es = 0;
    while (sr * 2 <= kp.length) {
      sr *= 2;
      es++;
    }
    kern.u16(sr * 6);
    kern.u16(es);
    kern.u16(kp.length * 6 - sr * 6);
    for (final (l, r, v) in kp) {
      kern.u16(l);
      kern.u16(r);
      kern.i16(v);
    }
    tables['kern'] = kern.toBytes();
  }

  // ---- substitutions & ligatures (GSUB) ----
  if (opts.includeLayout) {
    final lookups = <Lookup>[];
    final features = <FeatureDef>[];
    const arabicOrder = ['isol', 'fina', 'medi', 'init'];
    final subsByFeature = <String, Map<int, int>>{};
    for (final s in p.substitutions) {
      final a = nameToGid[s.from], b = nameToGid[s.to];
      if (a == null || b == null) continue;
      subsByFeature.putIfAbsent(s.feature, () => {})[a] = b;
    }
    final featureOrder = [
      ...arabicOrder.where(subsByFeature.containsKey),
      ...subsByFeature.keys.where((f) => !arabicOrder.contains(f)).toList()..sort(),
    ];
    for (final f in featureOrder) {
      features.add(FeatureDef(f, [lookups.length]));
      lookups.add(Lookup(1, [singleSubst(subsByFeature[f]!)]));
    }
    final ligsByFeature = <String, List<LigRule>>{};
    for (final l in p.ligatures) {
      final comps = l.components.map((c) => nameToGid[c]).toList();
      final lg = nameToGid[l.glyph];
      if (lg == null || comps.length < 2 || comps.any((c) => c == null)) continue;
      ligsByFeature.putIfAbsent(l.feature, () => []).add(LigRule(comps.cast<int>(), lg));
    }
    for (final f in (ligsByFeature.keys.toList()..sort())) {
      features.add(FeatureDef(f, [lookups.length]));
      lookups.add(Lookup(4, [ligatureSubst(ligsByFeature[f]!)]));
    }
    // contextual alternates (chaining context, e.g. cursive joins): one lookup per feature,
    // one subtable per rule; each rule points at its own (feature-less) single substitution.
    List<int>? gidsOf(String ref) {
      final m = p.membersOf(ref).map((n) => nameToGid[n]).whereType<int>().toList();
      return m.isEmpty ? null : m;
    }

    final rulesByFeature = <String, List<(List<List<int>>, Map<int, int>, List<List<int>>)>>{};
    for (final r in p.contextRules) {
      final map = <int, int>{};
      p.contextMapping(r).forEach((a, b) => map[nameToGid[a]!] = nameToGid[b]!);
      final bt = r.backtrack.map(gidsOf).toList(), la = r.lookahead.map(gidsOf).toList();
      if (map.isEmpty || bt.any((x) => x == null) || la.any((x) => x == null)) {
        warnings.add('Contextual rule for ${r.target} skipped (unknown glyphs or empty class).');
        continue;
      }
      rulesByFeature.putIfAbsent(r.feature, () => []).add((bt.cast<List<int>>(), map, la.cast<List<int>>()));
    }
    final ctxFeatures = rulesByFeature.keys.toList()..sort();
    var nextRef = lookups.length + ctxFeatures.length;
    final refLookups = <Lookup>[];
    for (final f in ctxFeatures) {
      final subs = <Uint8List>[];
      for (final (bt, map, la) in rulesByFeature[f]!) {
        subs.add(chainContextSubst(backtrack: bt, input: map.keys.toList(), lookahead: la, substLookupIndex: nextRef++));
        refLookups.add(Lookup(1, [singleSubst(map)]));
      }
      features.add(FeatureDef(f, [lookups.length]));
      lookups.add(Lookup(6, subs));
    }
    lookups.addAll(refLookups);
    if (lookups.isNotEmpty) {
      tables['GSUB'] = buildLayoutTable(gpos: false, scripts: scriptList, features: features, lookups: lookups);
    }
  }

  // ---- COLR / CPAL ----
  if (colrBase.isNotEmpty) {
    final colr = ByteWriter();
    final bases = colrBase.keys.toList()..sort();
    final layerCount = colrBase.values.fold<int>(0, (a, l) => a + l.length);
    colr.u16(0);
    colr.u16(bases.length);
    colr.u32(14);
    colr.u32(14 + bases.length * 6);
    colr.u16(layerCount);
    var first = 0;
    for (final b in bases) {
      colr.u16(b);
      colr.u16(first);
      colr.u16(colrBase[b]!.length);
      first += colrBase[b]!.length;
    }
    for (final b in bases) {
      for (final (lg, pi) in colrBase[b]!) {
        colr.u16(lg);
        colr.u16(pi);
      }
    }
    tables['COLR'] = colr.toBytes();
    final cpal = ByteWriter();
    final n = p.palette.length;
    cpal.u16(0);
    cpal.u16(n);
    cpal.u16(1);
    cpal.u16(n);
    cpal.u32(14);
    cpal.u16(0);
    for (var i = 0; i < n; i++) {
      final c = p.palette[i];
      final argb = (c == null || c == 'ink') ? 0xff000000 : parseHexColor(c);
      cpal.u8(argb & 0xff);
      cpal.u8((argb >> 8) & 0xff);
      cpal.u8((argb >> 16) & 0xff);
      cpal.u8((argb >> 24) & 0xff);
    }
    tables['CPAL'] = cpal.toBytes();
  }

  return BuiltFont(_assemble(tables, isCff), tables, isCff, warnings);
}

/// Anchor names used by at least one mark, without the leading underscore.
List<String> markAnchorNames(Project p) =>
    {for (final g in p.glyphs) ...g.anchors.keys.where((k) => k.startsWith('_') && k.length > 1).map((k) => k.substring(1))}.toList()
      ..sort();

InkGlyph _notdefInk(Metrics m) {
  final w = m.defaultWidth, h = m.capHeight;
  return InkGlyph(
    '.notdef',
    const [],
    w,
    h,
    0,
    h,
    w + m.spacing,
    Uint8List.fromList([
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++) x == 0 || y == 0 || x == w - 1 || y == h - 1 ? 1 : 0,
    ]),
  );
}

bool isRtlGlyph(Project p, Glyph g) {
  bool rtlCp(int cp) => (cp >= 0x590 && cp <= 0x8FF) || (cp >= 0xFB1D && cp <= 0xFEFF);
  if (g.unicodes.any(rtlCp)) return true;
  final base = p.glyph(g.name.split('.').first);
  return base != null && base.unicodes.any(rtlCp);
}

void _writeSimpleGlyph(ByteWriter w, _G g) {
  w.i16(g.contours.length);
  w.i16(g.bounds.xMin);
  w.i16(g.bounds.yMin);
  w.i16(g.bounds.xMax);
  w.i16(g.bounds.yMax);
  var end = -1;
  for (final c in g.contours) {
    end += c.length;
    w.u16(end);
  }
  w.u16(0); // instructions
  final flags = <int>[];
  final xs = ByteWriter(), ys = ByteWriter();
  var px = 0, py = 0;
  for (final c in g.contours) {
    for (final pt in c) {
      var f = pt.on ? 1 : 0;
      final dx = pt.x - px, dy = pt.y - py;
      if (dx == 0) {
        f |= 0x10;
      } else if (dx.abs() < 256) {
        f |= 0x02 | (dx > 0 ? 0x10 : 0);
        xs.u8(dx.abs());
      } else {
        xs.i16(dx);
      }
      if (dy == 0) {
        f |= 0x20;
      } else if (dy.abs() < 256) {
        f |= 0x04 | (dy > 0 ? 0x20 : 0);
        ys.u8(dy.abs());
      } else {
        ys.i16(dy);
      }
      flags.add(f);
      px = pt.x;
      py = pt.y;
    }
  }
  // flags with repeat compression
  for (var i = 0; i < flags.length;) {
    var r = 0;
    while (i + r + 1 < flags.length && flags[i + r + 1] == flags[i] && r < 255) {
      r++;
    }
    if (r > 0) {
      w.u8(flags[i] | 0x08);
      w.u8(r);
    } else {
      w.u8(flags[i]);
    }
    i += r + 1;
  }
  w.bytes(xs.toBytes());
  w.bytes(ys.toBytes());
}

Uint8List _cmap(Map<int, int> map) {
  final bmp = map.keys.where((c) => c <= 0xffff).toList()..sort();
  final all = map.keys.toList()..sort();
  final hasSupp = all.any((c) => c > 0xffff);

  // format 4
  final segs = <List<int>>[]; // start, end, delta
  for (final cp in bmp) {
    final d = map[cp]! - cp;
    if (segs.isNotEmpty && segs.last[1] == cp - 1 && segs.last[2] == d) {
      segs.last[1] = cp;
    } else {
      segs.add([cp, cp, d]);
    }
  }
  if (segs.isEmpty || segs.last[1] != 0xffff) segs.add([0xffff, 0xffff, 1]);
  final f4 = ByteWriter();
  final segX2 = segs.length * 2;
  var sr = 2, es = 0;
  while (sr * 2 <= segX2) {
    sr *= 2;
    es++;
  }
  f4.u16(4);
  f4.u16(16 + segs.length * 8);
  f4.u16(0);
  f4.u16(segX2);
  f4.u16(sr);
  f4.u16(es);
  f4.u16(segX2 - sr);
  for (final s in segs) {
    f4.u16(s[1]);
  }
  f4.u16(0);
  for (final s in segs) {
    f4.u16(s[0]);
  }
  for (final s in segs) {
    f4.u16(s[2] & 0xffff);
  }
  for (var i = 0; i < segs.length; i++) {
    f4.u16(0);
  }
  if (f4.length > 0xffff) throw StateError('cmap format 4 too large');

  // format 12
  final groups = <List<int>>[];
  for (final cp in all) {
    final gid = map[cp]!;
    if (groups.isNotEmpty && groups.last[1] == cp - 1 && groups.last[2] + (cp - groups.last[0]) == gid) {
      groups.last[1] = cp;
    } else {
      groups.add([cp, cp, gid]);
    }
  }
  final f12 = ByteWriter();
  f12.u16(12);
  f12.u16(0);
  f12.u32(16 + groups.length * 12);
  f12.u32(0);
  f12.u32(groups.length);
  for (final g in groups) {
    f12.u32(g[0]);
    f12.u32(g[1]);
    f12.u32(g[2]);
  }

  final subs = <(int, int, Uint8List)>[
    (0, 3, f4.toBytes()),
    if (hasSupp) (0, 4, f12.toBytes()),
    (3, 1, f4.toBytes()),
    if (hasSupp) (3, 10, f12.toBytes()),
  ];
  final w = ByteWriter();
  w.u16(0);
  w.u16(subs.length);
  final off = 4 + subs.length * 8;
  final f4Off = off;
  final f12Off = off + f4.length;
  for (final (pl, enc, data) in subs) {
    w.u16(pl);
    w.u16(enc);
    w.u32(data[1] == 4 ? f4Off : f12Off);
  }
  w.bytes(f4.toBytes());
  if (hasSupp) w.bytes(f12.toBytes());
  return w.toBytes();
}

Uint8List _name(Project p) {
  final meta = p.meta;
  final ps = postscriptName(p);
  // Menus group fonts in fours (regular/bold/italic/bold italic). Any other style becomes
  // its own group, with the real family and style in the typographic names (16/17).
  final standard = const {'Regular', 'Bold', 'Italic', 'Bold Italic'}.contains(meta.style);
  final plain = [if (meta.weight >= 700) 'Bold', if (meta.italic) 'Italic'].join(' ');
  final records = <int, String>{
    if (meta.copyright.isNotEmpty) 0: meta.copyright,
    1: standard ? meta.family : '${meta.family} ${meta.style}',
    2: standard ? meta.style : (plain.isEmpty ? 'Regular' : plain),
    3: 'FontKnight: ${meta.family} ${meta.style}: ${meta.version}',
    4: meta.style == 'Regular' ? meta.family : '${meta.family} ${meta.style}',
    5: 'Version ${meta.version}',
    6: ps,
    if (meta.designer.isNotEmpty) 9: meta.designer,
    if (meta.description.isNotEmpty) 10: meta.description,
    if (meta.url.isNotEmpty) 11: meta.url,
    if (meta.license.isNotEmpty) 13: meta.license,
    if (!standard) 16: meta.family,
    if (!standard) 17: meta.style,
  };
  final strData = ByteWriter();
  final recs = <(int, int, int)>[];
  for (final e in records.entries) {
    final units = e.value.codeUnits;
    final start = strData.length;
    for (final cu in units) {
      strData.u16(cu);
    }
    recs.add((e.key, strData.length - start, start));
  }
  final w = ByteWriter();
  w.u16(0);
  w.u16(recs.length);
  w.u16(6 + recs.length * 12);
  for (final (id, len, off) in recs) {
    w.u16(3);
    w.u16(1);
    w.u16(0x409);
    w.u16(id);
    w.u16(len);
    w.u16(off);
  }
  w.bytes(strData.toBytes());
  return w.toBytes();
}

Uint8List _os2(Project p, Iterable<int> cps, int u, Bounds all, int avgWidth, int asc, int desc, int gap) {
  final m = p.metrics;
  final ranges = [0, 0, 0, 0];
  void bit(int b) => ranges[b ~/ 32] |= (1 << (b % 32));
  var first = 0xffff, last = 0;
  var cpBits = 0;
  for (final cp in cps) {
    if (cp < first) first = cp;
    if (cp > last) last = cp;
    if (cp < 0x80)
      bit(0);
    else if (cp < 0x100)
      bit(1);
    else if (cp < 0x180)
      bit(2);
    else if (cp < 0x250)
      bit(3);
    else if (cp >= 0x300 && cp < 0x370)
      bit(6);
    else if (cp >= 0x370 && cp < 0x400)
      bit(7);
    else if (cp >= 0x400 && cp < 0x530)
      bit(9);
    else if (cp >= 0x530 && cp < 0x590)
      bit(10);
    else if (cp >= 0x590 && cp < 0x600)
      bit(11);
    else if (cp >= 0x600 && cp < 0x700)
      bit(13);
    else if (cp >= 0x900 && cp < 0x980)
      bit(15);
    else if (cp >= 0xE00 && cp < 0xE80)
      bit(24);
    else if (cp >= 0x10A0 && cp < 0x1100)
      bit(26);
    else if (cp >= 0x1E00 && cp < 0x1F00)
      bit(29);
    else if (cp >= 0x2000 && cp < 0x2070)
      bit(31);
    else if (cp >= 0x20A0 && cp < 0x20D0)
      bit(33);
    else if (cp >= 0x2190 && cp < 0x2200)
      bit(37);
    else if (cp >= 0x2200 && cp < 0x2300)
      bit(38);
    else if (cp >= 0x2500 && cp < 0x2580)
      bit(43);
    else if (cp >= 0x2580 && cp < 0x25A0)
      bit(44);
    else if (cp >= 0x25A0 && cp < 0x2600)
      bit(45);
    else if (cp >= 0x2600 && cp < 0x2700)
      bit(46);
    else if (cp >= 0x3000 && cp < 0x3040)
      bit(48);
    else if (cp >= 0x3040 && cp < 0x30A0)
      bit(49);
    else if (cp >= 0x30A0 && cp < 0x3100)
      bit(50);
    else if (cp >= 0x3130 && cp < 0x3190)
      bit(52);
    else if (cp >= 0xE000 && cp < 0xF900)
      bit(60);
    else if (cp >= 0xFF00 && cp < 0xFFF0)
      bit(68);
    else if (cp > 0xffff)
      bit(57);
    if (cp >= 0x20 && cp < 0x100) cpBits |= 1; // Latin 1
    if (cp >= 0x100 && cp < 0x180) cpBits |= 1 << 1; // Latin 2
    if (cp >= 0x400 && cp < 0x460) cpBits |= 1 << 2; // Cyrillic
    if (cp >= 0x370 && cp < 0x400) cpBits |= 1 << 3; // Greek
    if (cp >= 0x5D0 && cp < 0x600) cpBits |= 1 << 5; // Hebrew
    if (cp >= 0x600 && cp < 0x700) cpBits |= 1 << 6; // Arabic
    if (cp >= 0xE00 && cp < 0xE80) cpBits |= 1 << 16; // Thai
    if (cp >= 0x3040 && cp < 0x3100) cpBits |= 1 << 17; // JIS
  }
  if (last > 0xffff) last = 0xffff;
  var maxContext = 1;
  for (final l in p.ligatures) {
    if (l.components.length > maxContext) maxContext = l.components.length;
  }
  if (p.kerning.isNotEmpty && maxContext < 2) maxContext = 2;
  for (final r in p.contextRules) {
    final n = r.backtrack.length + 1 + r.lookahead.length;
    if (n > maxContext) maxContext = n;
  }

  final w = ByteWriter();
  w.u16(4);
  w.i16(avgWidth);
  w.u16(p.meta.weight);
  w.u16(p.meta.widthClass);
  w.u16(0); // fsType: installable
  final em = m.unitsPerEm;
  w.i16((em * 0.65).round());
  w.i16((em * 0.6).round());
  w.i16(0);
  w.i16((em * 0.075).round());
  w.i16((em * 0.65).round());
  w.i16((em * 0.6).round());
  w.i16(0);
  w.i16((em * 0.35).round());
  w.i16(u); // strikeout size
  w.i16((m.xHeight * u / 2).round()); // strikeout position
  w.i16(0);
  w.bytes([2, 0, (p.meta.weight / 100).round() + 1, m.monospace ? 9 : 3, 0, 0, 0, 0, 0, 0]); // panose: weight, proportion
  for (final r in ranges) {
    w.u32(r);
  }
  final vendor = p.meta.vendor.replaceAll(RegExp(r'[^\x20-\x7e]'), '');
  w.tag(vendor.isEmpty ? 'FKNT' : vendor.substring(0, math.min(4, vendor.length)));
  final bold = p.meta.weight >= 700;
  // ITALIC, BOLD, or REGULAR if neither; USE_TYPO_METRICS
  w.u16((p.meta.italic ? 0x01 : 0) | (bold ? 0x20 : 0) | (bold || p.meta.italic ? 0 : 0x40) | 0x80);
  w.u16(first > last ? 0x20 : first);
  w.u16(first > last ? 0x20 : last);
  w.i16(asc);
  w.i16(desc);
  w.i16(gap);
  w.u16(all.empty ? asc : (all.yMax > asc ? all.yMax : asc));
  w.u16(all.empty ? -desc : (-all.yMin > -desc ? -all.yMin : -desc));
  w.u32(cpBits == 0 ? 1 : cpBits);
  w.u32(0);
  w.i16(m.xHeight * u);
  w.i16(m.capHeight * u);
  w.u16(0);
  w.u16(0x20);
  w.u16(maxContext);
  return w.toBytes();
}

Uint8List _assemble(Map<String, Uint8List> tables, bool isCff) {
  final tags = tables.keys.toList()..sort();
  final n = tags.length;
  var sr = 1, es = 0;
  while (sr * 2 <= n) {
    sr *= 2;
    es++;
  }
  final w = ByteWriter();
  w.u32(isCff ? 0x4F54544F : 0x00010000);
  w.u16(n);
  w.u16(sr * 16);
  w.u16(es);
  w.u16(n * 16 - sr * 16);
  var offset = 12 + n * 16;
  var headOffset = 0;
  for (final t in tags) {
    final data = tables[t]!;
    w.tag(t);
    w.u32(calcChecksum(data));
    w.u32(offset);
    w.u32(data.length);
    if (t == 'head') headOffset = offset;
    offset += (data.length + 3) & ~3;
  }
  for (final t in tags) {
    w.bytes(tables[t]!);
    w.pad4();
  }
  final bytes = w.toBytes();
  final sum = calcChecksum(bytes);
  final adj = (0xB1B0AFBA - sum) & 0xffffffff;
  bytes[headOffset + 8] = (adj >> 24) & 0xff;
  bytes[headOffset + 9] = (adj >> 16) & 0xff;
  bytes[headOffset + 10] = (adj >> 8) & 0xff;
  bytes[headOffset + 11] = adj & 0xff;
  return Uint8List.fromList(bytes);
}

/// WOFF 1.0 wrapper (zlib-compressed tables).
Uint8List buildWoff(BuiltFont font) {
  final tags = font.tables.keys.toList()..sort();
  // read final table data (including patched head) back out of the sfnt
  final sfnt = font.bytes;
  final bd = ByteData.sublistView(sfnt);
  final numTables = bd.getUint16(4);
  final entries = <String, (int, int, int)>{};
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    final tag = String.fromCharCodes(sfnt.sublist(rec, rec + 4));
    entries[tag] = (bd.getUint32(rec + 4), bd.getUint32(rec + 8), bd.getUint32(rec + 12));
  }
  final enc = ZLibEncoder(level: 9);
  final data = <String, Uint8List>{};
  final orig = <String, int>{};
  var totalSfnt = 12 + 16 * tags.length;
  for (final t in tags) {
    final (_, off, len) = entries[t]!;
    final raw = Uint8List.sublistView(sfnt, off, off + len);
    orig[t] = len;
    totalSfnt += (len + 3) & ~3;
    final comp = Uint8List.fromList(enc.convert(raw));
    data[t] = comp.length < raw.length ? comp : raw;
  }
  final w = ByteWriter();
  w.tag('wOFF');
  w.u32(font.isCff ? 0x4F54544F : 0x00010000);
  final lenAt = w.length;
  w.u32(0);
  w.u16(tags.length);
  w.u16(0);
  w.u32(totalSfnt);
  w.u16(1);
  w.u16(0);
  for (var i = 0; i < 5; i++) {
    w.u32(0);
  }
  var off = 44 + 20 * tags.length;
  for (final t in tags) {
    w.tag(t);
    w.u32(off);
    w.u32(data[t]!.length);
    w.u32(orig[t]!);
    w.u32(entries[t]!.$1);
    off += (data[t]!.length + 3) & ~3;
  }
  for (final t in tags) {
    w.bytes(data[t]!);
    w.pad4();
  }
  w.setU32(lenAt, w.length);
  return w.toBytes();
}
