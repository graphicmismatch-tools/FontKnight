import 'package:material_ui/material_ui.dart';

import '../core/bitmap_fonts.dart';
import '../core/check.dart';
import 'app_state.dart';
import 'file_io.dart';
import 'widgets.dart';

/// Finds problems in the font, and compares it with another file.
class CheckCard extends StatefulWidget {
  const CheckCard({super.key});
  @override
  State<CheckCard> createState() => _CheckCardState();
}

class _CheckCardState extends State<CheckCard> {
  List<Issue>? _issues;
  int _revision = -1;
  (String, FontDiff)? _diff;

  void _run(AppState s) => setState(() {
    _issues = checkFont(s.project);
    _revision = s.revision;
  });

  Future<void> _compare(AppState s) async {
    final f = await FileIO.open(extensions: ['fontknight', 'json', ...bitmapFontExtensions]);
    if (f == null || !mounted) return;
    try {
      final sizes = loadFontFile(f.$1, f.$2);
      final h = s.project.metrics.height;
      final other = sizes.firstWhere((x) => x.metrics.height == h, orElse: () => sizes.first);
      setState(() => _diff = (f.$1, compareFonts(s.project, other)));
    } catch (e) {
      toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    // an edit since the last run: look again, so fixes and undo show at once
    if (_issues != null && _revision != s.revision) {
      _issues = checkFont(s.project);
      _revision = s.revision;
    }
    final issues = _issues;
    final diff = _diff;
    Widget show(List<String> glyphs) =>
        TextButton(onPressed: () => s.showGlyphs(glyphs.where(s.project.hasGlyph).toList()), child: const Text('Show'));
    Widget diffRow(String label, List<String> names, {bool here = true}) => ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text('${names.length} $label'),
      subtitle: Text(names.take(16).map((n) => here ? readableGlyph(s.project, n) : n).join('  ') + (names.length > 16 ? '  …' : '')),
      trailing: here ? show(names) : null,
    );

    return SectionCard(
      title: 'Check the font',
      subtitle: 'Finds blank glyphs, broken references, uneven digits, look-alike characters and more before you export.',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _run(s),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Find problems'),
            ),
            OutlinedButton.icon(
              onPressed: () => _compare(s),
              icon: const Icon(Icons.difference_outlined),
              label: const Text('Compare with a file'),
            ),
          ],
        ),
        if (issues != null && issues.isEmpty)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_outline, color: Colors.green),
            title: Text('No problems found'),
          ),
        for (final i in issues ?? const <Issue>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: switch (i.severity) {
              Severity.error => Icon(Icons.error_outline, color: scheme.error, semanticLabel: 'Error'),
              Severity.warning => const Icon(Icons.warning_amber, color: Colors.orange, semanticLabel: 'Warning'),
              Severity.info => Icon(Icons.info_outline, color: scheme.primary, semanticLabel: 'Note'),
            },
            title: Text(i.title),
            subtitle: Text(i.detail),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (i.glyphs.isNotEmpty) show(i.glyphs),
                if (i.fix != null)
                  TextButton(
                    onPressed: () {
                      s.beginProjectEdit();
                      i.fix!(s.project);
                      s.touch();
                    },
                    child: const Text('Fix'),
                  ),
              ],
            ),
          ),
        if (diff != null) ...[
          const Divider(height: 24),
          Row(
            children: [
              Expanded(child: Text('Compared with ${diff.$1}', style: Theme.of(context).textTheme.titleSmall)),
              IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _diff = null)),
            ],
          ),
          if (diff.$2.same) const Text('Same drawings and spacing.'),
          for (final m in diff.$2.metrics) Text(m),
          if (diff.$2.changed.isNotEmpty) diffRow('drawn or spaced differently', diff.$2.changed),
          if (diff.$2.onlyA.isNotEmpty) diffRow('only in this font', diff.$2.onlyA),
          if (diff.$2.onlyB.isNotEmpty) diffRow('only in the file', diff.$2.onlyB, here: false),
        ],
      ],
    );
  }
}
