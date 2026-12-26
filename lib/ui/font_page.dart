import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../core/presets.dart';
import 'app_state.dart';
import 'pixel_paint.dart';
import 'sizes_card.dart';
import 'widgets.dart';

class FontPage extends StatelessWidget {
  const FontPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth > 1000;
        const left = [_CharsetsCard(), _InfoCard()];
        const right = [_MetricsCard(), SizesCard(), _StyleCard(), _PaletteCard()];
        if (wide) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Column(children: left)),
                SizedBox(width: 16),
                Expanded(child: Column(children: right)),
              ],
            ),
          );
        }
        return ListView(padding: const EdgeInsets.all(12), children: [...left, ...right]);
      },
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.project.meta;
    Widget f(String label, String v, void Function(String) set, {int lines = 1, String? hint}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CommitField(
        label: label,
        value: v,
        hint: hint,
        maxLines: lines,
        onCommit: (x) {
          s.beginProjectEdit();
          set(x);
          s.touch();
        },
      ),
    );
    return SectionCard(
      title: 'Font info',
      help: 'family',
      subtitle: 'Stored in the font\'s name table and shown in font menus.',
      children: [
        f('Family name', m.family, (v) => m.family = v.trim().isEmpty ? 'Untitled' : v.trim()),
        f('Style', m.style, (v) => m.style = v.trim().isEmpty ? 'Regular' : v.trim(), hint: 'Regular, Bold, Italic…'),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              DropdownMenu<int>(
                label: const Text('Weight'),
                width: 180,
                initialSelection: m.weight,
                requestFocusOnTap: false,
                dropdownMenuEntries: [for (final e in weightNames.entries) DropdownMenuEntry(value: e.key, label: '${e.value} (${e.key})')],
                onSelected: (v) {
                  s.beginProjectEdit();
                  m.weight = v ?? 400;
                  // keep the style name in step while it is one of the standard four
                  if (const {'Regular', 'Bold', 'Italic', 'Bold Italic'}.contains(m.style)) {
                    m.style = [if (m.weight >= 700) 'Bold', if (m.italic) 'Italic'].join(' ');
                    if (m.style.isEmpty) m.style = 'Regular';
                  }
                  s.touch();
                },
              ),
              DropdownMenu<int>(
                label: const Text('Width'),
                width: 180,
                initialSelection: m.widthClass,
                requestFocusOnTap: false,
                dropdownMenuEntries: [
                  for (final (i, n) in const [
                    'Ultra condensed',
                    'Extra condensed',
                    'Condensed',
                    'Semi condensed',
                    'Normal',
                    'Semi expanded',
                    'Expanded',
                    'Extra expanded',
                    'Ultra expanded',
                  ].indexed)
                    DropdownMenuEntry(value: i + 1, label: n),
                ],
                onSelected: (v) {
                  s.beginProjectEdit();
                  m.widthClass = v ?? 5;
                  s.touch();
                },
              ),
            ],
          ),
        ),
        f('Version', m.version, (v) => m.version = v, hint: '1.000'),
        f('Designer', m.designer, (v) => m.designer = v),
        f('Copyright', m.copyright, (v) => m.copyright = v),
        f('License', m.license, (v) => m.license = v, lines: 2, hint: 'e.g. SIL Open Font License 1.1 / CC0 / All rights reserved'),
        f('URL', m.url, (v) => m.url = v),
        f('Vendor ID', m.vendor, (v) => m.vendor = v.trim(), hint: 'Up to 4 letters; also the foundry in BDF and PCF'),
        f('Description', m.description, (v) => m.description = v, lines: 2),
      ],
    );
  }
}

class _MetricsCard extends StatelessWidget {
  const _MetricsCard();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.project.metrics;
    void edit(void Function() f) {
      s.beginProjectEdit();
      f();
      s.touch();
    }

