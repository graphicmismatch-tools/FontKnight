// Adobe feature file (.fea) export: the font's kerning, ligatures, alternates, joins and
// mark positions as text, for fontmake, FontForge, Glyphs and other font tools.
import 'model.dart';
import 'sfnt.dart' show isRtlGlyph, markAnchorNames;

String buildFea(Project p) {
  final m = p.metrics, u = m.effectiveUnitsPerPixel;
  final sb = StringBuffer()
    ..writeln('# ${p.meta.family.replaceAll('\n', ' ')} ${p.meta.style.replaceAll('\n', ' ')}, exported by FontKnight')
    ..writeln('# 1 pixel = $u units, ${m.unitsPerEm} units per em')
    ..writeln()
    ..writeln('languagesystem DFLT dflt;')
    ..writeln();
  String anchor(Glyph g, Anchor? a) => a == null ? '<anchor NULL>' : '<anchor ${(a.x + g.xOffset) * u} ${(m.baseline - a.y - 1) * u}>';
  String set(String ref) {
    final l = p.membersOf(ref);
    return ref.startsWith('@') ? '[${l.join(' ')}]' : ref;
  }

  void feature(String tag, List<String> body) {
    if (body.isEmpty) return;
    sb.writeln('feature $tag {');
    for (final l in body) {
      sb.writeln('  $l');
    }
    sb
      ..writeln('} $tag;')
      ..writeln();
  }

  // substitutions, in the order the font builder applies them
  final subs = <String, List<String>>{};
  for (final s in p.substitutions) {
    if (p.hasGlyph(s.from) && p.hasGlyph(s.to)) (subs[s.feature] ??= []).add('sub ${s.from} by ${s.to};');
  }
  const arabic = ['isol', 'fina', 'medi', 'init'];
  for (final t in [...arabic.where(subs.containsKey), ...subs.keys.where((k) => !arabic.contains(k)).toList()..sort()]) {
    feature(t, subs[t]!);
  }
  final ligs = <String, List<String>>{};
  for (final l in p.ligatures) {
    if (l.components.length < 2 || !p.hasGlyph(l.glyph) || !l.components.every(p.hasGlyph)) continue;
    (ligs[l.feature] ??= []).add('sub ${l.components.join(' ')} by ${l.glyph};');
  }
  for (final t in ligs.keys.toList()..sort()) {
    feature(t, ligs[t]!);
  }
  final ctx = <String, List<String>>{};
  for (final r in p.contextRules) {
    final map = p.contextMapping(r);
    if (map.isEmpty || [...r.backtrack, ...r.lookahead].any((x) => p.membersOf(x).isEmpty)) continue;
    final before = r.backtrack.map((x) => '${set(x)} ').join(), after = r.lookahead.map((x) => ' ${set(x)}').join();
    (ctx[r.feature] ??= []).add("sub $before[${map.keys.join(' ')}]'$after by [${map.values.join(' ')}];");
  }
  for (final t in ctx.keys.toList()..sort()) {
    feature(t, ctx[t]!);
  }

  feature('kern', [
    for (final k in p.expandKerning())
      if (p.hasGlyph(k.left) && p.hasGlyph(k.right))
        'pos ${k.left} ${k.right} ${isRtlGlyph(p, p.glyph(k.left)!) ? '<${k.value * u} 0 ${k.value * u} 0>' : k.value * u};',
  ]);

  final joins = p.glyphs.where((g) => g.entry != null || g.exit != null).toList();
  List<String> curs(bool rtl) => [
    for (final g in joins)
      if (isRtlGlyph(p, g) == rtl) '  pos cursive ${g.name} ${anchor(g, g.entry)} ${anchor(g, g.exit)};',
  ];
  final ltr = curs(false), rtl = curs(true);
  feature('curs', [
    if (ltr.isNotEmpty) ...['lookup joins_ltr {', ...ltr, '} joins_ltr;'],
    if (rtl.isNotEmpty) ...['lookup joins_rtl {', '  lookupflag RightToLeft;', ...rtl, '} joins_rtl;'],
  ]);

  final names = markAnchorNames(p);
  String cls(String n) => '@mark_${n.replaceAll(RegExp('[^A-Za-z0-9_]'), '_')}';
  for (final n in names) {
    for (final g in p.glyphs) {
      final a = g.anchors['_$n'];
      if (a != null) sb.writeln('markClass ${g.name} ${anchor(g, a)} ${cls(n)};');
    }
  }
  if (names.isNotEmpty) sb.writeln();
  for (final onMarks in [false, true]) {
    feature(onMarks ? 'mkmk' : 'mark', [
      for (final n in names)
        ...switch ([
          for (final g in p.glyphs)
            if (g.anchors[n] != null && p.isMark(g) == onMarks)
              '  pos ${onMarks ? 'mark' : 'base'} ${g.name} ${anchor(g, g.anchors[n])} mark ${cls(n)};',
        ]) {
          [] => const <String>[],
          final rows => [
            'lookup ${onMarks ? 'mkmk' : 'mark'}_${cls(n).substring(6)} {',
            ...rows,
            '} ${onMarks ? 'mkmk' : 'mark'}_${cls(n).substring(6)};',
          ],
        },
    ]);
  }
  return sb.toString();
}
