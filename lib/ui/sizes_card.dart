import 'package:material_ui/material_ui.dart';

import '../core/bitmap_fonts.dart';
import '../core/model.dart';
import 'app_state.dart';
import 'file_io.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

/// The font at several hand-drawn pixel sizes (bitmap strikes).
class SizesCard extends StatelessWidget {
  const SizesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    final sizes = [p, ...p.strikes]..sort((a, b) => a.metrics.height.compareTo(b.metrics.height));

    Widget row(Project x) {
      final active = identical(x, p);
      final drawn = active ? p.glyphs.length : p.glyphs.where((g) => strikeGlyph(x, g) != null).length;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(active ? Icons.edit : Icons.photo_size_select_small, color: active ? scheme.primary : null),
        title: Text('${x.metrics.height} px${active ? '  (editing)' : ''}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(active ? 'The outlines of TTF, OTF and WOFF files come from this size' : '$drawn of ${p.glyphs.length} glyphs'),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: PixelText(project: x, text: 'AaBbGg 123', scale: 2, ink: scheme.onSurface, revision: s.revision, styled: false),
            ),
          ],
        ),
        trailing: active
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () {
                      s.beginProjectEdit();
                      s.swapProject(switchStrike(p, p.strikes.indexOf(x)));
                    },
                    child: const Text('Edit'),
                  ),
                  IconButton(
                    tooltip: 'Remove this size',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      s.beginProjectEdit();
                      p.strikes.remove(x);
                      s.touch();
                      toast(context, 'Removed the ${x.metrics.height} px size (undo to bring it back)');
                    },
                  ),
                ],
              ),
      );
    }

    return SectionCard(
      title: 'Pixel sizes',
      help: 'strike',
      subtitle:
          'Draw the same font at more than one size, for example 8 px for labels and 16 px for titles. OTB, FON and TTF with '
          'embedded bitmaps hold every size in one file; BDF and PCF export one file per size.',
      children: [
        for (final x in sizes) row(x),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(icon: const Icon(Icons.add), label: const Text('Add size'), onPressed: () => _add(context, s)),
            OutlinedButton.icon(
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Add from a bitmap font'),
              onPressed: () => _import(context, s),
            ),
          ],
        ),
      ],
    );
  }

  bool _taken(Project p, int h) => [p, ...p.strikes].any((x) => x.metrics.height == h);

  Future<void> _add(BuildContext context, AppState s) async {
    final p = s.project;
    var h = (p.metrics.height * 2).clamp(4, 127);
    var blank = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Add a pixel size'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IntStepper(label: 'Height in pixels', icon: Icons.height, value: h, min: 4, max: 127, onChanged: (v) => set(() => h = v)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start from the current drawings'),
                  subtitle: Text(
                    blank
                        ? 'Glyphs start blank'
                        : h % p.metrics.height == 0
                        ? 'Exact ${h ~/ p.metrics.height}× copy'
                        : 'Nearest-pixel scaling: expect to clean it up',
                  ),
                  value: !blank,
                  onChanged: (v) => set(() => blank = !v),
                ),
                if (_taken(p, h)) Text('The font already has a $h px size.', style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: _taken(p, h) ? null : () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    s.beginProjectEdit();
    p.strikes.add(resizedProject(p, h, blank: blank));
    s.touch();
  }

  Future<void> _import(BuildContext context, AppState s) async {
    final f = await FileIO.open(extensions: bitmapFontExtensions);
    if (f == null || !context.mounted) return;
    try {
      final all = loadFontFile(f.$1, f.$2);
      final add = <Project>[];
      for (final x in all) {
        if (!_taken(s.project, x.metrics.height) && !add.any((y) => y.metrics.height == x.metrics.height)) add.add(x);
      }
      if (add.isEmpty) {
        toast(context, 'The font already has ${all.length == 1 ? 'that size' : 'those sizes'}');
        return;
      }
      s.beginProjectEdit();
      s.project.strikes.addAll(add);
      s.touch();
      toast(context, 'Added ${add.map((x) => '${x.metrics.height} px').join(', ')}');
    } catch (e) {
      toast(context, errorText(e), error: true);
    }
  }
}
