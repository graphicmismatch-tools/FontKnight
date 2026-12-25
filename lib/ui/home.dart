import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'batch_sheet.dart';
import 'files_page.dart';
import 'font_page.dart';
import 'glyphs_page.dart';
import 'preview_page.dart';
import 'typography_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _Dest {
  final IconData icon, selectedIcon;
  final String label;
  final Widget page;
  const _Dest(this.icon, this.selectedIcon, this.label, this.page);
}

const _dests = [
  _Dest(Icons.grid_on_outlined, Icons.grid_on, 'Glyphs', GlyphsPage()),
  _Dest(Icons.tune_outlined, Icons.tune, 'Font', FontPage()),
  _Dest(Icons.text_fields_outlined, Icons.text_fields, 'Typography', TypographyPage()),
  _Dest(Icons.visibility_outlined, Icons.visibility, 'Preview', PreviewPage()),
  _Dest(Icons.folder_outlined, Icons.folder, 'Files', FilesPage()),
];

class _HomePageState extends State<HomePage> {
  int _index = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // desktop: closing the window asks first when there is unsaved work
      onExitRequested: _onExitRequested,
      // mobile: the OS may kill a backgrounded app; keep a recovery copy
      onHide: () => AppScope.read(context).writeRecoveryNow(),
      onPause: () => AppScope.read(context).writeRecoveryNow(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppScope.read(context).showPage = (i) => setState(() => _index = i);
      _offerRecovery();
    });
    // App-wide, so shortcuts keep working whatever has focus (e.g. after leaving a text box).
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  // Set on every build: the shortcuts for the current page.
  Map<ShortcutActivator, VoidCallback> _global = const {}, _editing = const {};

  bool _handleKey(KeyEvent e) {
    if (e is KeyUpEvent || !mounted) return false;
    // a dialog or sheet is on top: leave keys to it
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    final kb = HardwareKeyboard.instance;
    for (final entry in _global.entries) {
      if (entry.key.accepts(e, kb)) {
        entry.value();
        return true;
      }
    }
    if (_typing()) return false;
    for (final entry in _editing.entries) {
      if (entry.key.accepts(e, kb)) {
        entry.value();
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<ui.AppExitResponse> _onExitRequested() async {
    final s = AppScope.read(context);
    if (!s.dirty) return ui.AppExitResponse.exit;
    final r = await _askUnsaved();
    if (r == _Unsaved.cancel) return ui.AppExitResponse.cancel;
    if (r == _Unsaved.save) {
      if (!mounted) return ui.AppExitResponse.cancel;
      await saveProject(context, s);
      if (s.dirty) return ui.AppExitResponse.cancel; // save was cancelled or failed
    }
    return ui.AppExitResponse.exit;
  }

  Future<_Unsaved> _askUnsaved() async {
    final r = await showDialog<_Unsaved>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('Save changes before leaving?'),
        content: const Text('Your font has changes that are not saved yet.'),
        actions: [
          TextButton.icon(onPressed: () => Navigator.pop(ctx, _Unsaved.cancel), icon: const Icon(Icons.close), label: const Text('Cancel')),
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, _Unsaved.discard),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Don\'t save'),
          ),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, _Unsaved.save), icon: const Icon(Icons.save), label: const Text('Save')),
        ],
      ),
    );
    return r ?? _Unsaved.cancel;
  }

  Future<void> _offerRecovery() async {
    final s = AppScope.read(context);
    if (!s.recoveryEnabled) return;
    final rec = await AppState.readRecovery();
    if (rec == null || !mounted) return;
    final (project, path, savedAt) = rec;
    final ago = savedAt == null ? '' : ' from ${savedAt.toLocal().toString().substring(0, 16)}';
    final restore = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.restore),
        title: const Text('Restore unsaved work?'),
        content: Text('FontKnight closed with unsaved changes to "${project.meta.family}"$ago.'),
        actions: [
          TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.delete_outline), label: const Text('Discard')),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.restore), label: const Text('Restore')),
        ],
      ),
    );
    if (restore == true) {
      s.replaceProject(project, path: path, dirty: true);
    } else {
      s.markSaved();
    }
  }

  /// True while the user is typing in a text field: plain-key shortcuts must not fire.
  static bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 700;
    // the glyph page shows properties in a side panel only when the body is >= 1100 px
    final propertiesHidden = (wide ? width - 81 : width) < 1100;
    final title = '${s.project.meta.family}${s.dirty ? ' •' : ''}';

    // Shortcuts that also work while typing (file commands).
    final global = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => saveProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => saveProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => openProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyO, meta: true): () => openProject(context, s),
    };
    // Shortcuts that are left to the text field while typing (it has its own undo).
    final editing = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true): s.undo,
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): s.undo,
      const SingleActivator(LogicalKeyboardKey.keyY, control: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.slash, shift: true): () => showShortcutsSheet(context),
      const CharacterActivator('?'): () => showShortcutsSheet(context),
    };
    if (_index == 0) {
      void tool(Tool t) {
        s.tool = t;
        s.touch(markDirty: false);
      }

      editing.addAll({
        const SingleActivator(LogicalKeyboardKey.keyB): () => tool(Tool.pencil),
        const SingleActivator(LogicalKeyboardKey.keyE): () => tool(Tool.eraser),
        const SingleActivator(LogicalKeyboardKey.keyL): () => tool(Tool.line),
        const SingleActivator(LogicalKeyboardKey.keyR): () => tool(Tool.rect),
        const SingleActivator(LogicalKeyboardKey.keyO): () => tool(Tool.ellipse),
        const SingleActivator(LogicalKeyboardKey.keyG): () => tool(Tool.fill),
        const SingleActivator(LogicalKeyboardKey.keyI): () => tool(Tool.picker),
        const SingleActivator(LogicalKeyboardKey.keyM): () => tool(Tool.move),
        for (final meta in [false, true]) ...{
          SingleActivator(LogicalKeyboardKey.keyC, control: !meta, meta: meta): () => copyGlyphs(context, s),
          SingleActivator(LogicalKeyboardKey.keyV, control: !meta, meta: meta): () => pasteGlyphs(context, s),
          SingleActivator(LogicalKeyboardKey.keyV, control: !meta, meta: meta, shift: true): () => pasteGlyphs(context, s, reference: true),
          SingleActivator(LogicalKeyboardKey.keyA, control: !meta, meta: meta): () => s.markAll(s.project.glyphs.map((g) => g.name)),
        },
        const SingleActivator(LogicalKeyboardKey.escape): s.clearMarks,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => stepGlyph(s, -1),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => stepGlyph(s, 1),
      });
    }

    _global = global;
    _editing = editing;

    final appBar = AppBar(
      title: Row(
        children: [
          const _Logo(),
          const SizedBox(width: 10),
          Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        if (propertiesHidden && _index == 0 && s.glyph != null)
          IconButton(tooltip: 'Glyph properties', onPressed: () => showGlyphPropertiesSheet(context, s), icon: const Icon(Icons.tune)),
        IconButton(tooltip: 'Undo (Ctrl+Z)', onPressed: s.canUndo ? s.undo : null, icon: const Icon(Icons.undo)),
        IconButton(tooltip: 'Redo (Ctrl+Y)', onPressed: s.canRedo ? s.redo : null, icon: const Icon(Icons.redo)),
        if (wide) IconButton(tooltip: 'New', onPressed: () => newProjectDialog(context, s), icon: const Icon(Icons.note_add_outlined)),
        if (wide)
          IconButton(tooltip: 'Open (Ctrl+O)', onPressed: () => openProject(context, s), icon: const Icon(Icons.folder_open_outlined)),
        IconButton(tooltip: 'Save (Ctrl+S)', onPressed: () => saveProject(context, s), icon: const Icon(Icons.save_outlined)),
        IconButton(
          tooltip: 'Shortcuts and gestures (?)',
          onPressed: () => showShortcutsSheet(context),
          icon: const Icon(Icons.help_outline),
        ),
        const SizedBox(width: 8),
      ],
    );

    final body = IndexedStack(index: _index, children: [for (final d in _dests) d.page]);

    return PopScope(
      // Android back: ask before leaving with unsaved work
      canPop: !s.dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final r = await _askUnsaved();
        if (r == _Unsaved.cancel || !context.mounted) return;
        if (r == _Unsaved.save) {
          await saveProject(context, s);
          if (s.dirty) return;
        } else {
          s.markSaved();
        }
        await SystemNavigator.pop();
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: appBar,
          body: wide
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _index,
                      labelType: NavigationRailLabelType.all,
                      onDestinationSelected: (i) => setState(() => _index = i),
                      destinations: [
                        for (final d in _dests)
                          NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: [
                    for (final d in _dests) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
                  ],
                ),
        ),
      ),
    );
  }
}

