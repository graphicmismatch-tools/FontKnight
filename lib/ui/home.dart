import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final title = '${s.project.meta.family}${s.dirty ? ' •' : ''}';

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true): s.undo,
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): s.undo,
      const SingleActivator(LogicalKeyboardKey.keyY, control: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): s.redo,
      const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => saveProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => saveProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => openProject(context, s),
      const SingleActivator(LogicalKeyboardKey.keyO, meta: true): () => openProject(context, s),
    };
    if (_index == 0) {
      void tool(Tool t) {
        s.tool = t;
        s.touch(markDirty: false);
      }

      shortcuts.addAll({
        const SingleActivator(LogicalKeyboardKey.keyB): () => tool(Tool.pencil),
        const SingleActivator(LogicalKeyboardKey.keyE): () => tool(Tool.eraser),
        const SingleActivator(LogicalKeyboardKey.keyL): () => tool(Tool.line),
        const SingleActivator(LogicalKeyboardKey.keyR): () => tool(Tool.rect),
        const SingleActivator(LogicalKeyboardKey.keyO): () => tool(Tool.ellipse),
        const SingleActivator(LogicalKeyboardKey.keyG): () => tool(Tool.fill),
        const SingleActivator(LogicalKeyboardKey.keyI): () => tool(Tool.picker),
        const SingleActivator(LogicalKeyboardKey.keyM): () => tool(Tool.move),
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => stepGlyph(s, -1),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => stepGlyph(s, 1),
      });
    }

    final appBar = AppBar(
      title: Row(
        children: [
          const _Logo(),
          const SizedBox(width: 10),
          Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        IconButton(tooltip: 'Undo (Ctrl+Z)', onPressed: s.canUndo ? s.undo : null, icon: const Icon(Icons.undo)),
        IconButton(tooltip: 'Redo (Ctrl+Y)', onPressed: s.canRedo ? s.redo : null, icon: const Icon(Icons.redo)),
        if (wide) IconButton(tooltip: 'New', onPressed: () => newProjectDialog(context, s), icon: const Icon(Icons.note_add_outlined)),
        if (wide)
          IconButton(tooltip: 'Open (Ctrl+O)', onPressed: () => openProject(context, s), icon: const Icon(Icons.folder_open_outlined)),
        IconButton(tooltip: 'Save (Ctrl+S)', onPressed: () => saveProject(context, s), icon: const Icon(Icons.save_outlined)),
        const SizedBox(width: 8),
      ],
    );

    final body = IndexedStack(index: _index, children: [for (final d in _dests) d.page]);

    return CallbackShortcuts(
      bindings: shortcuts,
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
