// A small text shaper used for the pixel-exact preview: applies the project's own
// substitutions, ligatures, Arabic joining forms and kerning, the way a game engine would.
import 'bitmap_export.dart' show PositionedGlyph;
import 'model.dart';
import 'presets.dart';

class ShapeOptions {
  Set<String> features;
  bool kerning;
  ShapeOptions({Set<String>? features, this.kerning = true})
    : features = features ?? {'liga', 'rlig', 'calt', 'clig', 'curs', 'init', 'medi', 'fina', 'isol'};
}

class ShapedLine {
  final List<PositionedGlyph> glyphs;
  final int width;
  final bool rtl;
  ShapedLine(this.glyphs, this.width, this.rtl);
}

bool _isRtlCp(int cp) => (cp >= 0x590 && cp <= 0x8FF) || (cp >= 0xFB1D && cp <= 0xFEFF);

List<ShapedLine> shapeText(Project p, String text, [ShapeOptions? o]) {
  o ??= ShapeOptions();
  return text.split('\n').map((l) => shapeLine(p, l, o!)).toList();
}

ShapedLine shapeLine(Project p, String text, ShapeOptions o) {
  final cps = text.runes.toList();
  final rtl = cps.where(_isRtlCp).length > cps.length / 2;
  // 1. map to glyphs (missing -> .notdef = null)
  var seq = <Glyph?>[for (final cp in cps) p.glyphForChar(cp)];
  final srcCps = List<int>.of(cps);

  // 2. Arabic joining forms
  if (o.features.any((f) => const {'init', 'medi', 'fina'}.contains(f))) {
    bool joinsLeft(int cp) => isArabicDualJoining(cp); // can connect to the following letter
    bool joinsRight(int cp) => isArabicDualJoining(cp) || arabicRightJoining.contains(cp);
    final forms = List<String?>.filled(seq.length, null);
    for (var i = 0; i < srcCps.length; i++) {
      final cp = srcCps[i];
      if (!joinsRight(cp)) continue;
      final prevJoins = i > 0 && joinsLeft(srcCps[i - 1]);
      final nextJoins = i + 1 < srcCps.length && joinsRight(srcCps[i + 1]) && joinsLeft(cp);
      forms[i] = prevJoins && nextJoins
          ? 'medi'
          : prevJoins
          ? 'fina'
          : nextJoins
          ? 'init'
          : 'isol';
    }
    for (var i = 0; i < seq.length; i++) {
      final f = forms[i];
      final g = seq[i];
      if (f == null || g == null || !o.features.contains(f)) continue;
      final sub = p.substitutions.where((s) => s.from == g.name && s.feature == f).firstOrNull;
      if (sub != null) seq[i] = p.glyph(sub.to) ?? g;
    }
  }

  // 3. single substitutions for enabled stylistic features
  for (final s in p.substitutions) {
    if (const {'init', 'medi', 'fina', 'isol'}.contains(s.feature) || !o.features.contains(s.feature)) continue;
    for (var i = 0; i < seq.length; i++) {
      if (seq[i]?.name == s.from) seq[i] = p.glyph(s.to) ?? seq[i];
    }
  }

  // 4. ligatures (longest match first)
  final ligs = p.ligatures.where((l) => o.features.contains(l.feature)).toList()
    ..sort((a, b) => b.components.length.compareTo(a.components.length));
  if (ligs.isNotEmpty) {
    final out = <Glyph?>[];
    var i = 0;
    while (i < seq.length) {
      Ligature? hit;
      for (final l in ligs) {
        if (i + l.components.length > seq.length) continue;
        var ok = true;
        for (var k = 0; k < l.components.length; k++) {
          if (seq[i + k]?.name != l.components[k]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          hit = l;
          break;
        }
      }
      if (hit != null && p.glyph(hit.glyph) != null) {
        out.add(p.glyph(hit.glyph));
        i += hit.components.length;
      } else {
        out.add(seq[i]);
        i++;
      }
    }
    seq = out;
  }

  // 5. contextual alternates (chaining context), grouped by feature like the GSUB builder
  final ctxFeatures = p.contextRules.map((r) => r.feature).where(o.features.contains).toSet().toList()..sort();
  for (final f in ctxFeatures) {
    final rules = [
      for (final r in p.contextRules)
        if (r.feature == f) (r, p.contextMapping(r)),
    ];
    for (var i = 0; i < seq.length; i++) {
      final g = seq[i];
      if (g == null) continue;
      for (final (r, map) in rules) {
        final rep = map[g.name];
        if (rep == null) continue;
        bool matchAt(int at, String ref) => at >= 0 && at < seq.length && seq[at] != null && p.membersOf(ref).contains(seq[at]!.name);
        var ok = true;
        for (var k = 0; k < r.backtrack.length && ok; k++) {
          ok = matchAt(i - r.backtrack.length + k, r.backtrack[k]);
        }
        for (var k = 0; k < r.lookahead.length && ok; k++) {
          ok = matchAt(i + 1 + k, r.lookahead[k]);
        }
        if (ok) {
          seq[i] = p.glyph(rep);
          break;
        }
      }
    }
  }

  // 6. marks with an anchor that fits the letter (or mark) before them ride on that letter
  if (seq.any((g) => g != null && g.anchors.isNotEmpty)) {
    final kept = <Glyph?>[];
    final out = <List<(Glyph, int, int)>>[];
    for (final g in seq) {
      if (g != null && p.isMark(g) && kept.isNotEmpty && kept.last != null) {
        final stack = [(kept.last!, 0, 0), ...out.last];
        (Glyph, int, int)? hit;
        // the mark just before wins (mkmk), then the letter itself
        for (final (host, hx, hy) in {stack.last, stack.first}) {
          for (final e in g.anchors.entries.where((e) => e.key.startsWith('_'))) {
            final a = host.anchors[e.key.substring(1)];
            if (hit == null && a != null) {
              hit = (g, hx + a.x + host.xOffset - e.value.x - g.xOffset, hy + a.y - e.value.y);
            }
          }
        }
        if (hit != null) {
          out.last.add(hit);
          continue;
        }
      }
      kept.add(g);
      out.add([]);
    }
    seq = kept;
    return _place(p, o, seq, out, rtl);
  }
  return _place(p, o, seq, null, rtl);
}

ShapedLine _place(Project p, ShapeOptions o, List<Glyph?> seq, List<List<(Glyph, int, int)>>? riders, bool rtl) {
  // 7. visual order + positioning: kerning, then cursive attachment overrides
  final visual = rtl ? seq.reversed.toList() : seq;
  final placed = <PositionedGlyph>[];
  var x = 0;
  var y = 0;
  Glyph? prev;
  final curs = o.features.contains('curs');
  final fallback = p.glyphForChar(0x3F) ?? (p.glyphs.isNotEmpty ? p.glyphs.first : null);
  final order = riders == null ? null : (rtl ? riders.reversed.toList() : riders);
  final marks = <PositionedGlyph>[];
  for (var i = 0; i < visual.length; i++) {
    final g = visual[i] ?? fallback;
    if (g == null) continue;
    // in RTL the visually previous glyph is the logically following one
    final from = rtl ? g : prev, to = rtl ? prev : g;
    if (curs && prev != null && from?.exit != null && to?.entry != null) {
      final ex = from!.exit!, en = to!.entry!;
      if (!rtl) {
        x = placed.last.x + (ex.x + from.xOffset) - (en.x + to.xOffset);
        y = placed.last.y + ex.y - en.y;
      } else {
        // prev (visually left) = logical next glyph [to]; place [from] so its exit meets to's entry
        x = placed.last.x + (en.x + to.xOffset) - (ex.x + from.xOffset);
        y = placed.last.y + en.y - ex.y;
      }
    } else {
      if (o.kerning && prev != null)
        x += rtl ? p.kernValue(g.name, prev.name) : p.kernValue(prev.name, g.name); // pairs are in reading order
      y = 0;
    }
    placed.add(PositionedGlyph(g, x, y));
    if (order != null) {
      for (final (mark, dx, dy) in order[i]) {
        marks.add(PositionedGlyph(mark, x + dx, y + dy));
      }
    }
    x += p.advanceOf(g);
    prev = g;
  }
  return ShapedLine([...placed, ...marks], x, rtl);
}
