import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/importers.dart' show suggestKerning;
import '../core/model.dart';
import '../core/presets.dart';
import 'app_state.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

const ligatureFeatures = {
  'liga': 'Standard ligatures (on by default)',
  'dlig': 'Discretionary ligatures (opt-in)',
  'rlig': 'Required ligatures (always on)',
  'calt': 'Contextual alternates (on by default)',
  'hlig': 'Historical ligatures (opt-in)',
};

final substitutionFeatures = {
  for (var i = 1; i <= 20; i++) 'ss${i.toString().padLeft(2, '0')}': 'Stylistic set $i',
  'salt': 'Stylistic alternates',
  'smcp': 'Small capitals',
  'c2sc': 'Capitals to small capitals',
  'case': 'Case-sensitive forms',
  'zero': 'Slashed zero',
  'tnum': 'Tabular figures',
  'onum': 'Old-style figures',
  'swsh': 'Swash',
  'titl': 'Titling',
  'isol': 'Arabic isolated form',
  'init': 'Arabic initial form',
  'medi': 'Arabic medial form',
  'fina': 'Arabic final form',
};

class TypographyPage extends StatelessWidget {
  const TypographyPage({super.key});
  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 4,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(icon: Icon(Icons.compare_arrows), text: 'Kerning'),
              Tab(icon: Icon(Icons.link), text: 'Ligatures'),
              Tab(icon: Icon(Icons.swap_horiz), text: 'Alternates'),
              Tab(icon: Icon(Icons.gesture), text: 'Contextual'),
            ],
          ),
          Expanded(child: TabBarView(children: [KerningTab(), LigaturesTab(), AlternatesTab(), ContextualTab()])),
        ],
      ),
    );
  }
}

String _label(Project p, String ref) {
  if (ref.startsWith('@')) return ref;
  final g = p.glyph(ref);
  if (g == null) return ref;
  return g.unicodes.isEmpty ? g.name : String.fromCharCode(g.unicodes.first);
}

// ---------------- Kerning ----------------
class KerningTab extends StatefulWidget {
  const KerningTab({super.key});
  @override
  State<KerningTab> createState() => _KerningTabState();
}

class _KerningTabState extends State<KerningTab> {
  final _l = TextEditingController(), _r = TextEditingController();
  int _value = -1;
  String _filter = '';

