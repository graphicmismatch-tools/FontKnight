import 'dart:convert';
import 'dart:io' show File;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/bitmap_export.dart';
import '../core/bitmap_fonts.dart';
import '../core/check.dart';
import '../core/fea.dart';
import '../core/importers.dart';
import '../core/model.dart';
import '../core/presets.dart';
import '../core/sfnt.dart';
import '../core/starter.dart';
import 'app_state.dart';
import 'check_card.dart';
import 'file_io.dart';
import 'widgets.dart';

String fileBase(Project p) {
  final s = p.meta.family.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  return s.isEmpty ? 'font' : s;
}

// ---------------- project actions (also used by the app bar) ----------------
Future<void> saveProject(BuildContext context, AppState s, {bool saveAs = false}) async {
  final bytes = Uint8List.fromList(utf8.encode(s.project.toJsonString()));
  try {
    // Android: the system picker can't overwrite a file it handed out, so "Save" keeps the
    // project in the app's own storage and "Save as" exports a copy anywhere.
    if (!saveAs && s.filePath == null && FileIO.projectsLiveInApp) {
      final dir = await FileIO.projectsDir();
      s.filePath = '${dir.path}/${fileBase(s.project)}.fontknight';
    }
    if (!saveAs && s.filePath != null) {
      await FileIO.writePath(s.filePath!, bytes);
      s.markSaved();
      if (context.mounted) {
        toast(context, FileIO.projectsLiveInApp ? 'Saved on this device (use Save as to export a copy)' : 'Saved ${s.filePath}');
      }
      return;
    }
    final where = await FileIO.save('${fileBase(s.project)}.fontknight', bytes, mime: 'application/json');
    if (where == null) return;
    if (!FileIO.projectsLiveInApp && (where.contains('/') || where.contains('\\'))) s.filePath = where;
    s.markSaved();
    if (context.mounted) toast(context, 'Saved $where');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save: $e', error: true);
  }
}

Future<void> openProject(BuildContext context, AppState s) async {
  if (s.dirty && !await confirm(context, 'Discard unsaved changes?', 'The current project has unsaved changes.', ok: 'Open anyway')) return;
  final f = await FileIO.openWithPath(extensions: ['fontknight', 'json', ...bitmapFontExtensions]);
  if (f == null || !context.mounted) return;
  try {
    final (name, bytes, path) = f;
    final p = joinSizes(loadFontFile(name, bytes));
    // remember where a project came from so Ctrl+S overwrites it (never a font file with JSON)
    s.replaceProject(p, path: RegExp(r'\.(fontknight|json)$', caseSensitive: false).hasMatch(name) ? path : null);
    if (context.mounted) toast(context, 'Opened $name (${p.glyphs.length} glyphs)');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not open: ${errorText(e)}', error: true);
  }
}

/// Open a project saved inside the app (Android).
Future<void> openAppProject(BuildContext context, AppState s, File f) async {
  if (s.dirty && !await confirm(context, 'Discard unsaved changes?', 'The current project has unsaved changes.', ok: 'Open anyway')) return;
  try {
    final p = Project.fromJsonString(await f.readAsString());
    s.replaceProject(p, path: f.path);
    if (context.mounted) toast(context, 'Opened ${p.meta.family}');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not open: $e', error: true);
  }
}

