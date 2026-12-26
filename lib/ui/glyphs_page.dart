import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/model.dart';
import '../core/presets.dart';
import '../core/unicode_data.dart';
import 'app_state.dart';
import 'batch_sheet.dart';
import 'editor_canvas.dart';
import 'help_page.dart';
import 'pixel_paint.dart';
import 'widgets.dart';

class GlyphsPage extends StatelessWidget {
  const GlyphsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 1100) {
          return const Row(
            children: [
              SizedBox(width: 300, child: GlyphBrowser()),
              VerticalDivider(width: 1),
              Expanded(child: EditorArea()),
              VerticalDivider(width: 1),
              SizedBox(width: 300, child: GlyphProperties()),
            ],
          );
        }
        if (c.maxWidth >= 700) {
          return const Row(
            children: [
              SizedBox(width: 250, child: GlyphBrowser()),
              VerticalDivider(width: 1),
              Expanded(child: EditorArea()),
            ],
          );
        }
        return const Column(
          children: [
            SizedBox(height: 92, child: GlyphBrowser(horizontal: true)),
            Divider(height: 1),
            Expanded(child: EditorArea()),
          ],
        );
      },
    );
  }
}

// ---------------- glyph browser ----------------
class GlyphBrowser extends StatefulWidget {
  final bool horizontal;
  const GlyphBrowser({super.key, this.horizontal = false});
  @override
  State<GlyphBrowser> createState() => _GlyphBrowserState();
}

class _GlyphBrowserState extends State<GlyphBrowser> {
  String _filter = '';
  String _block = 'all';
  bool _onlyEmpty = false;

  void _tap(AppState s, List<Glyph> shown, Glyph g) {
    final kb = HardwareKeyboard.instance;
    if (kb.isShiftPressed) {
      final a = shown.indexWhere((x) => x.name == s.selected), b = shown.indexOf(g);
      s.markAll([for (var i = a < 0 || a > b ? b : a; i <= (a > b ? a : b); i++) shown[i].name]);
    } else if (kb.isControlPressed || kb.isMetaPressed || s.marked.isNotEmpty) {
      s.toggleMark(g.name);
    } else {
      s.select(g.name);
    }
  }