    return SectionCard(
      title: 'Metrics (pixels)',
      help: 'baseline',
      subtitle:
          'Pixel-perfect sizes for the outline fonts: ${m.height}px, ${m.height * 2}px, ${m.height * 3}px… '
          '(1 pixel = ${m.effectiveUnitsPerPixel} font units, ${m.unitsPerEm} units per em).',
      children: [
        IntStepper(
          label: 'Ascent (rows above baseline)',
          icon: Icons.vertical_align_top,
          value: m.baseline,
          min: 1,
          max: 128,
          onChanged: (v) => edit(() => s.project.setVertical(v, m.descent)),
        ),
        IntStepper(
          label: 'Descent (rows below baseline)',
          icon: Icons.vertical_align_bottom,
          value: m.descent,
          min: 0,
          max: 64,
          onChanged: (v) => edit(() => s.project.setVertical(m.baseline, v)),
        ),
        IntStepper(
          icon: Icons.title,
          label: 'Cap height',
          value: m.capHeight,
          min: 1,
          max: m.baseline,
          onChanged: (v) => edit(() => m.capHeight = v),
        ),
        IntStepper(
          icon: Icons.text_fields,
          label: 'x-height',
          value: m.xHeight,
          min: 1,
          max: m.baseline,
          onChanged: (v) => edit(() => m.xHeight = v),
        ),
        IntStepper(
          icon: Icons.format_line_spacing,
          label: 'Line gap',
          value: m.lineGap,
          min: 0,
          max: 64,
          onChanged: (v) => edit(() => m.lineGap = v),
        ),
        IntStepper(
          label: 'Letter spacing',
          icon: Icons.space_bar,
          value: m.spacing,
          min: -8,
          max: 32,
          tooltip: 'Added to each glyph\'s width to get its advance (unless the glyph has its own advance).',
          onChanged: (v) => edit(() => m.spacing = v),
        ),
        IntStepper(
          icon: Icons.width_normal,
          label: 'Default glyph width',
          value: m.defaultWidth,
          min: 1,
          max: 128,
          tooltip: 'Starting width of new glyphs, and the cell width when monospaced. Drawn glyphs set their own width automatically.',
          onChanged: (v) => edit(() => m.defaultWidth = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.format_italic),
          title: const Text('Italic / cursive style'),
          subtitle: const Text('Marks the font as italic (style flags, italic angle, slanted caret)'),
          value: s.project.meta.italic,
          onChanged: (v) => edit(() {
            s.project.meta.italic = v;
            if (v && m.slant == 0) m.slant = 3;
            if (v && s.project.meta.style == 'Regular') s.project.meta.style = 'Italic';
          }),
        ),
        IntStepper(
          label: 'Slant (rows per pixel, 0 = upright)',
          icon: Icons.text_rotation_angleup,
          value: m.slant,
          min: 0,
          max: 12,
          tooltip: 'Italic angle of the font and the step used by the Slant tool (Transform menu): 3 = 1 px right every 3 rows.',
          onChanged: (v) => edit(() => m.slant = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.view_week),
          title: const Text('Monospace'),
          subtitle: const Text('Every glyph advances by default width + spacing'),
          value: m.monospace,
          onChanged: (v) => edit(() => m.monospace = v),
        ),
        IntStepper(
          label: 'Units per pixel (0 = auto)',
          icon: Icons.high_quality,
          value: m.unitsPerPixel,
          min: 0,
          max: 512,
          tooltip: 'Resolution of the TTF/OTF outlines. Auto aims for ~2048 units per em.',
          onChanged: (v) => edit(() => m.unitsPerPixel = v),
        ),
      ],
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.project.render;
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Pixel style (outline fonts)',
      help: 'outline-font',
      subtitle: 'How each pixel becomes a vector shape in TTF/OTF/WOFF. Bitmap exports always use square pixels.',
      children: [
        SegmentedButton<PixelShape>(
          segments: const [
            ButtonSegment(value: PixelShape.square, label: Text('Square'), icon: Icon(Icons.crop_square)),
            ButtonSegment(value: PixelShape.circle, label: Text('Dot'), icon: Icon(Icons.circle_outlined)),
            ButtonSegment(value: PixelShape.rounded, label: Text('Round'), icon: Icon(Icons.rounded_corner)),
            ButtonSegment(value: PixelShape.diamond, label: Text('Diamond'), icon: Icon(Icons.diamond_outlined)),
          ],
          selected: {r.shape},
          onSelectionChanged: (v) {
            s.beginProjectEdit();
            r.shape = v.first;
            if (r.shape != PixelShape.square && r.pixelSize >= 0.999) r.pixelSize = 0.85;
            s.touch();
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('Pixel size'),
            Expanded(
              child: Slider(
                value: r.pixelSize,
                min: 0.3,
                max: 1,
                divisions: 14,
                label: '${(r.pixelSize * 100).round()}%',
                onChanged: (v) {
                  r.pixelSize = v;
                  s.touch();
                },
              ),
            ),
            Text('${(r.pixelSize * 100).round()}%'),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(12),
          color: scheme.surfaceContainerLowest,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: PixelText(project: s.project, text: 'Pixel Knight 123', scale: 4, ink: scheme.onSurface, revision: s.revision),
          ),
        ),
      ],
    );
  }
}

