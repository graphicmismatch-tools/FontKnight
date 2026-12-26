import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/sfnt.dart' show markAnchorNames;
import 'app_state.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

/// Where accents and vowel signs sit on letters (GPOS mark and mkmk).
class MarksTab extends StatefulWidget {
  const MarksTab({super.key});
  @override
  State<MarksTab> createState() => _MarksTabState();
}

class _MarksTabState extends State<MarksTab> {
  final _text = TextEditingController(text: 'x\u0301 q\u0308 m\u0303 g\u0302\u0301');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    final names = markAnchorNames(p);
    final marks = p.glyphs.where((g) => p.isMark(g) && !p.isEmpty(g)).length;
    final anchored = p.glyphs.where((g) => g.anchors.isNotEmpty).length;

    void place(bool replace) {
      s.beginProjectEdit();
      final n = autoAnchors(p, p.glyphs, replace: replace);
      s.touch();
      toast(context, n == 0 ? 'Every drawn letter and mark already has its anchors' : 'Placed anchors on $n glyphs');
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Accents and vowel signs on letters',
          help: 'mark-anchor',
          subtitle:
              'Ready-made letters such as é need nothing here. Anchors are for every other combination (x́, m̃), stacked accents, and '
              'Hebrew, Arabic, Thai and Devanagari signs: a mark\'s "_top" anchor lands on the letter\'s "top" anchor.',
          children: [
            if (marks == 0)
              const Text(
                'The font has no drawn combining marks yet. Add the "Combining marks" character set on the Font page and draw them first.',
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Place anchors automatically'),
                  onPressed: marks == 0 ? null : () => place(false),
                ),
                if (anchored > 0)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Redo all'),
                    onPressed: () async {
                      if (await confirm(context, 'Place every anchor again?', 'Positions you set by hand are replaced.')) place(true);
                    },
                  ),
                if (anchored > 0)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('Remove all'),
                    onPressed: () async {
                      if (!await confirm(context, 'Remove all mark anchors?', '$anchored glyphs have anchors.')) return;
                      s.beginProjectEdit();
                      for (final g in p.glyphs) {
                        g.anchors.clear();
                      }
                      s.touch();
                    },
                  ),
              ],
            ),
            for (final n in names)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.my_location),
                title: Text(n),
                subtitle: Text(
                  '${p.glyphs.where((g) => g.anchors.containsKey('_$n')).length} marks, '
                  '${p.glyphs.where((g) => g.anchors.containsKey(n) && !p.isMark(g)).length} letters',
                ),
                trailing: TextButton(
                  child: const Text('Show'),
                  onPressed: () => s.showGlyphs([
                    for (final g in p.glyphs)
                      if (g.anchors.containsKey('_$n') || g.anchors.containsKey(n)) g.name,
                  ]),
                ),
              ),
          ],
        ),
        SectionCard(
          title: 'Try it',
          subtitle: 'To move an anchor, select the glyph and use Mark anchors in its properties.',
          children: [
            TextField(
              controller: _text,
              decoration: const InputDecoration(labelText: 'Text', isDense: true, border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Padding(
                // room for stacked accents that rise above the line
                padding: EdgeInsets.only(top: p.metrics.height * 2.0),
                child: PixelText(project: p, text: _text.text, scale: 5, ink: scheme.onSurface, revision: s.revision),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
