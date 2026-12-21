import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../core/presets.dart';
import 'app_state.dart';

/// What a [GlyphRefField] accepts.
enum RefKind {
  /// one glyph or @class ("A", "uni0041", "@round")
  glyphOrClass,

  /// one existing glyph, no classes
  glyph,

  /// space-separated glyphs and @classes
  list,

  /// characters typed in a row ("fi", "->", ":key:"), or names separated by spaces
  sequence,

  /// a glyph, or a suffix starting with "." (".high")
  replacement,
}

/// Text field for glyph references with suggestions from the font and a live check:
/// unknown names are flagged while typing instead of after pressing Add.
class GlyphRefField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final RefKind kind;
  final double width;
  final VoidCallback? onChanged;
  const GlyphRefField({
    super.key,
    required this.controller,
    required this.label,
    required this.kind,
    this.hint,
    this.width = 150,
    this.onChanged,
  });

  /// Error message for [text], or null when it is valid (empty counts as valid: the
  /// Add button decides whether the field is required).
  static String? check(Project p, String text, RefKind kind) {
    final t = text.trim();
    if (t.isEmpty) return null;
    switch (kind) {
      case RefKind.glyphOrClass:
        return resolveGlyphRef(p, t) == null ? (t.startsWith('@') ? 'No class $t' : 'Not in the font') : null;
      case RefKind.glyph:
        final r = resolveGlyphRef(p, t);
        return r == null || r.startsWith('@') ? 'Not in the font' : null;
      case RefKind.list:
        for (final tok in t.split(RegExp(r'\s+'))) {
          if (resolveGlyphRef(p, tok) == null) return '"$tok" not found';
        }
        return null;
      case RefKind.sequence:
        if (parseGlyphSequence(p, t) != null) return null;
        final missing = t.contains(' ')
            ? t.split(RegExp(r'\s+')).firstWhere((x) => resolveGlyphRef(p, x) == null, orElse: () => t)
            : String.fromCharCodes(t.runes.where((r) => p.glyphForChar(r) == null).take(3));
        return '"$missing" not in the font';
      case RefKind.replacement:
        if (t.startsWith('.')) return t.length > 1 ? null : 'Type a suffix like .high';
        final r = resolveGlyphRef(p, t);
        return r == null || r.startsWith('@') ? 'Not in the font' : null;
    }
  }

  @override
  State<GlyphRefField> createState() => _GlyphRefFieldState();
}

class _GlyphRefFieldState extends State<GlyphRefField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {})); // re-check when leaving the field
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// The token being typed (last space-separated word).
  String _token(String text) {
    final i = text.lastIndexOf(' ');
    return i < 0 ? text : text.substring(i + 1);
  }

  List<(String insert, String shown)> _options(Project p, String text) {
    if (widget.kind == RefKind.sequence && !text.contains(' ')) return const [];
    final tok = _token(text);
    if (tok.isEmpty) return const [];
    final out = <(String, String)>[];
    final classes = widget.kind == RefKind.glyphOrClass || widget.kind == RefKind.list;
    if (classes && tok.startsWith('@')) {
      final q = tok.substring(1).toLowerCase();
      for (final c in p.kernClasses.keys) {
        if (c.toLowerCase().startsWith(q)) out.add(('@$c', '@$c  (${p.kernClasses[c]!.length} glyphs)'));
      }
      return out.take(8).toList();
    }
    if (widget.kind == RefKind.replacement && tok.startsWith('.')) {
      final suffixes = <String>{};
      for (final g in p.glyphs) {
        final i = g.name.indexOf('.');
        if (i > 0 && g.name.substring(i).startsWith(tok)) suffixes.add(g.name.substring(i));
      }
      return [for (final x in suffixes.take(8)) (x, '$x  suffix')];
    }
    final q = tok.toLowerCase();
    for (final g in p.glyphs) {
      final ch = g.unicodes.isEmpty ? null : String.fromCharCode(g.unicodes.first);
      final match = g.name.toLowerCase().startsWith(q) || (ch != null && ch == tok && g.name != tok);
      if (!match) continue;
      out.add((g.name, ch == null ? g.name : '$ch  ${g.name}'));
      if (out.length >= 8) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    var error = GlyphRefField.check(p, widget.controller.text, widget.kind);
    // still typing a name that has matches: show the suggestions, not an error
    if (error != null && _focus.hasFocus && _options(p, widget.controller.text).isNotEmpty) error = null;
    return SizedBox(
      width: widget.width,
      child: RawAutocomplete<(String, String)>(
        textEditingController: widget.controller,
        focusNode: _focus,
        optionsBuilder: (v) => _options(p, v.text),
        displayStringForOption: (o) {
          final text = widget.controller.text;
          final i = text.lastIndexOf(' ');
          return i < 0 ? o.$1 : '${text.substring(0, i + 1)}${o.$1}';
        },
        onSelected: (_) {
          setState(() {});
          widget.onChanged?.call();
        },
        fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
          controller: controller,
          focusNode: focus,
          onChanged: (_) {
            setState(() {});
            widget.onChanged?.call();
          },
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            border: const OutlineInputBorder(),
            errorText: error,
            errorMaxLines: 2,
            suffixIcon: widget.controller.text.trim().isNotEmpty && error == null
                ? Icon(Icons.check_circle_outline, size: 18, color: Theme.of(context).colorScheme.primary)
                : null,
          ),
        ),
        optionsViewBuilder: (context, onSelect, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260, maxWidth: 260),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [for (final o in options) ListTile(dense: true, title: Text(o.$2), onTap: () => onSelect(o))],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