class _PaletteCard extends StatelessWidget {
  const _PaletteCard();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Colour palette',
      help: 'ink',
      subtitle:
          'Colour 1 is "ink": it follows the text colour. Other colours become COLR/CPAL colour layers in TTF/OTF '
          '(supported by browsers, Windows, Android, Unity TextMeshPro, Godot…) and real colours in PNG exports.',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 1; i < p.palette.length; i++)
              InkWell(
                onTap: i == 1
                    ? null
                    : () async {
                        final v = await promptText(context, 'Colour $i', initial: p.palette[i] ?? '', hint: '#rrggbb');
                        if (v == null || !RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(v.trim())) return;
                        s.beginProjectEdit();
                        p.palette[i] = v.trim().startsWith('#') ? v.trim() : '#${v.trim()}';
                        s.touch();
                      },
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: paletteColor(p, i, scheme.onSurface),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                    ),
                    Text(i == 1 ? 'ink' : '$i', style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            if (p.palette.length < pixelChars.length)
              IconButton.outlined(
                tooltip: 'Add colour',
                icon: const Icon(Icons.add),
                onPressed: () async {
                  final v = await promptText(context, 'New colour', hint: '#rrggbb');
                  if (v == null || !RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(v.trim())) return;
                  s.beginProjectEdit();
                  p.palette.add(v.trim().startsWith('#') ? v.trim() : '#${v.trim()}');
                  s.touch();
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _CharsetsCard extends StatefulWidget {
  const _CharsetsCard();
  @override
  State<_CharsetsCard> createState() => _CharsetsCardState();
}

class _CharsetsCardState extends State<_CharsetsCard> {
  bool _compose = true, _arabic = true, _icons = true;

  void _apply(AppState s, List<String> blocks) {
    s.beginProjectEdit();
    final r = applyBlocks(s.project, blocks, autoCompose: _compose, arabicForms: _arabic, iconLigatures: _icons);
    s.touch();
    toast(context, r.toString());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Languages & scripts',
      help: 'script',
      subtitle: 'Add every character a language needs in one click. Existing glyphs are never overwritten.',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final lp in languagePresets)
              ActionChip(
                avatar: Icon(
                  lp.blocks.every(p.presets.contains) ? Icons.check_circle : Icons.add_circle_outline,
                  size: 18,
                  color: lp.blocks.every(p.presets.contains) ? scheme.primary : null,
                ),
                label: Text(lp.name),
                onPressed: () => _apply(s, lp.blocks),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Individual Unicode blocks', style: t.titleSmall),
          children: [
            for (final b in charBlocks)
              Builder(
                builder: (_) {
                  final cps = b.codepoints;
                  final have = cps.where((c) => p.glyphForChar(c) != null).length;
                  final drawn = cps.where((c) {
                    final g = p.glyphForChar(c);
                    return g != null && !p.isEmpty(g);
                  }).length;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(b.name),
                    subtitle: Text('${cps.length} characters · $have in font · $drawn drawn · script ${b.script}${b.rtl ? ' · RTL' : ''}'),
                    trailing: have == cps.length
                        ? Icon(Icons.check, color: scheme.primary)
                        : TextButton.icon(
                            onPressed: () => _apply(s, [b.id]),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add'),
                          ),
                  );
                },
              ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          secondary: const Icon(Icons.layers),
          value: _compose,
          onChanged: (v) => setState(() => _compose = v!),
          title: const Text('Auto-build accented letters (é = e + ´) from base letters and combining marks'),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          secondary: const Icon(Icons.translate),
          value: _arabic,
          onChanged: (v) => setState(() => _arabic = v!),
          title: const Text('Create Arabic initial / medial / final forms (OpenType init/medi/fina)'),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          secondary: const Icon(Icons.sports_esports),
          value: _icons,
          onChanged: (v) => setState(() => _icons = v!),
          title: const Text('Game icons: type :heart:, :coin:, :btn_a: … to get the icon (ligatures)'),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.gesture),
              label: const Text('Make lowercase connect (baseline joins)'),
              onPressed: () {
                s.beginProjectEdit();
                var n = 0;
                for (var cp = 0x61; cp <= 0x7A; cp++) {
                  final g = p.glyphForChar(cp);
                  if (g == null) continue;
                  g.entry = Anchor(0, p.metrics.baseline - 1);
                  g.exit = Anchor(g.width - 1, p.metrics.baseline - 1);
                  n++;
                }
                s.touch();
                toast(
                  context,
                  'Added cursive entry/exit anchors to $n letters. Draw each letter so its stroke starts at the bottom-left pixel and ends at the bottom-right pixel.',
                );
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Rebuild all empty accented letters'),
              onPressed: () {
                s.beginProjectEdit();
                final n = autoComposeAccents(p);
                s.touch();
                toast(
                  context,
                  n == 0 ? 'Nothing to build: draw base letters and combining marks (U+0300…) first' : 'Built $n accented letters',
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
