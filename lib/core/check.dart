// Font checks ("find problems"), comparing two fonts, and merging one into another.
import 'dart:math' as math;
import 'dart:typed_data';

import 'batch.dart';
import 'bitmap_fonts.dart';
import 'model.dart';
import 'sfnt.dart' show markAnchorNames;

enum Severity { error, warning, info }

class Issue {
  final Severity severity;
  final String title, detail;

  /// Glyphs concerned, to jump to.
  final List<String> glyphs;

  /// Repairs the project, when that needs no judgement.
  final void Function(Project p)? fix;
  const Issue(this.severity, this.title, this.detail, {this.glyphs = const [], this.fix});
}

/// The character, or the glyph name where the character cannot be read on its own.
String readableGlyph(Project p, String name) {
  final cp = p.glyph(name)?.unicodes.firstOrNull;
  final plain = cp != null && !_blankChar(cp) && !isCombiningMark(cp) && !(cp >= 0xE000 && cp <= 0xF8FF) && cp < 0xF0000;
  return plain ? String.fromCharCode(cp) : name;
}

String _names(Project p, Iterable<String> names) {
  final l = names.toList();
  return '${l.take(12).map((n) => readableGlyph(p, n)).join('  ')}${l.length > 12 ? '  … ${l.length - 12} more' : ''}';
}

bool _blankChar(int cp) =>
    cp <= 0x20 ||
    (cp >= 0x7F && cp <= 0xA0) ||
    cp == 0xAD ||
    cp == 0x3000 ||
    (cp >= 0x2000 && cp <= 0x200F) ||
    cp == 0x202F ||
    cp == 0xFEFF;