  List<Glyph> _visible(AppState s) {
    final p = s.project;
    Iterable<Glyph> gs = p.glyphs;
    if (_block == 'unmapped') {
      gs = gs.where((g) => g.unicodes.isEmpty);
    } else if (_block != 'all') {
      final b = blockById(_block);
      if (b != null) {
        final set = b.codepoints.toSet();
        final names = gs.where((g) => g.unicodes.any(set.contains)).map((g) => g.name).toSet();
        // include derived glyphs (e.g. uni0628.init)
        gs = gs.where((g) => names.contains(g.name) || names.contains(g.name.split('.').first));
      }
    }
    if (_onlyEmpty) gs = gs.where((g) => p.isEmpty(g) && !g.unicodes.contains(0x20));
    final f = _filter.trim();
    if (f.isNotEmpty) {
      final lower = f.toLowerCase();
      gs = gs.where(
        (g) =>
            g.name.toLowerCase().contains(lower) ||
            g.unicodes.any((cp) => String.fromCharCode(cp) == f || cpLabel(cp).toLowerCase().contains(lower.replaceFirst('u+', ''))),
      );
    }
    return gs.toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final glyphs = _visible(s);
    final scheme = Theme.of(context).colorScheme;
    final blocks = s.project.presets.map(blockById).whereType<CharBlock>().toList();

    Widget tile(Glyph g) {
      final marked = s.marked.contains(g.name);
      final selected = marked || (s.marked.isEmpty && g.name == s.selected);
      final empty = s.project.isEmpty(g);
      return Tooltip(
        message: '${g.name}${g.unicodes.isEmpty ? '' : '  ${g.unicodes.map(cpLabel).join(' ')}'}',
        waitDuration: const Duration(milliseconds: 600),
        child: InkWell(
          onTap: () => _tap(s, glyphs, g),
          onLongPress: () => s.toggleMark(g.name),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            decoration: BoxDecoration(
              color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
            ),
            padding: const EdgeInsets.all(3),
            child: Column(
              children: [
                Expanded(
                  child: empty && g.unicodes.isNotEmpty && isBlankChar(g.unicodes.first)
                      ? Center(child: Icon(Icons.space_bar, color: scheme.onSurface.withValues(alpha: 0.35)))
                      : empty
                      ? Center(
                          child: Text(
                            g.unicodes.isEmpty ? '·' : glyphSymbol(g.unicodes.first),
                            style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.25), fontSize: 18),
                          ),
                        )
                      : GlyphThumb(project: s.project, glyph: g, revision: s.revision, ink: scheme.onSurface),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (marked) Icon(Icons.check, size: 12, color: scheme.primary),
                    Flexible(
                      child: Text(
                        g.unicodes.isEmpty ? g.name : glyphCaption(g.unicodes.first),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final filters = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: 'Find glyph',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'Filter by character set',
            icon: Icon(Icons.filter_list, color: _block != 'all' || _onlyEmpty ? scheme.primary : null),
            onSelected: (v) => setState(() {
              if (v == 'empty') {
                _onlyEmpty = !_onlyEmpty;
              } else {
                _block = v;
              }
            }),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'all', checked: _block == 'all', child: const Text('All glyphs')),
              for (final b in blocks) CheckedPopupMenuItem(value: b.id, checked: _block == b.id, child: Text(b.name)),
              CheckedPopupMenuItem(
                value: 'unmapped',
                checked: _block == 'unmapped',
                child: const Text('Unmapped (ligatures, alternates, forms)'),
              ),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(value: 'empty', checked: _onlyEmpty, child: const Text('Only empty glyphs (to do)')),
            ],
          ),
          IconButton(tooltip: 'Add glyph', icon: const Icon(Icons.add_box_outlined), onPressed: () => addGlyphDialog(context, s)),
        ],
      ),
    );

    if (widget.horizontal) {
      return Row(
        children: [
          if (s.marked.isEmpty)
            IconButton(tooltip: 'Add glyph', icon: const Icon(Icons.add_box_outlined), onPressed: () => addGlyphDialog(context, s))
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit ${s.marked.length} selected glyphs',
                  icon: Badge(label: Text('${s.marked.length}'), child: const Icon(Icons.checklist)),
                  onPressed: () => showBatchSheet(context, s),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Clear selection',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: s.clearMarks,
                ),
              ],
            ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(6),
              itemCount: glyphs.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(right: 4),
                child: SizedBox(width: 60, child: tile(glyphs[i])),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        filters,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s.marked.isEmpty ? '${glyphs.length} of ${s.project.glyphs.length} glyphs' : '${s.marked.length} selected',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                tooltip: 'Select every glyph shown (Ctrl-click or long-press a glyph to pick some)',
                icon: const Icon(Icons.select_all),
                onPressed: () => s.markAll(glyphs.map((g) => g.name)),
              ),
              if (s.marked.isNotEmpty) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  tooltip: 'Clear selection (Esc)',
                  icon: const Icon(Icons.deselect),
                  onPressed: s.clearMarks,
                ),
                TextButton(onPressed: () => showBatchSheet(context, s), child: const Text('Edit all')),
              ],
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 64,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 0.85,
            ),
            itemCount: glyphs.length,
            itemBuilder: (_, i) => tile(glyphs[i]),
          ),
        ),
      ],
    );
  }
}

Future<void> addGlyphDialog(BuildContext context, AppState s) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Add glyph'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: c,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Characters, U+XXXX code(s), or a glyph name', border: OutlineInputBorder()),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            const SizedBox(height: 8),
            const Text(
              'Examples:  ßŁŒ   (adds 3 glyphs)\nU+2665   or   U+E000-U+E00F   (code points / ranges)\nheart.big   (an unmapped glyph for ligatures or alternates)',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close), label: const Text('Cancel')),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, c.text), icon: const Icon(Icons.add), label: const Text('Add')),
      ],
    ),
  );
  if (r == null || r.trim().isEmpty || !context.mounted) return;
  final p = s.project;
  s.beginProjectEdit();
  final t = r.trim();
  final cps = <int>[];
  final rangeRe = RegExp(r'U\+([0-9A-Fa-f]{2,6})(?:\s*-\s*U\+([0-9A-Fa-f]{2,6}))?', caseSensitive: false);
  if (rangeRe.hasMatch(t)) {
    for (final m in rangeRe.allMatches(t)) {
      final a = int.parse(m.group(1)!, radix: 16);
      final b = m.group(2) == null ? a : int.parse(m.group(2)!, radix: 16);
      for (var cp = a; cp <= b && cp - a < 5000; cp++) {
        cps.add(cp);
      }
    }
  } else if (RegExp(r'^[A-Za-z_][A-Za-z0-9._]{1,}$').hasMatch(t) && t.runes.length > 1 && t.contains(RegExp(r'[._]'))) {
    final g = p.addGlyph(p.newGlyph(name: t));
    s.select(g.name);
    s.touch();
    return;
  } else {
    cps.addAll(t.runes.where((r) => r != 0x20 || t == ' '));
  }
  String? last;
  var added = 0;
  for (final cp in cps) {
    if (p.glyphForChar(cp) != null) {
      last = p.glyphForChar(cp)!.name;
      continue;
    }
    final g = p.addGlyph(p.newGlyph(unicodes: [cp]));
    last = g.name;
    added++;
  }
  autoComposeAccents(p, cps);
  if (last != null) s.selected = last;
  s.touch();
  if (context.mounted) toast(context, added == 0 ? 'Already in the font' : 'Added $added glyph${added == 1 ? '' : 's'}');
}

