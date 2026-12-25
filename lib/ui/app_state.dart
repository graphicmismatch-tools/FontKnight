import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/batch.dart';
import '../core/model.dart';
import '../core/sfnt.dart';
import '../core/starter.dart';
import 'file_io.dart';

enum Tool { pencil, eraser, line, rect, rectFill, ellipse, fill, picker, move, entryAnchor, exitAnchor, markAnchor }

class _GlyphSnap {
  final String name;
  final Uint8List pixels;
  final int width;
  final int? advance;
  final int xOffset;
  final bool autoWidth;
  final List<Component> comps;
  final Anchor? entry, exit;
  final Map<String, Anchor> anchors;
  _GlyphSnap(Glyph g)
    : name = g.name,
      pixels = Uint8List.fromList(g.pixels),
      width = g.width,
      advance = g.advance,
      xOffset = g.xOffset,
      autoWidth = g.autoWidth,
      comps = g.components.map((c) => Component(c.glyph, c.dx, c.dy)).toList(),
      entry = g.entry?.copy(),
      exit = g.exit?.copy(),
      anchors = g.anchors.map((k, a) => MapEntry(k, a.copy()));
  void restore(Glyph g) {
    g.pixels = Uint8List.fromList(pixels);
    g.width = width;
    g.advance = advance;
    g.xOffset = xOffset;
    g.autoWidth = autoWidth;
    g.components = comps.map((c) => Component(c.glyph, c.dx, c.dy)).toList();
    g.entry = entry?.copy();
    g.exit = exit?.copy();
    g.anchors = anchors.map((k, a) => MapEntry(k, a.copy()));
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

  /// Glyphs ticked in the browser for batch work; empty = just the open glyph.
  final Set<String> marked = {};
  List<GlyphClip> clipboard = const [];

  /// Which anchor [Tool.markAnchor] places.
  String anchorName = 'top';

  /// Set by the home page: switches to a page by index.
  void Function(int page)? showPage;

  /// What a batch command applies to, in font order.
  List<Glyph> get targets {
    if (marked.isEmpty) return [?glyph];
    return project.glyphs.where((g) => marked.contains(g.name)).toList();
  }

  void toggleMark(String name) {
    if (marked.isEmpty && selected != null && selected != name) marked.add(selected!);
    if (!marked.remove(name)) {
      marked.add(name);
      selected = name;
    }
    notifyListeners();
  }

  void markAll(Iterable<String> names) {
    marked.addAll(names);
    notifyListeners();
  }

  void clearMarks() {
    marked.clear();
    notifyListeners();
  }

  /// Open the glyph page with these glyphs selected.
  void showGlyphs(List<String> names) {
    if (names.isEmpty) return;
    marked.clear();
    if (names.length > 1) marked.addAll(names);
    selected = names.first;
    showPage?.call(0);
    notifyListeners();
  }

  /// Replace the project as one undoable edit (call [beginProjectEdit] first).
  void swapProject(Project p) {
    project = p;
    marked.clear();
    if (selected == null || !p.hasGlyph(selected!)) selected = p.glyphs.isEmpty ? null : p.glyphs.first.name;
    if (onionGlyph != null && !p.hasGlyph(onionGlyph!)) onionGlyph = null;
    touch();
  }

  Glyph? get glyph => selected == null ? null : project.glyph(selected!);

  void select(String? name) {
    selected = name;
    notifyListeners();
  }

  void touch({bool markDirty = true}) {
    revision++;
    if (markDirty) {
      dirty = true;
      _scheduleRecovery();
    }
    _scheduleFontBuild();
    notifyListeners();
  }

  /// Call after the project was written to disk.
  void markSaved() {
    dirty = false;
    _recoveryTimer?.cancel();
    if (recoveryEnabled) FileIO.clearRecovery().catchError((_) {});
    touch(markDirty: false);
  }

  // ---- recovery copy of unsaved work (survives crashes, closing, Android killing the app) ----
  bool recoveryEnabled = true;
  Timer? _recoveryTimer;

  void _scheduleRecovery() {
    if (!recoveryEnabled) return;
    _recoveryTimer?.cancel();
    _recoveryTimer = Timer(const Duration(seconds: 2), writeRecoveryNow);
  }

  Future<void> writeRecoveryNow() async {
    _recoveryTimer?.cancel();
    if (!recoveryEnabled || !dirty) return;
    try {
      await FileIO.writeRecovery(
        jsonEncode({'filePath': filePath, 'savedAt': DateTime.now().toIso8601String(), 'project': project.toJsonString()}),
      );
    } catch (_) {}
  }

  /// Unsaved work left by an earlier session: (project, original path, when).
  static Future<(Project, String?, DateTime?)?> readRecovery() async {
    try {
      final text = await FileIO.readRecovery();
      if (text == null) return null;
      final j = jsonDecode(text) as Map<String, dynamic>;
      return (Project.fromJsonString(j['project'] as String), j['filePath'] as String?, DateTime.tryParse(j['savedAt'] ?? ''));
    } catch (_) {
      return null;
    }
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
    marked.removeWhere((n) => !project.hasGlyph(n));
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
  void replaceProject(Project p, {String? path, bool dirty = false}) {
    project = p;
    filePath = path;
    _undo.clear();
    _redo.clear();
    marked.clear();
    selected = p.glyphForChar(0x41)?.name ?? (p.glyphs.isNotEmpty ? p.glyphs.first.name : null);
    onionGlyph = null;
    if (dirty) {
      this.dirty = true;
      touch(markDirty: false);
      _scheduleRecovery();
    } else {
      markSaved();
    }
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
    _recoveryTimer?.cancel();
    super.dispose();
  }
}

/// Makes [AppState] available to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