  void _add(AppState s) {
    final p = s.project;
    final l = resolveGlyphRef(p, _l.text), r = resolveGlyphRef(p, _r.text);
    if (l == null || r == null) {
      toast(context, 'Unknown glyph or @class', error: true);
      return;
    }
    s.beginProjectEdit();
    final existing = p.kerning.where((k) => k.left == l && k.right == r).firstOrNull;
    if (existing != null) {
      existing.value = _value;
    } else {
      p.kerning.insert(0, KernPair(l, r, _value));
    }
    s.touch();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final pairs = p.kerning.where((k) {
      if (_filter.isEmpty) return true;
      return _label(p, k.left).contains(_filter) ||
          _label(p, k.right).contains(_filter) ||
          '${_label(p, k.left)}${_label(p, k.right)}' == _filter;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Add kerning pair',
          subtitle:
              'Kerning adjusts the space between two specific glyphs (in pixels; negative = tighter). Use @name to kern a whole class.',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _l,
                    decoration: const InputDecoration(labelText: 'Left', hintText: 'A or @round', border: OutlineInputBorder()),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _r,
                    decoration: const InputDecoration(labelText: 'Right', hintText: 'V', border: OutlineInputBorder()),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: IntStepper(
                    icon: Icons.compare_arrows,
                    label: 'Value',
                    value: _value,
                    min: -64,
                    max: 64,
                    onChanged: (v) => setState(() => _value = v),
                  ),
                ),
                FilledButton.icon(onPressed: () => _add(s), icon: const Icon(Icons.add), label: const Text('Add / update')),
              ],
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (_) {
                final l = resolveGlyphRef(p, _l.text), r = resolveGlyphRef(p, _r.text);
                if (l == null || r == null || l.startsWith('@') || r.startsWith('@')) return const SizedBox();
                final preview = Project.fromJson(p.toJson());
                preview.kerning
                  ..clear()
                  ..add(KernPair(l, r, _value));
                final text = '${_label(p, l)}${_label(p, r)}';
                return Row(
                  children: [
                    Text('Before ', style: t.labelSmall),
                    PixelText(project: p, text: text, scale: 6, ink: scheme.onSurface, revision: s.revision, options: null),
                    const SizedBox(width: 24),
                    Text('After ', style: t.labelSmall),
                    PixelText(project: preview, text: text, scale: 6, ink: scheme.primary, revision: s.revision),
                  ],
                );
              },
            ),
          ],
        ),
        SectionCard(
          title: 'Auto-kerning',
          subtitle: 'Measures the pixel profiles of letter pairs and suggests negative kerning where the gap looks too wide (e.g. "To", "LT", "r.").',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Suggest for letters & punctuation'),
                  onPressed: () {
                    final set =
                        '${String.fromCharCodes(List.generate(26, (i) => 65 + i))}${String.fromCharCodes(List.generate(26, (i) => 97 + i))}.,:;-"\'';
                    final gs = set.runes.map(p.glyphForChar).whereType<Glyph>().where((g) => !p.isEmpty(g)).toList();
                    final sugg = suggestKerning(p, gs, targetGap: p.metrics.spacing, maxKern: (p.metrics.defaultWidth / 2).floor());
                    final have = p.kerning.map((k) => '${k.left}|${k.right}').toSet();
                    final fresh = sugg.where((k) => !have.contains('${k.left}|${k.right}')).toList();
                    if (fresh.isEmpty) {
                      toast(context, 'No new suggestions');
                      return;
                    }
                    s.beginProjectEdit();
                    p.kerning.insertAll(0, fresh);
                    s.touch();
                    toast(context, 'Added ${fresh.length} suggested pairs (review them below; undo with Ctrl+Z)');
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_sweep),
                  label: const Text('Remove all pairs'),
                  onPressed: p.kerning.isEmpty
                      ? null
                      : () async {
                          if (!await confirm(context, 'Remove all kerning?', '${p.kerning.length} pairs will be removed.')) return;
                          s.beginProjectEdit();
                          p.kerning.clear();
                          s.touch();
                        },
                ),
              ],
            ),
          ],
        ),
        const KernClassesCard(),
        SectionCard(
          title: 'Pairs (${p.kerning.length})',
          trailing: SizedBox(
            width: 160,
            child: TextField(
              decoration: const InputDecoration(isDense: true, hintText: 'Filter', prefixIcon: Icon(Icons.search, size: 18)),
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),
          children: [
            if (pairs.isEmpty) const Text('No kerning pairs yet.'),
            for (final k in pairs.take(400))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(width: 120, child: Text('${_label(p, k.left)}  ${_label(p, k.right)}', style: t.titleMedium)),
                    if (!k.left.startsWith('@') && !k.right.startsWith('@'))
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: PixelText(
                            project: p,
                            text: '${_label(p, k.left)}${_label(p, k.right)}',
                            scale: 3,
                            ink: scheme.onSurface,
                            revision: s.revision,
                          ),
                        ),
                      )
                    else
                      const Expanded(child: Text('class pair')),
                    SizedBox(
                      width: 170,
                      child: IntStepper(
                        label: '',
                        value: k.value,
                        min: -64,
                        max: 64,
                        onChanged: (v) {
                          s.beginProjectEdit();
                          k.value = v;
                          s.touch();
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        s.beginProjectEdit();
                        p.kerning.remove(k);
                        s.touch();
                      },
                    ),
                  ],
                ),
              ),
            if (pairs.length > 400) Text('… ${pairs.length - 400} more (use the filter)'),
          ],
        ),
      ],
    );
  }
}