// ---------------- editor area ----------------
class EditorArea extends StatelessWidget {
  const EditorArea({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = s.glyph;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        const EditorToolbar(),
        const Divider(height: 1),
        Expanded(
          child: Container(
            color: scheme.surfaceContainerLowest,
            child: LayoutBuilder(
              builder: (context, c) {
                final view = Size(c.maxWidth - 24, c.maxHeight - 24);
                if (s.autoZoom && g != null) {
                  final adv = s.project.advanceOf(g);
                  final cols = [g.width, adv - g.xOffset, adv].reduce((a, b) => a > b ? a : b) + 2 * EditorCanvas.minPadX;
                  final rows = s.project.metrics.height + 2 * EditorCanvas.minPadY;
                  s.cellSize = (view.height / rows).clamp(6.0, view.width / cols).clamp(6.0, 64.0).floorToDouble();
                }
                return Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: EditorCanvas(viewport: view),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (g != null) _ContextStrip(glyph: g),
      ],
    );
  }
}

class _ContextStrip extends StatelessWidget {
  final Glyph glyph;
  const _ContextStrip({required this.glyph});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ch = glyph.unicodes.isEmpty ? null : String.fromCharCode(glyph.unicodes.first);
    String text;
    if (ch == null) {
      // unmapped: show the ligature input if any
      final lig = s.project.ligatures.where((l) => l.glyph == glyph.name).firstOrNull;
      text = lig == null ? '' : lig.components.map((n) => s.project.glyph(n)?.label ?? '').join();
      text = text.isEmpty ? '' : 'H$text H  o$text o';
    } else {
      final cp = glyph.unicodes.first;
      final upper = ch.toUpperCase() == ch && ch.toLowerCase() != ch;
      final digit = cp >= 0x30 && cp <= 0x39;
      final ctx = digit ? '0' : (upper ? 'H' : 'n');
      final ctx2 = digit ? '1' : (upper ? 'O' : 'o');
      text = '$ctx$ch$ctx$ch$ctx  $ctx2$ch$ctx2$ch$ctx2';
    }
    return Container(
      width: double.infinity,
      color: scheme.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text('In context  ', style: Theme.of(context).textTheme.labelSmall),
            if (text.isNotEmpty)
              PixelText(project: s.project, text: text, scale: 3, ink: scheme.onSurface, revision: s.revision)
            else
              Text('(unmapped glyph: use it in a ligature or alternate)', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class EditorToolbar extends StatelessWidget {
  const EditorToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final g = s.glyph;
    final compact = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      padding: const EdgeInsets.all(6),
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    // tool buttons shrink a little on narrow phones so all 11 fit in one row
    var toolSize = 40.0;
    Widget toolBtn(Tool t, IconData icon, String tip) => IconButton(
      tooltip: tip,
      isSelected: s.tool == t,
      iconSize: toolSize < 38 ? 21 : 24,
      style: compact
          .copyWith(fixedSize: WidgetStatePropertyAll(Size.square(toolSize)), minimumSize: WidgetStatePropertyAll(Size.square(toolSize)))
          .merge(
            IconButton.styleFrom(
              backgroundColor: s.tool == t ? scheme.primaryContainer : null,
              foregroundColor: s.tool == t ? scheme.onPrimaryContainer : null,
            ),
          ),
      icon: Icon(icon),
      onPressed: () {
        s.tool = t;
        s.touch(markDirty: false);
      },
    );

    List<Widget> buildTools() => [
      toolBtn(Tool.pencil, Icons.edit, 'Pencil (B) — right-click erases'),
      toolBtn(Tool.eraser, Icons.auto_fix_normal, 'Eraser (E)'),
      toolBtn(Tool.line, Icons.show_chart, 'Line (L)'),
      toolBtn(Tool.rect, Icons.crop_square, 'Rectangle (R)'),
      toolBtn(Tool.rectFill, Icons.square, 'Filled rectangle'),
      toolBtn(Tool.ellipse, Icons.circle_outlined, 'Ellipse (O)'),
      toolBtn(Tool.fill, Icons.format_color_fill, 'Fill (G)'),
      toolBtn(Tool.picker, Icons.colorize, 'Pick colour (I)'),
      toolBtn(Tool.move, Icons.open_with, 'Move pixels (M)'),
      toolBtn(Tool.entryAnchor, Icons.login, 'Cursive entry anchor: where the previous letter connects (tap again to remove)'),
      toolBtn(Tool.exitAnchor, Icons.logout, 'Cursive exit anchor: where the next letter connects'),
    ];

    final swatches = <Widget>[];
    for (var i = 1; i < s.project.palette.length; i++) {
      final c = paletteColor(s.project, i, scheme.onSurface);
      final sel = s.color == i;
      final name = i == 1 ? 'Ink (follows text colour)' : 'Colour ${s.project.palette[i]}';
      final onC = c.computeLuminance() > 0.5 ? Colors.black : Colors.white;
      swatches.add(
        Semantics(
          button: true,
          selected: sel,
          label: name,
          child: Tooltip(
            message: name,
            child: GestureDetector(
              onTap: () {
                s.color = i;
                if (s.tool == Tool.eraser) s.tool = Tool.pencil;
                s.touch(markDirty: false);
              },
              child: Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: c,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: sel ? scheme.primary : scheme.outlineVariant, width: sel ? 3 : 1),
                ),
                // selection is shown by a check mark too, not only by colour
                child: sel ? Icon(Icons.check, size: 15, color: onC) : (i == 1 ? Icon(Icons.text_fields, size: 14, color: onC) : null),
              ),
            ),
          ),
        ),
      );
    }

    final actions = [
      IconButton(
        tooltip: 'Mirror drawing (symmetry)',
        isSelected: s.mirrorX,
        icon: const Icon(Icons.flip),
        style: compact.merge(IconButton.styleFrom(backgroundColor: s.mirrorX ? scheme.tertiaryContainer : null)),
        onPressed: () {
          s.mirrorX = !s.mirrorX;
          s.touch(markDirty: false);
        },
      ),
      PopupMenuButton<Object>(
        tooltip: 'Transform, copy, paste',
        icon: const Icon(Icons.transform),
        onSelected: (v) {
          if (g == null) return;
          switch (v) {
            case final PixelTransform t:
              runTransform(context, s, [g], t);
            case 'copy':
              copyGlyphs(context, s);
            case 'paste':
              pasteGlyphs(context, s);
            case 'link':
              pasteGlyphs(context, s, reference: true);
          }
        },
        itemBuilder: (_) => [
          for (final (v, icon, label) in const [
            ('copy', Icons.copy, 'Copy glyph (Ctrl+C)'),
            ('paste', Icons.content_paste, 'Paste (Ctrl+V)'),
            ('link', Icons.link, 'Paste as reference'),
          ])
            PopupMenuItem(
              value: v,
              enabled: v == 'copy' || s.clipboard.isNotEmpty,
              child: ListTile(leading: Icon(icon), title: Text(label), dense: true, contentPadding: EdgeInsets.zero),
            ),
          const PopupMenuDivider(),
          for (final (t, icon, label) in transformMenu)
            PopupMenuItem(
              value: t,
              child: ListTile(leading: Icon(icon), title: Text(label), dense: true, contentPadding: EdgeInsets.zero),
            ),
        ],
      ),
      PopupMenuButton<String>(
        tooltip: 'View: grid, guides, zoom',
        icon: const Icon(Icons.visibility_outlined),
        onSelected: (v) {
          switch (v) {
            case 'grid':
              s.showGrid = !s.showGrid;
            case 'guides':
              s.showGuides = !s.showGuides;
            case 'in':
              s.autoZoom = false;
              s.cellSize = (s.cellSize * 1.25).clamp(6, 96);
            case 'out':
              s.autoZoom = false;
              s.cellSize = (s.cellSize / 1.25).clamp(6, 96);
            case 'fit':
              s.autoZoom = true;
            case 'help':
              openHelp(context, term: 'baseline');
              return;
          }
          s.touch(markDirty: false);
        },
        itemBuilder: (_) => [
          CheckedPopupMenuItem(value: 'grid', checked: s.showGrid, child: const Text('Grid')),
          CheckedPopupMenuItem(value: 'guides', checked: s.showGuides, child: const Text('Guides (baseline, x-height, advance)')),
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'in',
            child: ListTile(leading: Icon(Icons.zoom_in), title: Text('Zoom in'), subtitle: Text('Ctrl + scroll'), dense: true),
          ),
          const PopupMenuItem(
            value: 'out',
            child: ListTile(leading: Icon(Icons.zoom_out), title: Text('Zoom out'), dense: true),
          ),
          CheckedPopupMenuItem(value: 'fit', checked: s.autoZoom, child: const Text('Fit to window')),
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'help',
            child: ListTile(leading: Icon(Icons.help_outline), title: Text('What do the lines mean?'), dense: true),
          ),
        ],
      ),
      IconButton(style: compact, tooltip: 'Previous glyph ( [ )', icon: const Icon(Icons.chevron_left), onPressed: () => stepGlyph(s, -1)),
      IconButton(style: compact, tooltip: 'Next glyph ( ] )', icon: const Icon(Icons.chevron_right), onPressed: () => stepGlyph(s, 1)),
    ];

    Widget scroller(List<Widget> children) => ScrollConfiguration(
      // let mouse users drag the row too if it ever overflows
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: children),
      ),
    );

    return Material(
      color: scheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: LayoutBuilder(
          builder: (context, c) {
            // one row when everything fits, otherwise tools on top and colours + actions below
            const needed = 11 * 40 + 7 * 28 + 6 * 40 + 24;
            toolSize = (c.maxWidth / 11).clamp(32.0, 40.0).floorToDouble();
            final tools = buildTools();
            if (c.maxWidth >= needed) {
              return Row(
                children: [
                  ...tools,
                  const SizedBox(width: 8),
                  Expanded(child: scroller(swatches)),
                  ...actions,
                ],
              );
            }
            return Column(
              children: [
                Align(alignment: Alignment.centerLeft, child: scroller(tools)),
                Row(
                  children: [
                    Expanded(child: scroller(swatches)),
                    ...actions,
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Glyph properties in a bottom sheet (when the side panel is hidden).
void showGlyphPropertiesSheet(BuildContext context, AppState s) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => AppScope(
      state: s,
      child: SizedBox(height: MediaQuery.sizeOf(ctx).height * 0.7, child: const GlyphProperties()),
    ),
  );
}

/// Characters that are blank by design (spaces).
bool isBlankChar(int cp) => cp == 0x20 || cp == 0xA0 || cp == 0x3000 || (cp >= 0x2000 && cp <= 0x200B);

/// Visible stand-in for characters that draw nothing or only combine (space, marks).
String glyphSymbol(int cp) {
  if (isBlankChar(cp)) return '␣';
  if (cp < 0x20 || cp == 0x7F) return '·';
  if (cp >= 0x300 && cp <= 0x36F) return '◌${String.fromCharCode(cp)}';
  return String.fromCharCode(cp);
}

/// Short caption under a glyph tile: a name for invisible characters, else the character.
String glyphCaption(int cp) => switch (cp) {
  0x20 => 'space',
  0xA0 => 'nbsp',
  0x3000 => 'wide space',
  0x200B => 'zero width',
  _ => glyphSymbol(cp),
};

void stepGlyph(AppState s, int d) {
  final gs = s.project.glyphs;
  if (gs.isEmpty) return;
  final i = gs.indexWhere((g) => g.name == s.selected);
  s.select(gs[((i < 0 ? 0 : i) + d) % gs.length].name);
}

// ---------------- properties ----------------
class GlyphProperties extends StatelessWidget {
  const GlyphProperties({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = s.glyph;
    final p = s.project;
    if (g == null) return const SizedBox();
    final t = Theme.of(context).textTheme;
    final ligs = p.ligatures.where((l) => l.glyph == g.name).toList();
    final subsFrom = p.substitutions.where((x) => x.from == g.name).toList();
    final subsTo = p.substitutions.where((x) => x.to == g.name).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          g.unicodes.isEmpty
              ? g.name
              : isBlankChar(g.unicodes.first) || glyphSymbol(g.unicodes.first) == glyphCaption(g.unicodes.first)
              ? glyphCaption(g.unicodes.first)
              : '${glyphSymbol(g.unicodes.first)}  ${glyphCaption(g.unicodes.first)}',
          style: t.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          g.unicodes.isEmpty
              ? 'Unmapped glyph (ligature, alternate or form)'
              : '${g.unicodes.map(cpLabel).join(', ')} · glyph name ${g.name}',
          style: t.bodySmall,
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.width_normal),
          title: const Text('Automatic width'),
          subtitle: Text(
            p.metrics.monospace
                ? 'Off while the font is monospaced'
                : g.advance != null
                ? 'Off while the advance is set by hand'
                : 'Width follows the drawing: ${g.width} px + ${p.metrics.spacing} px spacing',
          ),
          value: p.usesAutoWidth(g),
          onChanged: p.metrics.monospace
              ? null
              : (v) {
                  s.beginGlyphEdit(g);
                  g.autoWidth = v;
                  if (v) {
                    g.advance = null;
                    p.autoFit(g);
                  }
                  s.touch();
                },
        ),
        IntStepper(
          label: 'Width (pixels)',
          icon: Icons.swap_horiz,
          value: g.width,
          min: 1,
          max: 256,
          tooltip: 'Changing this by hand turns automatic width off.',
          onChanged: (v) {
            s.beginGlyphEdit(g);
            g.autoWidth = false;
            p.setGlyphWidth(g, v);
            s.touch();
          },
        ),
        IntStepper(
          label: 'Advance ${g.advance == null ? '(auto)' : ''}',
          icon: Icons.keyboard_tab,
          value: p.advanceOf(g),
          min: 0,
          max: 512,
          tooltip: 'Horizontal distance to the next glyph. Auto = width + letter spacing.',
          onChanged: (v) {
            s.beginGlyphEdit(g);
            g.advance = v;
            s.touch();
          },
        ),
        IntStepper(
          label: 'X offset',
          icon: Icons.align_horizontal_left,
          value: g.xOffset,
          min: -64,
          max: 64,
          tooltip:
              'Blank space before the drawing (left side bearing). With automatic width the glyph starts at its first inked column, '
              'so use this to keep a gap on the left. Negative for combining marks or a "j" tail.',
          onChanged: (v) {
            s.beginGlyphEdit(g);
            g.xOffset = v;
            s.touch();
          },
        ),
        Wrap(
          spacing: 8,
          children: [
            if (!p.usesAutoWidth(g))
              TextButton.icon(
                icon: const Icon(Icons.fit_screen, size: 18),
                label: const Text('Trim to ink'),
                onPressed: () {
                  final bv = p.resolve(g);
                  if (bitmapBox(bv.pixels, bv.width, bv.height) == null) return;
                  s.beginGlyphEdit(g);
                  p.trimToInk(g);
                  s.touch();
                },
              ),
            if (g.advance != null)
              TextButton.icon(
                icon: const Icon(Icons.restart_alt, size: 18),
                label: const Text('Auto advance'),
                onPressed: () {
                  s.beginGlyphEdit(g);
                  g.advance = null;
                  p.autoFit(g);
                  s.touch();
                },
              ),
          ],
        ),
        const Divider(height: 24),
        Row(
          children: [
            Flexible(child: Text('Cursive connection', style: t.titleSmall)),
            const HelpButton('cursive'),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'For connected scripts (pixel cursive, Arabic): the next letter is placed so its entry pixel lands on this exit pixel. '
          'Use the entry/exit tools in the toolbar to place them.',
          style: t.bodySmall,
        ),
        for (final (label, a, isEntry) in [('Entry', g.entry, true), ('Exit', g.exit, false)])
          Row(
            children: [
              SizedBox(width: 56, child: Text(label)),
              Expanded(child: Text(a == null ? 'none' : 'column ${a.x}, row ${a.y} (${p.metrics.baseline - 1 - a.y} above baseline)')),
              if (a != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    s.beginGlyphEdit(g);
                    if (isEntry) {
                      g.entry = null;
                    } else {
                      g.exit = null;
                    }
                    s.touch();
                  },
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.horizontal_rule, size: 18),
              label: const Text('Baseline joins'),
              onPressed: () {
                s.beginGlyphEdit(g);
                g.entry = Anchor(0, p.metrics.baseline - 1);
                g.exit = Anchor(g.width - 1, p.metrics.baseline - 1);
                s.touch();
              },
            ),
            if (g.entry != null || g.exit != null)
              TextButton.icon(
                icon: const Icon(Icons.copy_all, size: 18),
                label: const Text('Copy to all lowercase'),
                onPressed: () async {
                  if (!await confirm(
                    context,
                    'Copy anchors?',
                    'Every a–z glyph gets the same entry/exit rows (exit column = its right edge).',
                  ))
                    return;
                  s.beginProjectEdit();
                  for (var cp = 0x61; cp <= 0x7A; cp++) {
                    final o = p.glyphForChar(cp);
                    if (o == null) continue;
                    o.entry = g.entry == null ? null : Anchor(g.entry!.x, g.entry!.y);
                    o.exit = g.exit == null ? null : Anchor(o.width - 1 - (g.width - 1 - g.exit!.x), g.exit!.y);
                  }
                  s.touch();
                },
              ),
          ],
        ),
        const Divider(height: 24),
        Row(
          children: [
            Flexible(child: Text('Mark anchors', style: t.titleSmall)),
            const HelpButton('mark-anchor'),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          p.isMark(g)
              ? 'This is a combining mark. Its "_top" anchor lands on the letter\'s "top" anchor; its own "top" carries a second mark.'
              : 'Where accents and vowel signs attach. A mark with a "_top" anchor lands on this letter\'s "top" anchor.',
          style: t.bodySmall,
        ),
        for (final e in g.anchors.entries)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(e.key),
            subtitle: Text(_anchorPlace(e.value, p.metrics.baseline)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Move: then tap a pixel in the editor',
                  isSelected: s.tool == Tool.markAnchor && s.anchorName == e.key,
                  icon: const Icon(Icons.my_location),
                  onPressed: () => _placeAnchor(context, s, e.key),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    s.beginGlyphEdit(g);
                    g.anchors.remove(e.key);
                    s.touch();
                  },
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('Place automatically'),
              onPressed: () {
                s.beginGlyphEdit(g);
                final n = autoAnchors(p, [g]);
                s.touch();
                if (n == 0) toast(context, 'Works for drawn letters and combining marks that lack an anchor');
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: const Text('Add anchor'),
              onPressed: () async {
                final r = await promptText(
                  context,
                  'Anchor name',
                  initial: p.isMark(g) ? '_top' : 'top',
                  hint: 'top, bottom … (start with _ on a mark)',
                );
                final n = r?.trim() ?? '';
                if (!context.mounted || r == null) return;
                if (!RegExp(r'^_?[A-Za-z][A-Za-z0-9]*$').hasMatch(n)) {
                  toast(context, 'Use letters and digits, with _ in front for a mark', error: true);
                  return;
                }
                _placeAnchor(context, s, n);
              },
            ),
          ],
        ),
        const Divider(height: 24),
        Row(
          children: [
            Flexible(child: Text('Onion skin / reference', style: t.titleSmall)),
            const HelpButton('onion-skin'),
          ],
        ),
        const SizedBox(height: 6),
        _GlyphPickerField(
          hint: 'Show another glyph faintly (e.g. o)',
          value: s.onionGlyph,
          onChanged: (n) {
            s.onionGlyph = n;
            s.touch(markDirty: false);
          },
        ),
        const Divider(height: 24),
        Row(
          children: [
            Flexible(child: Text('Components', style: t.titleSmall)),
            const HelpButton('component'),
          ],
        ),
        const SizedBox(height: 4),
        Text('Composite glyphs reuse other glyphs (e.g. é = e + ´) and update automatically when those change.', style: t.bodySmall),
        for (final c in g.components)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${p.glyph(c.glyph)?.label ?? c.glyph}  (${c.glyph})'),
            subtitle: Text('offset ${c.dx}, ${c.dy}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (icon, dx, dy) in [
                  (Icons.arrow_left, -1, 0),
                  (Icons.arrow_right, 1, 0),
                  (Icons.arrow_drop_up, 0, -1),
                  (Icons.arrow_drop_down, 0, 1),
                ])
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(icon),
                    onPressed: () {
                      s.beginGlyphEdit(g);
                      c.dx += dx;
                      c.dy += dy;
                      s.touch();
                    },
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    s.beginGlyphEdit(g);
                    g.components.remove(c);
                    s.touch();
                  },
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add component'),
              onPressed: () async {
                final r = await promptText(context, 'Add component', hint: 'Glyph or character, e.g. e  or  uni0301');
                if (r == null) return;
                final ref = resolveGlyphRef(p, r);
                if (ref == null || ref.startsWith('@') || ref == g.name) {
                  if (context.mounted) toast(context, 'Glyph not found', error: true);
                  return;
                }
                s.beginGlyphEdit(g);
                g.components.add(Component(ref, 0, 0));
                s.touch();
              },
            ),
            if (g.components.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.call_split, size: 18),
                label: const Text('Decompose'),
                onPressed: () {
                  s.beginGlyphEdit(g);
                  p.flatten(g);
                  s.touch();
                },
              ),
            if (g.unicodes.isNotEmpty && decompose(g.unicodes.first) != null)
              TextButton.icon(
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Auto-build accent'),
                onPressed: () {
                  s.beginGlyphEdit(g);
                  g.components.clear();
                  g.pixels.fillRange(0, g.pixels.length, 0);
                  final n = autoComposeAccents(p, [g.unicodes.first]);
                  s.touch();
                  if (n == 0) toast(context, 'Draw the base letter and the accent (combining mark) first.');
                },
              ),
          ],
        ),
        if (ligs.isNotEmpty || subsFrom.isNotEmpty || subsTo.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Typography', style: t.titleSmall),
          for (final l in ligs) Text('Ligature (${l.feature}): ${l.components.map((n) => p.glyph(n)?.label ?? n).join(' + ')}'),
          for (final x in subsFrom) Text('${x.feature}: becomes ${x.to}'),
          for (final x in subsTo) Text('${x.feature}: alternate of ${x.from}'),
        ],
        const Divider(height: 24),
        Text('Glyph', style: t.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.drive_file_rename_outline, size: 18),
              label: const Text('Rename'),
              onPressed: () async {
                final r = await promptText(context, 'Rename glyph', initial: g.name);
                if (r == null) return;
                s.beginProjectEdit();
                final old = g.name;
                if (p.renameGlyph(old, r)) {
                  s.selected = g.name;
                  s.touch();
                } else if (context.mounted) {
                  toast(context, 'Name already used or invalid', error: true);
                }
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.numbers, size: 18),
              label: const Text('Unicode'),
              onPressed: () async {
                final r = await promptText(
                  context,
                  'Unicode mapping',
                  initial: g.unicodes.map(cpLabel).join(' '),
                  hint: 'U+0041 U+0391 … (empty = unmapped)',
                );
                if (r == null) return;
                final cps = RegExp(r'[0-9A-Fa-f]{2,6}')
                    .allMatches(r.replaceAll(RegExp(r'U\+', caseSensitive: false), ' '))
                    .map((m) => int.parse(m.group(0)!, radix: 16))
                    .toList();
                s.beginGlyphEdit(g);
                g.unicodes = cps;
                p.reindex();
                s.touch();
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Duplicate'),
              onPressed: () {
                s.beginProjectEdit();
                final d = p.newGlyph(name: '${g.name}.alt', width: g.width);
                d.pixels = Uint8List.fromList(g.pixels);
                d.advance = g.advance;
                d.xOffset = g.xOffset;
                d.autoWidth = g.autoWidth;
                d.components = g.components.map((c) => Component(c.glyph, c.dx, c.dy)).toList();
                d.entry = g.entry?.copy();
                d.exit = g.exit?.copy();
                d.anchors = g.anchors.map((k, a) => MapEntry(k, a.copy()));
                p.addGlyph(d);
                s.selected = d.name;
                s.touch();
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('Copy from…'),
              onPressed: () async {
                final r = await promptText(context, 'Copy pixels from glyph', hint: 'Character or glyph name');
                if (r == null) return;
                final ref = resolveGlyphRef(p, r);
                final src = ref == null ? null : p.glyph(ref);
                if (src == null) {
                  if (context.mounted) toast(context, 'Glyph not found', error: true);
                  return;
                }
                s.beginGlyphEdit(g);
                final bv = p.resolve(src);
                g.width = bv.width;
                g.pixels = Uint8List.fromList(bv.pixels);
                g.components.clear();
                s.touch();
              },
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete'),
              onPressed: () async {
                if (!await confirm(
                  context,
                  'Delete ${g.name}?',
                  'Kerning, ligatures and components that use it are removed too.',
                  ok: 'Delete',
                ))
                  return;
                s.beginProjectEdit();
                final i = p.glyphs.indexOf(g);
                p.removeGlyph(g.name);
                s.selected = p.glyphs.isEmpty ? null : p.glyphs[(i).clamp(0, p.glyphs.length - 1)].name;
                s.touch();
              },
            ),
          ],
        ),
      ],
    );
  }
}

String _anchorPlace(Anchor a, int baseline) {
  final up = baseline - 1 - a.y;
  return 'column ${a.x}, ${up == 0 ? 'on the baseline' : '${up.abs()} ${up > 0 ? 'above' : 'below'} baseline'}';
}

/// Arm the anchor tool; the next tap in the editor places anchor [name].
void _placeAnchor(BuildContext context, AppState s, String name) {
  s
    ..anchorName = name
    ..tool = Tool.markAnchor
    ..touch(markDirty: false);
  toast(context, 'Tap a pixel in the editor to place "$name". Pick a drawing tool when done.');
}

class _GlyphPickerField extends StatelessWidget {
  final String hint;
  final String? value;
  final ValueChanged<String?> onChanged;
  const _GlyphPickerField({required this.hint, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Row(
      children: [
        Expanded(
          child: CommitField(
            label: 'Reference glyph',
            hint: hint,
            dense: true,
            value: value == null ? '' : (s.project.glyph(value!)?.label ?? value!),
            onCommit: (v) => onChanged(v.trim().isEmpty ? null : resolveGlyphRef(s.project, v)),
          ),
        ),
        if (value != null) IconButton(icon: const Icon(Icons.clear), onPressed: () => onChanged(null)),
      ],
    );
  }
}