Future<void> newProjectDialog(BuildContext context, AppState s) async {
  if (s.dirty && !await confirm(context, 'Discard unsaved changes?', 'The current project has unsaved changes.', ok: 'Continue')) return;
  if (!context.mounted) return;
  const templates = [
    ('starter', 'Starter font (5×7 Latin, ready to edit)', 0, 0, 0, 0, 0),
    ('cursive', 'Pixel cursive demo (connected script: anchors + contextual alternates)', 0, 0, 0, 0, 0),
    ('tiny', 'Tiny 3×5 (height 7)', 7, 6, 3, 5, 3),
    ('classic', 'Classic 5×7 (height 9)', 9, 8, 4, 7, 5),
    ('8x8', '8×8 retro console', 8, 7, 5, 7, 7),
    ('8x16', '8×16 VGA terminal', 16, 12, 7, 10, 7),
    ('16', '16 px HD pixel', 16, 13, 7, 10, 9),
    ('24', '24 px large (CJK friendly)', 24, 20, 10, 15, 14),
    ('32', '32 px headline', 32, 26, 14, 20, 18),
  ];
  var lang = 'en';
  var tpl = 'starter';
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('New font'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Grid'),
                RadioGroup<String>(
                  groupValue: tpl,
                  onChanged: (v) => set(() => tpl = v!),
                  child: Column(
                    children: [for (final t in templates) RadioListTile<String>(dense: true, value: t.$1, title: Text(t.$2))],
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: lang,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Language / script preset', border: OutlineInputBorder()),
                  items: [
                    for (final l in languagePresets)
                      DropdownMenuItem(
                        value: l.id,
                        child: Text(l.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => set(() => lang = v!),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close), label: const Text('Cancel')),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.add), label: const Text('Create')),
        ],
      ),
    ),
  );
  if (r != true) return;
  final t = templates.firstWhere((x) => x.$1 == tpl);
  final Project p;
  if (tpl == 'starter') {
    p = createStarterProject();
  } else if (tpl == 'cursive') {
    p = createCursiveDemo();
  } else {
    p = Project();
    p.metrics
      ..height = t.$3
      ..baseline = t.$4
      ..xHeight = t.$5
      ..capHeight = t.$6
      ..defaultWidth = t.$7
      ..lineGap = (t.$3 / 8).ceil()
      ..spacing = 1;
  }
  final lp = languagePresets.firstWhere((l) => l.id == lang);
  applyBlocks(p, lp.blocks);
  s.replaceProject(p);
}

