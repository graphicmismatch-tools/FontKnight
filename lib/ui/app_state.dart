import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/model.dart';
import '../core/sfnt.dart';
import '../core/starter.dart';

enum Tool { pencil, eraser, line, rect, rectFill, ellipse, fill, picker, move, entryAnchor, exitAnchor }

class _GlyphSnap {
  final String name;
  final Uint8List pixels;
  final int width;
  final int? advance;
  final int xOffset;
  final bool autoWidth;
  final List<Component> comps;
  final Anchor? entry, exit;
  _GlyphSnap(Glyph g)
    : name = g.name,
      pixels = Uint8List.fromList(g.pixels),
      width = g.width,
      advance = g.advance,
      xOffset = g.xOffset,
      autoWidth = g.autoWidth,
      comps = g.components.map((c) => Component(c.glyph, c.dx, c.dy)).toList(),
      entry = g.entry?.copy(),
      exit = g.exit?.copy();
  void restore(Glyph g) {
    g.pixels = Uint8List.fromList(pixels);
    g.width = width;
    g.advance = advance;
    g.xOffset = xOffset;
    g.autoWidth = autoWidth;
    g.components = comps.map((c) => Component(c.glyph, c.dx, c.dy)).toList();
    g.entry = entry?.copy();
    g.exit = exit?.copy();
  }
}

/// Undo entry: either a single glyph snapshot (cheap) or a whole-project snapshot.
class _UndoEntry {
  final _GlyphSnap? glyph;
  final String? projectJson;
  final String? selected;
  _UndoEntry.glyph(this.glyph, this.selected) : projectJson = null;
  _UndoEntry.project(this.projectJson, this.selected) : glyph = null;
}

class AppState extends ChangeNotifier {
  Project project;
  String? selected;
  Tool tool = Tool.pencil;
  int color = 1;
  bool mirrorX = false;
  bool showGrid = true;
  bool showGuides = true;
  String? onionGlyph;
  double cellSize = 28;
  bool autoZoom = true;
  String? filePath; // desktop: where the project was last saved / opened
  bool dirty = false;
  int revision = 0;
  String previewText = 'The quick brown fox jumps over the lazy dog.\nfi :heart: :coin: AVATAR';

  final List<_UndoEntry> _undo = [];
  final List<_UndoEntry> _redo = [];
  static const _maxUndo = 200;

  AppState() : project = createStarterProject() {
    selected = project.glyphForChar(0x41)?.name ?? (project.glyphs.isNotEmpty ? project.glyphs.first.name : null);
  }

  Glyph? get glyph => selected == null ? null : project.glyph(selected!);

  void select(String? name) {
    selected = name;
    notifyListeners();
  }

  void touch({bool markDirty = true}) {
    revision++;
    if (markDirty) dirty = true;
    _scheduleFontBuild();
    notifyListeners();
  }

  // ---- undo ----
  void beginGlyphEdit([Glyph? g]) {
    g ??= glyph;
    if (g == null) return;
    _push(_UndoEntry.glyph(_GlyphSnap(g), selected));
  }

  void beginProjectEdit() => _push(_UndoEntry.project(project.toJsonString(), selected));

  void _push(_UndoEntry e) {
    _undo.add(e);
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  _UndoEntry _current(_UndoEntry like) {
    if (like.glyph != null) {
      final g = project.glyph(like.glyph!.name);
      if (g != null) return _UndoEntry.glyph(_GlyphSnap(g), selected);
    }
    return _UndoEntry.project(project.toJsonString(), selected);
  }

  void _apply(_UndoEntry e) {
    if (e.glyph != null) {
      final g = project.glyph(e.glyph!.name);
      if (g != null) e.glyph!.restore(g);
    } else {
      project = Project.fromJsonString(e.projectJson!);
    }
    selected = e.selected != null && project.hasGlyph(e.selected!) ? e.selected : selected;
    if (selected != null && !project.hasGlyph(selected!)) selected = project.glyphs.isNotEmpty ? project.glyphs.first.name : null;
    touch();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final e = _undo.removeLast();
    _redo.add(_current(e));
    _apply(e);
  }

  void redo() {
    if (_redo.isEmpty) return;
    final e = _redo.removeLast();
    _undo.add(_current(e));
    _apply(e);
  }

  // ---- project lifecycle ----
  void replaceProject(Project p, {String? path}) {
    project = p;
    filePath = path;
    _undo.clear();
    _redo.clear();
    selected = p.glyphForChar(0x41)?.name ?? (p.glyphs.isNotEmpty ? p.glyphs.first.name : null);
    onionGlyph = null;
    dirty = false;
    touch(markDirty: false);
  }

  // ---- live font for the system-text preview ----
  Timer? _buildTimer;
  int _fontSerial = 0;
  String? previewFamily;
  String? previewError;
  final ValueNotifier<String?> previewFamilyNotifier = ValueNotifier(null);

  void _scheduleFontBuild() {
    if (!previewWanted) return;
    _buildTimer?.cancel();
    _buildTimer = Timer(const Duration(milliseconds: 350), rebuildPreviewFont);
  }

  bool previewWanted = false;

  Future<void> rebuildPreviewFont() async {
    try {
      final built = buildFont(project);
      final family = 'FontKnightPreview${_fontSerial++}';
      final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(built.bytes)));
      await loader.load();
      previewFamily = family;
      previewError = null;
    } catch (e) {
      previewError = e.toString();
    }
    previewFamilyNotifier.value = previewFamily;
    notifyListeners();
  }

  @override
  void dispose() {
    _buildTimer?.cancel();
    super.dispose();
  }
}

/// Makes [AppState] available to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