class KernClassesCard extends StatelessWidget {
  const KernClassesCard({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    return SectionCard(
      title: 'Glyph classes',
      subtitle: 'Named groups of glyphs, e.g. @round = O C G Q. Use them as "@round" in kerning pairs and contextual rules.',
      children: [
        for (final e in p.kernClasses.entries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('@${e.key}'),
            subtitle: Text(e.value.map((n) => _label(p, n)).join(' ')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () async {
                    final r = await promptText(
                      context,
                      'Members of @${e.key}',
                      initial: e.value.map((n) => _label(p, n)).join(' '),
                      hint: 'Characters or glyph names, space separated',
                    );
                    if (r == null) return;
                    final members = _parseMembers(p, r);
                    s.beginProjectEdit();
                    p.kernClasses[e.key] = members;
                    s.touch();
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    s.beginProjectEdit();
                    p.kernClasses.remove(e.key);
                    p.kerning.removeWhere((k) => k.left == '@${e.key}' || k.right == '@${e.key}');
                    s.touch();
                  },
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('New class'),
            onPressed: () async {
              final name = await promptText(context, 'Class name', hint: 'round');
              if (name == null || name.trim().isEmpty || !context.mounted) return;
              final members = await promptText(context, 'Members of @${name.trim()}', hint: 'O C G Q');
              if (members == null) return;
              s.beginProjectEdit();
              p.kernClasses[sanitizeGlyphName(name.trim())] = _parseMembers(p, members);
              s.touch();
            },
          ),
        ),
      ],
    );
  }

  List<String> _parseMembers(Project p, String text) {
    final out = <String>[];
    for (final tok in text.trim().split(RegExp(r'\s+'))) {
      if (tok.isEmpty) continue;
      if (p.hasGlyph(tok)) {
        out.add(tok);
        continue;
      }
      for (final r in tok.runes) {
        final g = p.glyphForChar(r);
        if (g != null) out.add(g.name);
      }
    }
    return out.toSet().toList();
  }
}

// ---------------- Ligatures ----------------
class LigaturesTab extends StatefulWidget {
  const LigaturesTab({super.key});
  @override
  State<LigaturesTab> createState() => _LigaturesTabState();
}

class _LigaturesTabState extends State<LigaturesTab> {
  final _seq = TextEditingController(), _target = TextEditingController();
  String _feature = 'liga';