// ---------------- page ----------------
class FilesPage extends StatefulWidget {
  const FilesPage({super.key});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  int _scale = 1;
  BmFormat _bmFormat = BmFormat.text;
  bool _whiteInk = true;
  bool _busy = false;
  bool _embed = false;
  FonCharset _charset = FonCharset.windows1252;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, 'Failed: ${errorText(e)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveOne(String name, Uint8List bytes, String mime, [List<String> notes = const []]) async {
    final where = await FileIO.save(name, bytes, mime: mime);
    if (where != null && mounted) toast(context, ['Exported $where', ...notes].join('\n'));
  }

  Future<void> _saveMany(String zip, ExportBundle b) async {
    final where = await FileIO.saveMany(zip, b.files);
    if (where != null && mounted) toast(context, ['Exported ${b.files.length} files to $where', ...b.notes].join('\n'));
  }

  /// BDF and PCF hold one size each: one file, or one per size when there are several.
  Future<void> _savePerSize(Project p, String ext, String mime, Uint8List Function(Project) build) {
    final base = fileBase(p);
    if (p.strikes.isEmpty) return _saveOne('$base.$ext', build(p), mime);
    return _saveMany(
      '${base}_$ext.zip',
      ExportBundle({
        for (final x in [p, ...p.strikes])
          '$base-${x.metrics.height}.$ext': build(identical(x, p) ? x : (x.clone()..meta.fromJson(p.meta.toJson()))),
      }),
    );
  }

  Future<void> _merge(AppState s) async {
    final f = await FileIO.open(extensions: ['fontknight', 'json', ...bitmapFontExtensions]);
    if (f == null) return;
    final sizes = loadFontFile(f.$1, f.$2);
    final h = s.project.metrics.height;
    final other = sizes.firstWhere((x) => x.metrics.height == h, orElse: () => sizes.first);
    s.beginProjectEdit();
    final added = mergeFont(s.project, other);
    s.touch();
    if (!mounted) return;
    final now = s.project.metrics.height;
    toast(
      context,
      added.isEmpty
          ? 'Nothing to add: every glyph in ${f.$1} is already drawn here'
          : 'Added ${added.length} glyphs from ${f.$1}${now == h ? '' : '. Line height is now $now px'}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final base = fileBase(p);
    final ink = _whiteInk ? 0xffffffff : 0xff000000;

    Widget action(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: _busy ? null : onTap,
      trailing: const Icon(Icons.chevron_right),
    );

    final export = SectionCard(
      title: 'Export',
      help: 'outline-font',
      subtitle: 'Outline fonts work everywhere (Unity, Godot, Unreal, GameMaker, web, Android, iOS, desktop). Bitmap formats suit engines with sprite fonts.',
      children: [
        action(
          Icons.font_download,
          'TrueType font (.ttf)',
          'Universal. Kerning (GPOS + kern), ligatures & alternates (GSUB), colour (COLR/CPAL).',
          () {
            _run(() async {
              final f = buildFont(p, FontBuildOptions(includeBitmaps: _embed));
              await _saveOne('$base.ttf', f.bytes, 'font/ttf', f.warnings);
            });
          },
        ),
        action(Icons.font_download_outlined, 'OpenType CFF font (.otf)', 'PostScript outlines; same OpenType features as the TTF.', () {
          _run(() async {
            final f = buildFont(p, FontBuildOptions(format: OutlineFormat.cff, includeBitmaps: _embed));
            await _saveOne('$base.otf', f.bytes, 'font/otf', f.warnings);
          });
        }),
        action(Icons.public, 'Web font (.woff)', 'Compressed TTF for websites and HTML5 games.', () {
          _run(() async => _saveOne('$base.woff', buildWoff(buildFont(p)), 'font/woff'));
        }),
        SwitchListTile(
          secondary: const Icon(Icons.grid_on),
          title: const Text('Embed bitmaps in TTF and OTF'),
          subtitle: Text(
            'Adds the exact pixels for ${(([p, ...p.strikes].map((x) => x.metrics.height).toSet().toList()..sort()).map((h) => '$h px').join(', '))} '
            '(EBDT/EBLC), for Windows and FreeType programs. Game engines ignore them.',
          ),
          value: _embed,
          onChanged: (v) => setState(() => _embed = v),
        ),
        action(
          Icons.code,
          'Feature file (.fea)',
          'Kerning, ligatures, alternates, joins and mark positions as text for FontForge, Glyphs or fontmake.',
          () => _run(() => _saveOne('$base.fea', Uint8List.fromList(utf8.encode(buildFea(p))), 'text/plain')),
        ),
        const Divider(),
        Text('Bitmap exports', style: Theme.of(context).textTheme.titleSmall),
        Text(
          'Scale and ink colour apply to the BMFont and sprite sheet exports below; the format menu picks the BMFont flavour. The other formats are always 1:1.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 250,
              child: IntStepper(
                icon: Icons.zoom_in,
                label: 'Scale (× pixels)',
                tooltip: 'Each font pixel becomes this many image pixels.',
                value: _scale,
                min: 1,
                max: 16,
                onChanged: (v) => setState(() => _scale = v),
              ),
            ),
            SizedBox(
              width: 220,
              child: DropdownButton<BmFormat>(
                isExpanded: true,
                value: _bmFormat,
                items: const [
                  DropdownMenuItem(value: BmFormat.text, child: Text('BMFont text (.fnt)')),
                  DropdownMenuItem(value: BmFormat.xml, child: Text('BMFont XML (.fnt)')),
                  DropdownMenuItem(value: BmFormat.json, child: Text('BMFont JSON')),
                ],
                onChanged: (v) => setState(() => _bmFormat = v!),
              ),
            ),
            FilterChip(
              avatar: const Icon(Icons.palette_outlined, size: 18),
              showCheckmark: false,
              label: const Text('White ink (tintable)'),
              selected: _whiteInk,
              onSelected: (v) => setState(() => _whiteInk = v),
            ),
          ],
        ),
        action(
          Icons.grid_view,
          'BMFont (.fnt + .png atlas)',
          'AngelCode BMFont: Phaser, LibGDX, MonoGame, Godot, Defold, Cocos, Love2D, Unity (via importers).',
          () {
            _run(() => _saveMany('${base}_bmfont.zip', buildBmFont(p, BmFontOptions(scale: _scale, format: _bmFormat, inkColor: ink))));
          },
        ),
        action(
          Icons.apps,
          'Sprite sheet (.png + .json)',
          'Fixed grid of all glyphs plus metrics, kerning and ligature data for custom renderers.',
          () {
            _run(() => _saveMany('${base}_sheet.zip', buildSpriteSheet(p, SheetOptions(scale: _scale, inkColor: ink))));
          },
        ),
        action(
          Icons.text_snippet,
          'BDF bitmap font (.bdf)',
          'X11 / embedded / microcontrollers (u8g2, LVGL font converters).',
          () => _run(() => _savePerSize(p, 'bdf', 'application/x-font-bdf', (x) => Uint8List.fromList(utf8.encode(buildBdf(x))))),
        ),
        action(
          Icons.memory,
          'PCF bitmap font (.pcf)',
          'Compiled BDF for X11, SDL_ttf, pygame and other FreeType programs.',
          () => _run(() => _savePerSize(p, 'pcf', 'application/x-font-pcf', buildPcf)),
        ),
        action(
          Icons.terminal,
          'OpenType bitmap font (.otb)',
          'All sizes in one file, no outlines. For Linux terminals and desktops (Pango dropped BDF and PCF).',
          () => _run(() async {
            final f = buildFont(p, FontBuildOptions(bitmapOnly: true));
            await _saveOne('$base.otb', f.bytes, 'font/otf', f.warnings);
          }),
        ),
        action(
          Icons.window,
          'Windows bitmap font (.fon)',
          'All sizes in one file, one Windows or DOS character set. For Windows consoles, PuTTY, old games and DOS tools.',
          () => _run(() async {
            final notes = <String>[];
            await _saveOne('$base.fon', buildFon([p, ...p.strikes], charset: _charset, warnings: notes), 'application/octet-stream', notes);
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 56),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DropdownButton<FonCharset>(
              isExpanded: true,
              value: _charset,
              items: [for (final c in FonCharset.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (v) => setState(() => _charset = v!),
            ),
          ),
        ),
      ],
    );

    final imports = SectionCard(
      title: 'Import',
      subtitle: 'Start from existing material instead of drawing everything by hand.',
      children: [
        action(
          Icons.image,
          'Sprite sheet / font image (PNG, …)',
          'Slice a grid image into glyphs (keeps colours if you want).',
          () => _run(() => _importImage(s)),
        ),
        action(
          Icons.text_format,
          'Rasterize a TTF/OTF font',
          'Convert any outline font into pixels at a chosen size, then clean it up.',
          () => _run(() => _importFont(s)),
        ),
        action(
          Icons.description,
          'Bitmap font (BDF, PCF, FNT, FON, OTB, TTF)',
          'Opens it as a new project with every pixel size it holds. TTF and OTF need embedded bitmaps.',
          () => _run(() async {
            if (s.dirty &&
                !await confirm(context, 'Discard unsaved changes?', 'The current project has unsaved changes.', ok: 'Import anyway')) {
              return;
            }
            final f = await FileIO.open(extensions: bitmapFontExtensions);
            if (f == null) return;
            s.replaceProject(joinSizes(loadFontFile(f.$1, f.$2)));
            if (mounted) {
              toast(
                this.context,
                'Imported ${s.project.glyphs.length} glyphs${s.project.strikes.isEmpty ? '' : ' in ${s.project.strikes.length + 1} sizes'}',
              );
            }
          }),
        ),
        action(
          Icons.merge,
          'Merge another font',
          'Adds the glyphs this font lacks, with their kerning and ligatures. Your drawings stay.',
          () => _run(() => _merge(s)),
        ),
      ],
    );

    final project = SectionCard(
      title: 'Project',
      help: 'project-file',
      subtitle: s.filePath == null
          ? 'Not saved yet'
          : FileIO.projectsLiveInApp
          ? 'Saved on this device${s.dirty ? ' (unsaved changes)' : ''}'
          : '${s.filePath!}${s.dirty ? '  (unsaved changes)' : ''}',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => newProjectDialog(context, s),
              icon: const Icon(Icons.note_add),
              label: const Text('New'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => openProject(context, s),
              icon: const Icon(Icons.folder_open),
              label: const Text('Open'),
            ),
            FilledButton.icon(onPressed: () => saveProject(context, s), icon: const Icon(Icons.save), label: const Text('Save')),
            OutlinedButton.icon(
              onPressed: () => saveProject(context, s, saveAs: true),
              icon: const Icon(Icons.save_as),
              label: Text(FileIO.projectsLiveInApp ? 'Export copy' : 'Save as'),
            ),
          ],
        ),
        if (FileIO.projectsLiveInApp) const _AppProjects(),
        const SizedBox(height: 8),
        Text(
          'Projects are plain JSON (.fontknight): easy to diff and keep in version control next to your game.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, c) => c.maxWidth > 1000
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(children: [project, const CheckCard(), imports])),
                      const SizedBox(width: 16),
                      Expanded(child: export),
                    ],
                  ),
                )
              : ListView(padding: const EdgeInsets.all(12), children: [project, const CheckCard(), export, imports]),
        ),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x44000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }

  // ---------- image import ----------
  Future<void> _importImage(AppState s) async {
    final f = await FileIO.open(images: true);
    if (f == null) return;
    final codec = await ui.instantiateImageCodec(f.$2);
    final frame = await codec.getNextFrame();
    final img = frame.image;
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = RgbaImage(img.width, img.height, data!.buffer.asUint8List());
    if (!mounted) return;
    final opts = await showDialog<SheetImportOptions>(
      context: context,
      builder: (_) => _SheetImportDialog(image: img, rgba: rgba, project: s.project),
    );
    if (opts == null) return;
    s.beginProjectEdit();
    final n = importSpriteSheet(s.project, rgba, opts);
    s.touch();
    if (mounted) toast(context, 'Imported $n glyphs');
  }

  // ---------- font rasterization ----------
  Future<void> _importFont(AppState s) async {
    final f = await FileIO.open(extensions: ['ttf', 'otf', 'ttc']);
    if (f == null || !mounted) return;
    final family = 'FkImport${DateTime.now().microsecondsSinceEpoch}';
    await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(f.$2)))).load();
    if (!mounted) return;
    final p = s.project;
    var size = p.metrics.height.toDouble();
    var threshold = 128;
    var onlyEmpty = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Rasterize ${f.$1}'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Renders every character of your project with this font at the chosen pixel size, aligned to your baseline.'),
                const SizedBox(height: 12),
                Text('Font size: ${size.round()} px'),
                Slider(value: size, min: 4, max: 96, divisions: 92, onChanged: (v) => set(() => size = v)),
                Text('Threshold: $threshold (lower = bolder)'),
                Slider(value: threshold.toDouble(), min: 16, max: 240, onChanged: (v) => set(() => threshold = v.round())),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.check_box_outline_blank),
                  value: onlyEmpty,
                  onChanged: (v) => set(() => onlyEmpty = v!),
                  title: const Text('Only fill empty glyphs (keep what I drew)'),
                ),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'AaBbGg 0123 ÄÉ',
                    style: TextStyle(fontFamily: family, fontSize: size, color: Colors.black),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close), label: const Text('Cancel')),
            FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.grid_on), label: const Text('Rasterize')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    s.beginProjectEdit();
    final n = await rasterizeFontInto(p, family, size, threshold, onlyEmpty: onlyEmpty);
    s.touch();
    if (mounted) toast(context, 'Rasterized $n glyphs');
  }
}