enum _Unsaved { save, discard, cancel }

/// Every keyboard shortcut and pointer gesture, for touch users and the curious.
void showShortcutsSheet(BuildContext context) {
  const keys = [
    ('B', 'Pencil'),
    ('E', 'Eraser'),
    ('L', 'Line'),
    ('R', 'Rectangle'),
    ('O', 'Ellipse'),
    ('G', 'Fill'),
    ('I', 'Pick colour'),
    ('M', 'Move pixels'),
    ('[  ]', 'Previous / next glyph'),
    ('Ctrl+C  /  Ctrl+V', 'Copy / paste the selected glyphs'),
    ('Ctrl+Shift+V', 'Paste as reference (follows the original)'),
    ('Ctrl+A  /  Esc', 'Select all glyphs / clear the selection'),
    ('Ctrl+Z', 'Undo'),
    ('Ctrl+Y  /  Ctrl+Shift+Z', 'Redo'),
    ('Ctrl+S', 'Save'),
    ('Ctrl+O', 'Open'),
    ('?', 'This list'),
  ];
  const gestures = [
    (Icons.checklist, 'Ctrl/Shift-click, long press', 'Select several glyphs in the list'),
    (Icons.mouse, 'Right-click', 'Erase while any drawing tool is active'),
    (Icons.zoom_in, 'Ctrl + scroll wheel', 'Zoom the editor'),
    (Icons.swipe, 'Two fingers', 'Cancel the current stroke and pan'),
    (Icons.draw, 'Stylus eraser end', 'Erase'),
    (Icons.open_in_full, 'Draw outside the box', 'Widens the glyph; above or below asks to make the font taller'),
  ];
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final t = Theme.of(ctx).textTheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              Text('Keyboard shortcuts', style: t.titleMedium),
              Text('Letter keys work on the Glyphs page and pause while you type in a text box.', style: t.bodySmall),
              const SizedBox(height: 8),
              for (final (k, what) in keys)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 190,
                        child: Text(
                          k,
                          style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: Theme.of(ctx).colorScheme.primary),
                        ),
                      ),
                      Expanded(child: Text(what)),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Text('Mouse, touch and pen', style: t.titleMedium),
              for (final (icon, how, what) in gestures)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(how), subtitle: Text(what)),
            ],
          ),
        ),
      );
    },
  );
}

class _Logo extends StatelessWidget {
  const _Logo();
  // a tiny pixel-art "K" shield
  static const _rows = ['.#####.', '#.#..##', '#.#.#.#', '#.##..#', '#.#.#.#', '.#.#.#.', '..###..'];
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return CustomPaint(size: const Size(21, 21), painter: _LogoPainter(c));
  }
}

class _LogoPainter extends CustomPainter {
  final Color c;
  _LogoPainter(this.c);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = c;
    for (var y = 0; y < _Logo._rows.length; y++) {
      for (var x = 0; x < 7; x++) {
        if (_Logo._rows[y][x] == '#') canvas.drawRect(Rect.fromLTWH(x * 3.0, y * 3.0, 3, 3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.c != c;
}
