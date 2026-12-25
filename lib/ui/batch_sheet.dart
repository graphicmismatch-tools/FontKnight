import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/model.dart';
import 'app_state.dart';
import 'widgets.dart';

const transformMenu = <(PixelTransform, IconData, String)>[
  (PixelTransform.left, Icons.west, 'Shift left'),
  (PixelTransform.right, Icons.east, 'Shift right'),
  (PixelTransform.up, Icons.north, 'Shift up'),
  (PixelTransform.down, Icons.south, 'Shift down'),
  (PixelTransform.flipH, Icons.swap_horiz, 'Flip horizontally'),
  (PixelTransform.flipV, Icons.swap_vert, 'Flip vertically'),
  (PixelTransform.rotateCw, Icons.rotate_right, 'Rotate right 90°'),
  (PixelTransform.rotateCcw, Icons.rotate_left, 'Rotate left 90°'),
  (PixelTransform.rotate180, Icons.sync, 'Rotate 180°'),
  (PixelTransform.bold, Icons.format_bold, 'Embolden (+1 px)'),
  (PixelTransform.slant, Icons.format_italic, 'Slant (italicize)'),
  (PixelTransform.unslant, Icons.format_clear, 'Un-slant'),
  (PixelTransform.outline, Icons.border_outer, 'Add outline in current colour'),
  (PixelTransform.clear, Icons.delete_sweep, 'Clear'),
];

/// Glyphs whose pixels belong to other glyphs follow those, so transforms skip them.
void runTransform(BuildContext context, AppState s, List<Glyph> glyphs, PixelTransform t) {
  final own = glyphs.where((g) => g.components.isEmpty || g.pixels.any((v) => v != 0)).toList();
  if (own.isEmpty) {
    toast(context, 'These glyphs are built from other glyphs. PixelTransform those, or unlink the parts first.');
    return;
  }
  glyphs.length == 1 ? s.beginGlyphEdit(own.first) : s.beginProjectEdit();
  final failed = own.where((g) => !transformGlyph(s.project, g, t, color: s.color)).length;
  s.touch();
  if (failed > 0) toast(context, '$failed too wide to turn inside the line height');
}

void copyGlyphs(BuildContext context, AppState s) {
  final gs = s.targets;
  if (gs.isEmpty) return;
  s.clipboard = [for (final g in gs) GlyphClip.of(s.project, g)];
  s.touch(markDirty: false);
  toast(context, gs.length == 1 ? 'Copied ${gs.first.label}' : 'Copied ${gs.length} glyphs');
}

/// One copied glyph fills every selected glyph. Several go to the selected glyphs in order,
/// or, with one glyph selected, to it and the ones after it.
void pasteGlyphs(BuildContext context, AppState s, {bool reference = false}) {
  final clips = s.clipboard, p = s.project;
  if (clips.isEmpty) {
    toast(context, 'Nothing copied yet');
    return;
  }
  var to = s.targets;
  if (to.isEmpty) return;
  if (to.length == 1 && clips.length > 1) to = p.glyphs.skip(p.glyphs.indexOf(to.first)).take(clips.length).toList();
  s.beginProjectEdit();
  var n = 0;
  for (var i = 0; i < to.length && (clips.length == 1 || i < clips.length); i++) {
    final c = clips.length == 1 ? clips.first : clips[i];
    if (reference) {
      if (pasteReference(p, to[i], c.name)) n++;
    } else {
      pasteClip(p, to[i], c);
      n++;
    }
  }
  s.touch();
  toast(context, reference ? 'Linked $n glyph${n == 1 ? '' : 's'}: they follow the original' : 'Pasted into $n glyph${n == 1 ? '' : 's'}');
}

/// Everything that can be done to the selected glyphs at once.
void showBatchSheet(BuildContext context, AppState s) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) => AppScope(
    state: s,
    child: SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.75,
      // a messenger of its own, so messages appear on the sheet and not behind it
      child: const ScaffoldMessenger(
        child: Scaffold(backgroundColor: Colors.transparent, body: _BatchSheet()),
      ),
    ),
  ),
);