/// Render characters with a loaded font family and convert them to pixel glyphs.
Future<int> rasterizeFontInto(Project p, String family, double size, int threshold, {bool onlyEmpty = true}) async {
  final h = p.metrics.height;
  final targets = p.glyphs.where((g) => g.unicodes.isNotEmpty && !g.unicodes.contains(0x20) && (!onlyEmpty || p.isEmpty(g))).toList();
  if (targets.isEmpty) return 0;
  const cols = 32;
  final painters = <TextPainter>[];
  var cellW = 1;
  for (final g in targets) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(g.unicodes.first),
        style: TextStyle(fontFamily: family, fontSize: size, color: const Color(0xff000000), height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painters.add(tp);
    final w = tp.width.ceil() + 2;
    if (w > cellW) cellW = w;
  }
  final rows = (targets.length / cols).ceil();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  for (var i = 0; i < targets.length; i++) {
    final tp = painters[i];
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final ox = (i % cols) * cellW.toDouble();
    final oy = (i ~/ cols) * h.toDouble();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(ox, oy, cellW.toDouble(), h.toDouble()));
    tp.paint(canvas, Offset(ox, oy + p.metrics.baseline - base));
    canvas.restore();
  }
  final img = await rec.endRecording().toImage(cols * cellW, rows * h);
  final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  for (var i = 0; i < targets.length; i++) {
    final w = painters[i].width.round().clamp(1, cellW);
    final ox = (i % cols) * cellW, oy = (i ~/ cols) * h;
    final cell = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final si = ((oy + y) * cols * cellW + ox + x) * 4;
        cell.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, data, si);
      }
    }
    final g = targets[i];
    rasterToGlyph(p, g, RgbaImage(w, h, cell), threshold);
    g.advance = null;
    // trim the right side to the ink, keeping the left bearing
    final b = bitmapBox(g.pixels, g.width, h);
    if (b != null && b.x1 + 1 < g.width) p.setGlyphWidth(g, b.x1 + 1);
  }
  p.reindex();
  return targets.length;
}

