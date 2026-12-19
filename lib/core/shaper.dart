// A small text shaper used for the pixel-exact preview: applies the project's own
// substitutions, ligatures, Arabic joining forms and kerning, the way a game engine would.
import 'bitmap_export.dart' show PositionedGlyph;
import 'model.dart';
import 'presets.dart';

class ShapeOptions {
  Set<String> features;
  bool kerning;
  ShapeOptions({Set<String>? features, this.kerning = true})
    : features = features ?? {'liga', 'rlig', 'calt', 'init', 'medi', 'fina', 'isol'};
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

  // 5. visual order + positioning with kerning
  final visual = rtl ? seq.reversed.toList() : seq;
  final placed = <PositionedGlyph>[];
  var x = 0;
  Glyph? prev;
  final fallback = p.glyphForChar(0x3F) ?? (p.glyphs.isNotEmpty ? p.glyphs.first : null);
  for (final g0 in visual) {
    final g = g0 ?? fallback;
    if (g == null) continue;
    if (o.kerning && prev != null) x += p.kernValue(prev.name, g.name);
    placed.add(PositionedGlyph(g, x));
    x += p.advanceOf(g);
    prev = g;
  }
  return ShapedLine(placed, x, rtl);
}