class _BatchSheet extends StatelessWidget {
  const _BatchSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final gs = s.targets;
    final t = Theme.of(context).textTheme;
    void each(void Function(Glyph g) f) {
      s.beginProjectEdit();
      gs.forEach(f);
      s.touch();
    }

    Future<void> ask(String title, String hint, void Function(Glyph g, int v) f) async {
      final r = await promptText(context, title, hint: hint);
      final v = r == null ? null : parseIntLoose(r);
      if (v == null || v.abs() > 256) {
        if (r != null && context.mounted) toast(context, 'Type a whole number of pixels', error: true);
        return;
      }
      each((g) => f(g, v));
    }

    Widget chip(IconData icon, String label, VoidCallback? onTap) =>
        ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: onTap);
    Widget group(String title, List<Widget> chips) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ),
    );

    final mono = p.metrics.monospace;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(gs.length == 1 ? 'Glyph ${gs.first.label}' : '${gs.length} glyphs selected', style: t.titleMedium),
        Text(
          '${gs.take(24).map((g) => g.label).join(' ')}${gs.length > 24 ? ' …' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodySmall,
        ),
        group('Edit', [
          chip(Icons.copy, 'Copy', () => copyGlyphs(context, s)),
          chip(Icons.content_paste, 'Paste', s.clipboard.isEmpty ? null : () => pasteGlyphs(context, s)),
          chip(Icons.link, 'Paste as reference', s.clipboard.isEmpty ? null : () => pasteGlyphs(context, s, reference: true)),
          chip(Icons.call_split, 'Unlink references', gs.any((g) => g.components.isNotEmpty) ? () => each(p.flatten) : null),
          chip(Icons.undo, 'Undo', s.canUndo ? s.undo : null),
        ]),
        group('Transform', [for (final (tr, icon, label) in transformMenu) chip(icon, label, () => runTransform(context, s, gs, tr))]),
        group('Spacing', [
          chip(
            Icons.keyboard_tab,
            'Set advance…',
            mono ? null : () => ask('Advance width in pixels', 'e.g. 6', (g, v) => setAdvance(p, g, v)),
          ),
          chip(
            Icons.align_horizontal_left,
            'Set space before…',
            () => ask('Blank pixels before the drawing', 'e.g. 0', (g, v) => setBearings(p, g, left: v)),
          ),
          chip(
            Icons.align_horizontal_right,
            'Set space after…',
            mono ? null : () => ask('Blank pixels after the drawing', 'e.g. 1', (g, v) => setBearings(p, g, right: v)),
          ),
          chip(Icons.align_horizontal_center, 'Centre in advance', () => each((g) => centerInAdvance(p, g))),
          chip(
            Icons.width_normal,
            'Automatic width',
            mono
                ? null
                : () => each((g) {
                    g
                      ..advance = null
                      ..xOffset = 0
                      ..autoWidth = true;
                    p.autoFit(g);
                  }),
          ),
        ]),
        group('Marks', [
          chip(Icons.my_location, 'Place accent anchors', () {
            s.beginProjectEdit();
            final n = autoAnchors(p, gs);
            s.touch();
            toast(context, n == 0 ? 'No drawn letters or marks without anchors here' : 'Placed anchors on $n glyph${n == 1 ? '' : 's'}');
          }),
        ]),
        group('Remove', [
          chip(Icons.delete_outline, 'Delete ${gs.length == 1 ? 'glyph' : '${gs.length} glyphs'}', () async {
            if (!await confirm(
              context,
              'Delete ${gs.length} glyph${gs.length == 1 ? '' : 's'}?',
              'Kerning, ligatures and components that use them are removed too.',
              ok: 'Delete',
            )) {
              return;
            }
            s.beginProjectEdit();
            for (final n in gs.map((g) => g.name).toList()) {
              p.removeGlyph(n);
            }
            s.marked.clear();
            s.selected = p.glyphs.isEmpty ? null : p.glyphs.first.name;
            s.touch();
            if (context.mounted) Navigator.pop(context);
          }),
        ]),
      ],
    );
  }
}