class _SheetImportDialog extends StatefulWidget {
  final ui.Image image;
  final RgbaImage rgba;
  final Project project;
  const _SheetImportDialog({required this.image, required this.rgba, required this.project});
  @override
  State<_SheetImportDialog> createState() => _SheetImportDialogState();
}

class _SheetImportDialogState extends State<_SheetImportDialog> {
  late SheetImportOptions o;
  late final TextEditingController _chars;

  @override
  void initState() {
    super.initState();
    final p = widget.project;
    final ascii = String.fromCharCodes(List.generate(95, (i) => 32 + i));
    final cols = 16;
    final cw = (widget.rgba.width / cols).floor().clamp(1, 256);
    final ch = p.metrics.height;
    o = SheetImportOptions(cellW: cw, cellH: ch, characters: ascii, baselineInCell: p.metrics.baseline)
      ..columns = cols
      ..mode = InkMode.alpha;
    _chars = TextEditingController(text: ascii);
  }

  @override
  Widget build(BuildContext context) {
    void set(void Function() f) => setState(f);
    final scale = (520 / widget.image.width).clamp(0.5, 8.0);
    return AlertDialog(
      title: const Text('Import sprite sheet'),
      content: SizedBox(
        width: 900,
        child: SingleChildScrollView(
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 540, maxHeight: 420),
                color: const Color(0xff808080),
                child: SingleChildScrollView(
                  child: CustomPaint(
                    size: Size(widget.image.width * scale, widget.image.height * scale),
                    painter: _SheetPainter(widget.image, o, scale, o.characters),
                  ),
                ),
              ),
              SizedBox(
                width: 300,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IntStepper(
                      icon: Icons.swap_horiz,
                      label: 'Cell width',
                      value: o.cellW,
                      min: 1,
                      max: 512,
                      onChanged: (v) => set(() => o.cellW = v),
                    ),
                    IntStepper(
                      icon: Icons.swap_vert,
                      label: 'Cell height',
                      value: o.cellH,
                      min: 1,
                      max: 512,
                      onChanged: (v) => set(() => o.cellH = v),
                    ),
                    IntStepper(
                      icon: Icons.view_column,
                      label: 'Columns (0 = auto)',
                      value: o.columns,
                      min: 0,
                      max: 512,
                      onChanged: (v) => set(() => o.columns = v),
                    ),
                    IntStepper(
                      icon: Icons.east,
                      label: 'Offset X',
                      value: o.offsetX,
                      min: 0,
                      max: 4096,
                      onChanged: (v) => set(() => o.offsetX = v),
                    ),
                    IntStepper(
                      icon: Icons.south,
                      label: 'Offset Y',
                      value: o.offsetY,
                      min: 0,
                      max: 4096,
                      onChanged: (v) => set(() => o.offsetY = v),
                    ),
                    IntStepper(
                      icon: Icons.space_bar,
                      label: 'Gap X',
                      value: o.gapX,
                      min: 0,
                      max: 64,
                      onChanged: (v) => set(() => o.gapX = v),
                    ),
                    IntStepper(icon: Icons.height, label: 'Gap Y', value: o.gapY, min: 0, max: 64, onChanged: (v) => set(() => o.gapY = v)),
                    IntStepper(
                      label: 'Baseline row in cell',
                      value: o.baselineInCell,
                      min: 0,
                      max: 512,
                      tooltip: 'Rows of the cell above the baseline (aligned to your font\'s baseline).',
                      onChanged: (v) => set(() => o.baselineInCell = v),
                    ),
                    DropdownButton<InkMode>(
                      value: o.mode,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(value: InkMode.alpha, child: Text('Ink = opaque pixels (transparent background)')),
                        DropdownMenuItem(value: InkMode.dark, child: Text('Ink = dark pixels (light background)')),
                        DropdownMenuItem(value: InkMode.light, child: Text('Ink = light pixels (dark background)')),
                      ],
                      onChanged: (v) => set(() => o.mode = v!),
                    ),
                    Text('Threshold ${o.threshold}'),
                    Slider(value: o.threshold.toDouble(), min: 1, max: 255, onChanged: (v) => set(() => o.threshold = v.round())),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.palette_outlined),
                      value: o.keepColors,
                      onChanged: (v) => set(() => o.keepColors = v!),
                      title: const Text('Keep colours (palette)'),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.content_cut),
                      value: o.trim,
                      onChanged: (v) => set(() => o.trim = v!),
                      title: const Text('Trim empty columns (proportional)'),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.find_replace),
                      value: o.replaceExisting,
                      onChanged: (v) => set(() => o.replaceExisting = v!),
                      title: const Text('Replace existing glyphs'),
                    ),
                    TextField(
                      controller: _chars,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Characters in sheet order', border: OutlineInputBorder()),
                      onChanged: (v) => set(() => o.characters = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), label: const Text('Cancel')),
        FilledButton.icon(onPressed: () => Navigator.pop(context, o), icon: const Icon(Icons.download), label: const Text('Import')),
      ],
    );
  }
}