List<Issue> checkFont(Project p) {
  final out = <Issue>[];
  void add(Severity s, String t, String d, [Iterable<String> g = const [], void Function(Project)? fix]) =>
      out.add(Issue(s, t, d, glyphs: g.toList(), fix: fix));

  // duplicate characters
  final byCp = <int, List<Glyph>>{};
  for (final g in p.glyphs) {
    for (final cp in g.unicodes.toSet()) {
      (byCp[cp] ??= []).add(g);
    }
  }
  final dup = byCp.entries.where((e) => e.value.length > 1).toList();
  if (dup.isNotEmpty) {
    add(
      Severity.error,
      'Same character on several glyphs',
      'Only the first glyph is used for ${dup.take(8).map((e) => cpLabel(e.key)).join(', ')}. The fix unmaps the others.',
      dup.expand((e) => e.value).map((g) => g.name).toSet(),
      (p) {
        final seen = <int>{};
        for (final g in p.glyphs) {
          g.unicodes = g.unicodes.where(seen.add).toList();
        }
        p.reindex();
      },
    );
  }

  // references to glyphs that do not exist
  bool known(String r) => r.startsWith('@') ? p.kernClasses.containsKey(r.substring(1)) : p.hasGlyph(r);
  final badParts = p.glyphs.where((g) => g.components.any((c) => !p.hasGlyph(c.glyph))).map((g) => g.name).toList();
  final badKern = p.kerning.where((k) => !known(k.left) || !known(k.right)).length;
  final badLig = p.ligatures.where((l) => !known(l.glyph) || l.components.any((c) => !known(c))).length;
  final badSub = p.substitutions.where((s) => !known(s.from) || !known(s.to)).length;
  final badRule = p.contextRules.where((r) => !known(r.target) || [...r.backtrack, ...r.lookahead].any((x) => !known(x))).length;
  if (badParts.isNotEmpty || badKern + badLig + badSub + badRule > 0) {
    add(
      Severity.error,
      'References to missing glyphs',
      [
        if (badParts.isNotEmpty) '${badParts.length} composite glyphs',
        if (badKern > 0) '$badKern kerning pairs',
        if (badLig > 0) '$badLig ligatures',
        if (badSub > 0) '$badSub alternates',
        if (badRule > 0) '$badRule contextual rules',
      ].join(', ').replaceFirst(RegExp(r'$'), ' use glyphs that are not in the font. The fix removes them.'),
      badParts,
      (p) {
        for (final g in p.glyphs) {
          g.components.removeWhere((c) => !p.hasGlyph(c.glyph));
        }
        p.kerning.removeWhere((k) => !known(k.left) || !known(k.right));
        p.ligatures.removeWhere((l) => !known(l.glyph) || l.components.any((c) => !known(c)));
        p.substitutions.removeWhere((s) => !known(s.from) || !known(s.to));
        p.contextRules.removeWhere((r) => !known(r.target) || [...r.backtrack, ...r.lookahead].any((x) => !known(x)));
      },
    );
  }
  final loops = p.glyphs.where((g) => g.components.any((c) => refersTo(p, c.glyph, g.name))).map((g) => g.name).toList();
  if (loops.isNotEmpty) add(Severity.error, 'Glyphs built from themselves', _names(p, loops), loops);

  // component ink that falls outside the composite's grid
  final cut = <String>[];
  for (final g in p.glyphs) {
    for (final c in g.components) {
      final cg = p.glyph(c.glyph);
      if (cg == null || loops.contains(g.name)) continue;
      final bv = p.resolve(cg);
      final b = bitmapBox(bv.pixels, bv.width, bv.height);
      if (b != null && (b.x0 + c.dx < 0 || b.y0 + c.dy < 0 || b.x1 + c.dx >= g.width || b.y1 + c.dy >= p.metrics.height)) {
        cut.add(g.name);
        break;
      }
    }
  }
  if (cut.isNotEmpty) {
    add(Severity.warning, 'Parts cut off in composite glyphs', 'Some pixels of a part fall outside the glyph: ${_names(p, cut)}', cut);
  }

  final empty = p.glyphs
      .where((g) => p.isEmpty(g) && !g.unicodes.any(_blankChar) && !(g.unicodes.isEmpty && g.name == 'space'))
      .map((g) => g.name)
      .toList();
  if (empty.isNotEmpty) add(Severity.warning, 'Not drawn yet', '${empty.length} glyphs are blank: ${_names(p, empty)}', empty);

  if (p.glyphForChar(0x20) == null) {
    add(Severity.error, 'No space character', 'Text will show a box between words. The fix adds one.', const [], (p) {
      final g = p.newGlyph(unicodes: [0x20], width: math.max(1, p.metrics.defaultWidth ~/ 2));
      p.addGlyph(g);
    });
  }

  if (p.metrics.monospace) {
    final wide = p.glyphs
        .where((g) {
          final s = inkSpan(p, g);
          return s != null && !p.isMark(g) && (s.left < 0 || s.right > p.advanceOf(g));
        })
        .map((g) => g.name)
        .toList();
    if (wide.isNotEmpty) {
      add(Severity.warning, 'Wider than the monospace cell', 'These overlap their neighbours: ${_names(p, wide)}', wide);
    }
  } else {
    final digits = [for (var c = 0x30; c <= 0x39; c++) ?p.glyphForChar(c)].where((g) => !p.isEmpty(g)).toList();
    if (digits.map(p.advanceOf).toSet().length > 1) {
      final most = digits.map(p.advanceOf).reduce(math.max);
      add(
        Severity.info,
        'Digits have different widths',
        'Counters and scores will jitter as numbers change. The fix centres every digit in $most px.',
        digits.map((g) => g.name),
        (p) {
          for (var c = 0x30; c <= 0x39; c++) {
            final g = p.glyphForChar(c);
            if (g != null) setAdvance(p, g, most, center: true);
          }
        },
      );
    }
  }
  final zero = p.glyphs.where((g) => p.advanceOf(g) == 0 && !p.isMark(g) && !p.isEmpty(g)).map((g) => g.name).toList();
  if (zero.isNotEmpty) add(Severity.warning, 'Letters that take no space', 'Advance is 0: ${_names(p, zero)}', zero);

  // characters players will confuse
  final seen = <String, Glyph>{};
  final same = <String>[], pairs = <String>[];
  for (var c = 0x21; c < 0x7F; c++) {
    final g = p.glyphForChar(c);
    if (g == null || p.isEmpty(g)) continue;
    final ink = InkGlyph.of(p, g);
    final key = '${ink.w},${ink.top},${ink.px.map((v) => v == 0 ? 0 : 1).join()}';
    final o = seen[key];
    if (o == null) {
      seen[key] = g;
    } else {
      pairs.add('${o.label}${g.label}');
      same.addAll([o.name, g.name]);
    }
  }
  if (pairs.isNotEmpty) {
    add(Severity.info, 'Characters that look identical', 'Hard to tell apart in codes and names: ${pairs.join('  ')}', same.toSet());
  }

  final onMarks = markAnchorNames(p).toSet();
  final onBases = p.glyphs.expand((g) => g.anchors.keys).where((k) => !k.startsWith('_')).toSet();
  final lonely = onMarks.difference(onBases);
  if (lonely.isNotEmpty) {
    add(
      Severity.warning,
      'Mark anchors with nothing to attach to',
      'No letter has an anchor named ${lonely.join(', ')}.',
      p.glyphs.where((g) => g.anchors.keys.any((k) => lonely.contains(k.replaceFirst('_', '')))).map((g) => g.name),
    );
  }

  for (final s in p.strikes) {
    final gone = p.glyphs
        .where((g) {
          if (p.isEmpty(g)) return false;
          final m = strikeGlyph(s, g);
          return m == null || s.isEmpty(m);
        })
        .map((g) => g.name)
        .toList();
    if (gone.isNotEmpty) {
      add(
        Severity.warning,
        'The ${s.metrics.height} px size is incomplete',
        '${gone.length} glyphs are missing there: ${_names(p, gone)}',
        gone,
      );
    }
  }
  out.sort((a, b) => a.severity.index.compareTo(b.severity.index));
  return out;
}