  void _add(AppState s) {
    final p = s.project;
    final comps = parseGlyphSequence(p, _seq.text);
    if (comps == null || comps.length < 2) {
      toast(context, 'Type at least two existing characters (e.g. fi, ->, :heart:)', error: true);
      return;
    }
    s.beginProjectEdit();
    String target;
    if (_target.text.trim().isNotEmpty) {
      final ref = resolveGlyphRef(p, _target.text);
      if (ref == null || ref.startsWith('@')) {
        toast(context, 'Target glyph not found (leave empty to create a new one)', error: true);
        return;
      }
      target = ref;
    } else {
      // create a new glyph pre-filled with the components side by side
      final h = p.metrics.height;
      final parts = comps.map((n) => p.resolve(p.glyph(n)!)).toList();
      var w = 0;
      for (var i = 0; i < parts.length; i++) {
        w += i == parts.length - 1 ? parts[i].width : p.advanceOf(p.glyph(comps[i])!);
      }
      final g = p.newGlyph(
        name: comps.map((n) => p.glyph(n)!.unicodes.isEmpty ? n : glyphLabelName(p.glyph(n)!)).join('_'),
        width: w.clamp(1, 256),
      );
      var x = 0;
      for (var i = 0; i < parts.length; i++) {
        final bv = parts[i];
        for (var y = 0; y < h; y++) {
          for (var xx = 0; xx < bv.width; xx++) {
            final v = bv.get(xx, y);
            if (v != 0) g.set(x + xx + bv.xOffset, y, h, v);
          }
        }
        x += p.advanceOf(p.glyph(comps[i])!);
      }
      p.addGlyph(g);
      target = g.name;
    }
    p.ligatures.add(Ligature(comps, target, _feature));
    s.selected = target;
    s.touch();
    toast(context, 'Ligature added. Edit glyph "$target" in the Glyphs tab.');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Add ligature',
          subtitle:
              'A ligature replaces a sequence of characters with one glyph: "fi" → ﬁ, "->" → →, ":heart:" → ♥ icon. '
              'Leave the target empty to create a new glyph pre-drawn from the parts.',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _seq,
                    decoration: const InputDecoration(
                      labelText: 'Sequence',
                      hintText: 'fi  or  ->  or  :key:',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const Icon(Icons.arrow_forward),
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _target,
                    decoration: const InputDecoration(labelText: 'Glyph (optional)', hintText: 'new glyph', border: OutlineInputBorder()),
                  ),
                ),
                DropdownButton<String>(
                  value: _feature,
                  items: [for (final e in ligatureFeatures.entries) DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}'))],
                  onChanged: (v) => setState(() => _feature = v!),
                ),
                FilledButton.icon(onPressed: () => _add(s), icon: const Icon(Icons.add), label: const Text('Add ligature')),
              ],
            ),
          ],
        ),
        SectionCard(
          title: 'Ligatures (${p.ligatures.length})',
          children: [
            if (p.ligatures.isEmpty) const Text('No ligatures yet.'),
            for (final l in p.ligatures)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 56,
                  height: 40,
                  child: p.glyph(l.glyph) == null
                      ? null
                      : GlyphThumb(project: p, glyph: p.glyph(l.glyph)!, revision: s.revision, ink: scheme.onSurface),
                ),
                title: Text('${l.components.map((n) => _label(p, n)).join()}  →  ${l.glyph}'),
                subtitle: Text(ligatureFeatures[l.feature] ?? l.feature),
                onTap: () {
                  s.selected = l.glyph;
                  s.touch(markDirty: false);
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButton<String>(
                      value: ligatureFeatures.containsKey(l.feature) ? l.feature : 'liga',
                      items: [for (final k in ligatureFeatures.keys) DropdownMenuItem(value: k, child: Text(k))],
                      onChanged: (v) {
                        s.beginProjectEdit();
                        l.feature = v!;
                        s.touch();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        s.beginProjectEdit();
                        p.ligatures.remove(l);
                        s.touch();
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

String glyphLabelName(Glyph g) {
  final cp = g.unicodes.first;
  if ((cp >= 0x30 && cp <= 0x39) || (cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A)) return String.fromCharCode(cp);
  return g.name;
}

// ---------------- Alternates / single substitutions ----------------
class AlternatesTab extends StatefulWidget {
  const AlternatesTab({super.key});
  @override
  State<AlternatesTab> createState() => _AlternatesTabState();
}

class _AlternatesTabState extends State<AlternatesTab> {
  final _from = TextEditingController(), _to = TextEditingController();
  String _feature = 'ss01';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Add alternate',
          subtitle:
              'Alternates swap one glyph for another when a feature is on: stylistic sets (ss01–ss20), small caps, slashed zero, '
              'Arabic positional forms… Leave the target empty to create a copy you can redraw.',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _from,
                    decoration: const InputDecoration(labelText: 'Glyph', hintText: 'a', border: OutlineInputBorder()),
                  ),
                ),
                const Icon(Icons.arrow_forward),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: _to,
                    decoration: const InputDecoration(
                      labelText: 'Alternate (optional)',
                      hintText: 'new copy',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                DropdownButton<String>(
                  value: _feature,
                  items: [
                    for (final e in substitutionFeatures.entries) DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}')),
                  ],
                  onChanged: (v) => setState(() => _feature = v!),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add alternate'),
                  onPressed: () {
                    final from = resolveGlyphRef(p, _from.text);
                    if (from == null || from.startsWith('@')) {
                      toast(context, 'Glyph not found', error: true);
                      return;
                    }
                    s.beginProjectEdit();
                    String to;
                    if (_to.text.trim().isEmpty) {
                      final src = p.glyph(from)!;
                      final g = p.newGlyph(name: '$from.$_feature', width: src.width);
                      g.pixels = Uint8List.fromList(p.resolve(src).pixels);
                      g.advance = src.advance;
                      g.xOffset = src.xOffset;
                      g.entry = src.entry?.copy();
                      g.exit = src.exit?.copy();
                      p.addGlyph(g);
                      to = g.name;
                    } else {
                      final ref = resolveGlyphRef(p, _to.text);
                      if (ref == null || ref.startsWith('@')) {
                        toast(context, 'Alternate glyph not found', error: true);
                        return;
                      }
                      to = ref;
                    }
                    p.substitutions.removeWhere((x) => x.from == from && x.feature == _feature);
                    p.substitutions.add(Substitution(from, to, _feature));
                    s.selected = to;
                    s.touch();
                    toast(context, 'Alternate "$to" added for $_feature');
                  },
                ),
              ],
            ),
          ],
        ),
        SectionCard(
          title: 'Alternates (${p.substitutions.length})',
          children: [
            if (p.substitutions.isEmpty) const Text('No alternates yet.'),
            for (final x in p.substitutions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 56,
                  height: 40,
                  child: p.glyph(x.to) == null
                      ? null
                      : GlyphThumb(project: p, glyph: p.glyph(x.to)!, revision: s.revision, ink: scheme.onSurface),
                ),
                title: Text('${_label(p, x.from)}  →  ${x.to}'),
                subtitle: Text('${x.feature} — ${substitutionFeatures[x.feature] ?? ''}'),
                onTap: () {
                  s.selected = x.to;
                  s.touch(markDirty: false);
                },
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    s.beginProjectEdit();
                    p.substitutions.remove(x);
                    s.touch();
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------- Contextual alternates (calt) ----------------
const contextFeatures = {
  'calt': 'Contextual alternates (on by default)',
  'rclt': 'Required contextual alternates (always on)',
  'clig': 'Contextual ligature-like forms (on by default)',
  'salt': 'Stylistic alternates (opt-in)',
  'swsh': 'Swash (opt-in)',
};

class ContextualTab extends StatefulWidget {
  const ContextualTab({super.key});
  @override
  State<ContextualTab> createState() => _ContextualTabState();
}

class _ContextualTabState extends State<ContextualTab> {
  final _before = TextEditingController(), _target = TextEditingController(), _after = TextEditingController();
  final _rep = TextEditingController(text: '.high');
  String _feature = 'calt';

  List<String>? _refs(Project p, String text) {
    final out = <String>[];
    for (final tok in text.trim().split(RegExp(r'\s+'))) {
      if (tok.isEmpty) continue;
      final r = resolveGlyphRef(p, tok);
      if (r == null) return null;
      out.add(r);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    String refs(List<String> l) => l.map((r) => _label(p, r)).join(' ');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Add contextual rule',
          subtitle:
              'Swap a glyph depending on its neighbours, e.g. for pixel cursive: after letters that exit high (@highExit), '
              'use the ".high" version that enters high. Use characters, glyph names or @classes (space separated). '
              'The replacement is a glyph, or a suffix like ".high" (a → a.high for every target that has one).',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _before,
                    decoration: const InputDecoration(labelText: 'After (optional)', hintText: '@highExit', border: OutlineInputBorder()),
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _target,
                    decoration: const InputDecoration(labelText: 'Glyph(s)', hintText: '@join or n', border: OutlineInputBorder()),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _after,
                    decoration: const InputDecoration(labelText: 'Before (optional)', hintText: 'o', border: OutlineInputBorder()),
                  ),
                ),
                const Icon(Icons.arrow_forward),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _rep,
                    decoration: const InputDecoration(labelText: 'Becomes', hintText: '.high or glyph', border: OutlineInputBorder()),
                  ),
                ),
                DropdownButton<String>(
                  value: _feature,
                  items: [for (final e in contextFeatures.entries) DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}'))],
                  onChanged: (v) => setState(() => _feature = v!),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add rule'),
                  onPressed: () {
                    final bt = _refs(p, _before.text), la = _refs(p, _after.text);
                    final target = resolveGlyphRef(p, _target.text);
                    var rep = _rep.text.trim();
                    if (bt == null || la == null || target == null || rep.isEmpty) {
                      toast(context, 'Unknown glyph or @class', error: true);
                      return;
                    }
                    if (!rep.startsWith('.')) {
                      final r = resolveGlyphRef(p, rep);
                      if (r == null || r.startsWith('@')) {
                        toast(context, 'Replacement glyph not found', error: true);
                        return;
                      }
                      rep = r;
                    }
                    final rule = ContextRule(backtrack: bt, target: target, lookahead: la, replacement: rep, feature: _feature);
                    if (p.contextMapping(rule).isEmpty) {
                      toast(
                        context,
                        'No target has a matching replacement glyph yet (create e.g. "n.high" first: Alternates tab or Duplicate).',
                        error: true,
                      );
                      return;
                    }
                    s.beginProjectEdit();
                    p.contextRules.add(rule);
                    s.touch();
                  },
                ),
              ],
            ),
          ],
        ),
        SectionCard(
          title: 'Rules (${p.contextRules.length}) — applied in order, first match wins',
          children: [
            if (p.contextRules.isEmpty) const Text('No contextual rules yet.'),
            for (final r in p.contextRules)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${r.backtrack.isEmpty ? '' : '${refs(r.backtrack)}  '}[ ${_label(p, r.target)} → ${r.replacement} ]${r.lookahead.isEmpty ? '' : '  ${refs(r.lookahead)}'}',
                ),
                subtitle: Text('${r.feature} · ${p.contextMapping(r).length} glyph(s) affected'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: p.contextRules.indexOf(r) == 0
                          ? null
                          : () {
                              s.beginProjectEdit();
                              final i = p.contextRules.indexOf(r);
                              p.contextRules
                                ..removeAt(i)
                                ..insert(i - 1, r);
                              s.touch();
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        s.beginProjectEdit();
                        p.contextRules.remove(r);
                        s.touch();
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
        const KernClassesCard(),
        SectionCard(
          title: 'Test',
          children: [
            Container(
              color: scheme.surfaceContainerLowest,
              padding: const EdgeInsets.all(12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: PixelText(project: p, text: s.previewText.split('\n').first, scale: 4, ink: scheme.onSurface, revision: s.revision),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