class _SheetPainter extends CustomPainter {
  final ui.Image image;
  final SheetImportOptions o;
  final double scale;
  final String chars;
  _SheetPainter(this.image, this.o, this.scale, this.chars);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.none);
    final cols = o.columns > 0 ? o.columns : ((image.width - o.offsetX + o.gapX) ~/ (o.cellW + o.gapX)).clamp(1, 100000);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xccff00ff)
      ..strokeWidth = 1 / scale;
    final base = Paint()
      ..color = const Color(0xcc00ffff)
      ..strokeWidth = 1 / scale;
    final n = chars.runes.length;
    for (var i = 0; i < n; i++) {
      final x = o.offsetX + (i % cols) * (o.cellW + o.gapX).toDouble();
      final y = o.offsetY + (i ~/ cols) * (o.cellH + o.gapY).toDouble();
      if (y > image.height) break;
      canvas.drawRect(Rect.fromLTWH(x, y, o.cellW.toDouble(), o.cellH.toDouble()), stroke);
      canvas.drawLine(Offset(x, y + o.baselineInCell), Offset(x + o.cellW, y + o.baselineInCell), base);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SheetPainter old) => true;
}

/// Projects kept inside the app (Android), newest first.
class _AppProjects extends StatefulWidget {
  const _AppProjects();
  @override
  State<_AppProjects> createState() => _AppProjectsState();
}

class _AppProjectsState extends State<_AppProjects> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return FutureBuilder<List<File>>(
      // re-list after every save
      key: ValueKey(s.filePath),
      future: FileIO.listAppProjects(),
      builder: (context, snap) {
        final files = snap.data ?? const <File>[];
        if (files.isEmpty) return const SizedBox();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Text('On this device', style: Theme.of(context).textTheme.titleSmall),
            for (final f in files)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(f.path == s.filePath ? Icons.edit_note : Icons.description_outlined),
                title: Text(f.uri.pathSegments.last.replaceAll('.fontknight', '')),
                subtitle: Text(f.path == s.filePath ? 'Open now' : 'Changed ${_ago(f.lastModifiedSync())}'),
                onTap: f.path == s.filePath ? null : () => openAppProject(context, s, f),
                trailing: IconButton(
                  tooltip: 'Delete from this device',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      'Delete ${f.uri.pathSegments.last}?',
                      'This removes the project from this device.',
                      ok: 'Delete',
                    )) {
                      return;
                    }
                    await f.delete();
                    if (f.path == s.filePath) s.filePath = null;
                    setState(() {});
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }
}