// ---------------------------------------------------------------- compare

class FontDiff {
  final List<String> metrics; // readable lines
  final List<String> onlyA, onlyB, changed; // glyph names (from A, except onlyB)
  FontDiff(this.metrics, this.onlyA, this.onlyB, this.changed);
  bool get same => metrics.isEmpty && onlyA.isEmpty && onlyB.isEmpty && changed.isEmpty;
}

/// Compare the drawings and spacing of two fonts, matching glyphs by character, then name.
FontDiff compareFonts(Project a, Project b) {
  final metrics = <String>[];
  void num(String what, int x, int y) {
    if (x != y) metrics.add('$what: $x here, $y there');
  }

  num('Ascent', a.metrics.baseline, b.metrics.baseline);
  num('Descent', a.metrics.descent, b.metrics.descent);
  num('Kerning pairs', a.expandKerning().length, b.expandKerning().length);
  num('Ligatures', a.ligatures.length, b.ligatures.length);
  final onlyA = <String>[], changed = <String>[];
  final matched = <Glyph>{};
  for (final g in a.glyphs) {
    final o = strikeGlyph(b, g);
    if (o == null) {
      onlyA.add(g.name);
      continue;
    }
    matched.add(o);
    final x = InkGlyph.of(a, g), y = InkGlyph.of(b, o);
    if (x.advance != y.advance || x.w != y.w || x.h != y.h || (x.w > 0 && (x.left != y.left || x.top != y.top)) || !_equal(x.px, y.px)) {
      changed.add(g.name);
    }
  }
  return FontDiff(metrics, onlyA, [
    for (final g in b.glyphs)
      if (!matched.contains(g)) g.name,
  ], changed);
}

bool _equal(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------- merge

/// Copy into [p] every glyph of [other] that [p] lacks or has only as a blank, with the
/// kerning among them. What is already drawn stays. Returns the names added or filled in.
List<String> mergeFont(Project p, Project other) {
  final asc = math.max(p.metrics.baseline, other.metrics.baseline), desc = math.max(p.metrics.descent, other.metrics.descent);
  final take = other.glyphs.where((g) {
    if (other.isEmpty(g) && !g.unicodes.any(_blankChar)) return false;
    final m = strikeGlyph(p, g);
    return m == null || (p.isEmpty(m) && !other.isEmpty(g));
  }).toList();
  if (take.isEmpty) return const [];
  if (asc != p.metrics.baseline || desc != p.metrics.descent) p.setVertical(asc, desc);
  final names = <String, String>{};
  for (final g in other.glyphs) {
    final m = strikeGlyph(p, g);
    if (m != null) names[g.name] = m.name;
  }
  final added = <String>[];
  for (final g in take) {
    var t = strikeGlyph(p, g);
    if (t == null) {
      final free = g.unicodes.where((c) => p.glyphForChar(c) == null).toList();
      t = p.addGlyph(p.newGlyph(name: g.name, unicodes: free, width: g.width));
    }
    pasteClip(p, t, GlyphClip.of(other, g));
    // spacing set by hand, so the other font's spacing survives
    t.advance = other.advanceOf(g);
    t.anchors = {for (final e in g.anchors.entries) e.key: Anchor(e.value.x, e.value.y + asc - other.metrics.baseline)};
    for (final (from, set) in [(g.entry, (Anchor a) => t!.entry = a), (g.exit, (Anchor a) => t!.exit = a)]) {
      if (from != null) set(Anchor(from.x, from.y + asc - other.metrics.baseline));
    }
    names[g.name] = t.name;
    added.add(t.name);
  }
  final fresh = added.toSet();
  final have = p.expandKerning().map((k) => '${k.left}|${k.right}').toSet();
  for (final k in other.expandKerning()) {
    final l = names[k.left], r = names[k.right];
    if (l == null || r == null || !(fresh.contains(l) || fresh.contains(r)) || have.contains('$l|$r')) continue;
    p.kerning.add(KernPair(l, r, k.value));
  }
  for (final l in other.ligatures) {
    final g = names[l.glyph];
    if (g == null || !fresh.contains(g) || l.components.any((c) => names[c] == null)) continue;
    p.ligatures.add(Ligature([for (final c in l.components) names[c]!], g, l.feature));
  }
  for (final s in other.substitutions) {
    final a = names[s.from], b = names[s.to];
    if (a == null || b == null || !(fresh.contains(a) || fresh.contains(b))) continue;
    if (!p.substitutions.any((x) => x.from == a && x.to == b && x.feature == s.feature)) p.substitutions.add(Substitution(a, b, s.feature));
  }
  return added;
}
