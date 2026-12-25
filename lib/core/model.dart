// FontKnight project model: pure Dart, no Flutter imports (unit-testable).
//
// Coordinates: each glyph is a grid `width` x metrics.height, row 0 = top.
// `metrics.baseline` = number of rows above the baseline (= ascent in pixels).
import 'dart:convert';
import 'dart:typed_data';

const String pixelChars = '.123456789abcdefghijklmnopqrstuvwxyz';

/// Palette index 1 is "ink": it follows the text colour in fonts.
const List<String?> defaultPalette = [null, 'ink', '#e43b44', '#f7d51d', '#3e8948', '#124e89', '#ffffff', '#8b9bb4', '#f77622', '#b55088'];

String glyphNameFor(int cp) {
  if (cp == 0x20) return 'space';
  final hex = cp.toRadixString(16).toUpperCase();
  return cp <= 0xffff ? 'uni${hex.padLeft(4, '0')}' : 'u${hex.padLeft(5, '0')}';
}

String sanitizeGlyphName(String name) {
  var n = name.replaceAll(RegExp(r'[^A-Za-z0-9._]'), '_');
  if (n.isEmpty || RegExp(r'^[0-9]').hasMatch(n)) n = 'g$n';
  if (n == '.notdef') n = 'notdef_';
  return n.length > 63 ? n.substring(0, 63) : n;
}

/// Combining marks that attach to the preceding letter (nonspacing marks of the scripts
/// FontKnight has presets for).
bool isCombiningMark(int cp) => _markRanges.any((r) => cp >= r.$1 && cp <= r.$2);

const _markRanges = [
  (0x300, 0x36F), (0x483, 0x487), (0x591, 0x5BD), (0x5BF, 0x5BF), (0x5C1, 0x5C2), (0x5C4, 0x5C5), //
  (0x5C7, 0x5C7), (0x610, 0x61A), (0x64B, 0x65F), (0x670, 0x670), (0x6D6, 0x6DC), (0x6DF, 0x6E4),
  (0x6E7, 0x6E8), (0x6EA, 0x6ED), (0x900, 0x902), (0x93A, 0x93A), (0x93C, 0x93C), (0x941, 0x948),
  (0x94D, 0x94D), (0x951, 0x957), (0x962, 0x963), (0xE31, 0xE31), (0xE34, 0xE3A), (0xE47, 0xE4E),
  (0x1AB0, 0x1ACE), (0x1DC0, 0x1DFF), (0x20D0, 0x20F0), (0x3099, 0x309A), (0xFE20, 0xFE2F),
];

String cpLabel(int cp) => 'U+${cp.toRadixString(16).toUpperCase().padLeft(4, '0')}';

/// OS/2 weight classes and their usual names.
const weightNames = {
  100: 'Thin',
  200: 'Extra Light',
  300: 'Light',
  400: 'Regular',
  500: 'Medium',
  600: 'Semi Bold',
  700: 'Bold',
  800: 'Extra Bold',
  900: 'Black',
};

class FontMeta {
  String family = 'My Pixel Font';
  String style = 'Regular';
  String version = '1.000';
  String designer = '';
  String copyright = '';
  String license = '';
  String url = '';
  String description = 'Made with FontKnight';
  bool italic = false;
  int weight = 400; // OS/2 usWeightClass
  int widthClass = 5; // OS/2 usWidthClass, 1 (narrowest) .. 9
  String vendor = ''; // 4-letter OS/2 vendor id, also the X11 foundry

  Map<String, dynamic> toJson() => {
    'italic': italic,
    'weight': weight,
    'widthClass': widthClass,
    'vendor': vendor,
    'family': family,
    'style': style,
    'version': version,
    'designer': designer,
    'copyright': copyright,
    'license': license,
    'url': url,
    'description': description,
  };
  void fromJson(Map<String, dynamic> j) {
    family = j['family'] ?? family;
    style = j['style'] ?? style;
    version = j['version'] ?? version;
    designer = j['designer'] ?? '';
    copyright = j['copyright'] ?? '';
    license = j['license'] ?? '';
    url = j['url'] ?? '';
    description = j['description'] ?? '';
    italic = j['italic'] ?? false;
    weight = j['weight'] ?? 400;
    widthClass = j['widthClass'] ?? 5;
    vendor = j['vendor'] ?? '';
  }
}

class Metrics {
  int height = 12;
  int baseline = 10; // ascent in pixels
  int xHeight = 5;
  int capHeight = 7;
  int lineGap = 1;
  int spacing = 1;
  int defaultWidth = 5;
  int unitsPerPixel = 0; // 0 = automatic
  bool monospace = false;

  /// Italic slant: rows per 1 pixel of horizontal shift (0 = upright). Used for the slant
  /// tool and the font's italic angle / caret slope.
  int slant = 0;

  int get descent => height - baseline;

  /// Units per pixel actually used when generating outline fonts.
  int get effectiveUnitsPerPixel {
    if (unitsPerPixel > 0) return unitsPerPixel;
    // aim for an em of ~1000-2048 units, integer units per pixel
    final u = (2048 / height).floor();
    return u.clamp(1, 256);
  }

  int get unitsPerEm => (effectiveUnitsPerPixel * height).clamp(16, 16384);

  Map<String, dynamic> toJson() => {
    'height': height,
    'baseline': baseline,
    'xHeight': xHeight,
    'capHeight': capHeight,
    'lineGap': lineGap,
    'spacing': spacing,
    'defaultWidth': defaultWidth,
    'unitsPerPixel': unitsPerPixel,
    'monospace': monospace,
    'slant': slant,
  };
  void fromJson(Map<String, dynamic> j) {
    height = j['height'] ?? height;
    baseline = j['baseline'] ?? baseline;
    xHeight = j['xHeight'] ?? xHeight;
    capHeight = j['capHeight'] ?? capHeight;
    lineGap = j['lineGap'] ?? lineGap;
    spacing = j['spacing'] ?? spacing;
    defaultWidth = j['defaultWidth'] ?? defaultWidth;
    unitsPerPixel = j['unitsPerPixel'] ?? 0;
    monospace = j['monospace'] ?? false;
    slant = j['slant'] ?? 0;
  }
}

enum PixelShape { square, circle, rounded, diamond }

class RenderStyle {
  PixelShape shape = PixelShape.square;
  double pixelSize = 1.0; // 0.3..1, fraction of each cell inked
  Map<String, dynamic> toJson() => {'shape': shape.name, 'pixelSize': pixelSize};
  void fromJson(Map<String, dynamic> j) {
    shape = PixelShape.values.firstWhere((s) => s.name == j['shape'], orElse: () => PixelShape.square);
    pixelSize = (j['pixelSize'] ?? 1.0).toDouble();
  }
}

class Component {
  String glyph;
  int dx, dy;
  Component(this.glyph, this.dx, this.dy);
  Map<String, dynamic> toJson() => {'glyph': glyph, 'dx': dx, 'dy': dy};
}

class Glyph {
  String name;
  List<int> unicodes;
  int width;
  Uint8List pixels;
  int? advance; // null = width + spacing
  int xOffset = 0;

  /// Width follows the drawing: after each edit the grid is trimmed to the ink, so the
  /// advance is always ink width + letter spacing. Only applies while [advance] is automatic.
  bool autoWidth = true;
  List<Component> components = [];

  /// Cursive attachment (pixel cell coordinates in this glyph's grid). The next glyph's
  /// entry pixel is placed exactly on this glyph's exit pixel.
  Anchor? entry, exit;

  /// Mark attachment points: a base has "top"; the marks that sit there have "_top".
  Map<String, Anchor> anchors = {};

  /// Every anchor, for operations that move the pixels.
  Iterable<Anchor> get allAnchors => [?entry, ?exit, ...anchors.values];

  Glyph({required this.name, List<int>? unicodes, required this.width, required int height})
    : unicodes = unicodes ?? [],
      pixels = Uint8List(width * height);

  int get(int x, int y, int h) => (x < 0 || y < 0 || x >= width || y >= h) ? 0 : pixels[y * width + x];
  void set(int x, int y, int h, int v) {
    if (x < 0 || y < 0 || x >= width || y >= h) return;
    pixels[y * width + x] = v;
  }

  String get label {
    if (unicodes.isEmpty) return name;
    return String.fromCharCode(unicodes.first);
  }
}

class Anchor {
  int x, y;
  Anchor(this.x, this.y);
  Map<String, dynamic> toJson() => {'x': x, 'y': y};
  static Anchor? fromJson(dynamic j) => j == null ? null : Anchor(j['x'], j['y']);
  Anchor copy() => Anchor(x, y);
}

/// Contextual alternate: replace [target] by [replacement] when preceded by [backtrack]
/// and followed by [lookahead]. Each entry is a glyph name or @class.
/// [replacement] is a glyph name, or a suffix starting with '.' (e.g. ".high": a -> a.high).
class ContextRule {
  List<String> backtrack;
  String target;
  List<String> lookahead;
  String replacement;
  String feature;
  ContextRule({
    this.backtrack = const [],
    required this.target,
    this.lookahead = const [],
    required this.replacement,
    this.feature = 'calt',
  });
  Map<String, dynamic> toJson() => {
    'backtrack': backtrack,
    'target': target,
    'lookahead': lookahead,
    'replacement': replacement,
    'feature': feature,
  };
  static ContextRule fromJson(Map j) => ContextRule(
    backtrack: (j['backtrack'] as List? ?? []).cast<String>().toList(),
    target: j['target'],
    lookahead: (j['lookahead'] as List? ?? []).cast<String>().toList(),
    replacement: j['replacement'],
    feature: j['feature'] ?? 'calt',
  );
}

class KernPair {
  String left, right; // glyph name or @class
  int value;
  KernPair(this.left, this.right, this.value);
  Map<String, dynamic> toJson() => {'left': left, 'right': right, 'value': value};
}

class Ligature {
  List<String> components;
  String glyph;
  String feature; // liga | dlig | rlig | calt | hlig
  Ligature(this.components, this.glyph, [this.feature = 'liga']);
  Map<String, dynamic> toJson() => {'components': components, 'glyph': glyph, 'feature': feature};
}

class Substitution {
  String from, to;
  String feature; // ss01..ss20, salt, smcp, c2sc, case, init, medi, fina, isol, ...
  Substitution(this.from, this.to, this.feature);
  Map<String, dynamic> toJson() => {'from': from, 'to': to, 'feature': feature};
}

class BitmapView {
  final int width, height, xOffset;
  final Uint8List pixels;
  BitmapView(this.width, this.height, this.pixels, this.xOffset);
  int get(int x, int y) => (x < 0 || y < 0 || x >= width || y >= height) ? 0 : pixels[y * width + x];
}

class Box {
  final int x0, y0, x1, y1; // inclusive
  Box(this.x0, this.y0, this.x1, this.y1);
}

Box? bitmapBox(Uint8List px, int w, int h) {
  int x0 = 1 << 30, y0 = 1 << 30, x1 = -1, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (px[y * w + x] != 0) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
  }
  return x1 < 0 ? null : Box(x0, y0, x1, y1);
}

class Project {
  final FontMeta meta = FontMeta();
  final Metrics metrics = Metrics();
  final RenderStyle render = RenderStyle();
  List<String?> palette = List.of(defaultPalette);
  final List<Glyph> glyphs = [];
  final List<KernPair> kerning = [];
  final Map<String, List<String>> kernClasses = {};
  final List<Ligature> ligatures = [];
  final List<Substitution> substitutions = [];
  final List<ContextRule> contextRules = [];
  final List<String> presets = [];

  /// The same font hand-drawn at other pixel sizes. Each is a full project of its own;
  /// exports that support several sizes include them.
  final List<Project> strikes = [];

  final Map<String, Glyph> _byName = {};
  final Map<int, Glyph> _byCp = {};

  void reindex() {
    _byName.clear();
    _byCp.clear();
    for (final g in glyphs) {
      _byName[g.name] = g;
      for (final cp in g.unicodes) {
        _byCp.putIfAbsent(cp, () => g);
      }
    }
  }

  Glyph? glyph(String name) => _byName[name];
  Glyph? glyphForChar(int cp) => _byCp[cp];
  bool hasGlyph(String name) => _byName.containsKey(name);

  Glyph newGlyph({String? name, List<int>? unicodes, int? width}) {
    final u = unicodes ?? const [];
    return Glyph(
      name: sanitizeGlyphName(name ?? (u.isNotEmpty ? glyphNameFor(u.first) : 'glyph')),
      unicodes: List.of(u),
      width: (width ?? metrics.defaultWidth).clamp(1, 256),
      height: metrics.height,
    );
  }

  Glyph addGlyph(Glyph g) {
    if (_byName.containsKey(g.name)) {
      var i = 2;
      while (_byName.containsKey('${g.name}.$i')) {
        i++;
      }
      g.name = '${g.name}.$i';
    }
    glyphs.add(g);
    reindex();
    return g;
  }

  void removeGlyph(String name) {
    glyphs.removeWhere((g) => g.name == name);
    kerning.removeWhere((k) => k.left == name || k.right == name);
    ligatures.removeWhere((l) => l.glyph == name || l.components.contains(name));
    substitutions.removeWhere((s) => s.from == name || s.to == name);
    contextRules.removeWhere((r) => r.target == name || r.replacement == name || r.backtrack.contains(name) || r.lookahead.contains(name));
    for (final g in glyphs) {
      g.components.removeWhere((c) => c.glyph == name);
    }
    for (final k in kernClasses.keys) {
      kernClasses[k]!.remove(name);
    }
    reindex();
  }

  bool renameGlyph(String oldName, String newName) {
    newName = sanitizeGlyphName(newName);
    if (oldName == newName || _byName.containsKey(newName)) return false;
    final g = _byName[oldName];
    if (g == null) return false;
    g.name = newName;
    String r(String n) => n == oldName ? newName : n;
    for (final k in kerning) {
      k.left = r(k.left);
      k.right = r(k.right);
    }
    for (final l in ligatures) {
      l.glyph = r(l.glyph);
      l.components = l.components.map(r).toList();
    }
    for (final s in substitutions) {
      s.from = r(s.from);
      s.to = r(s.to);
    }
    for (final c in contextRules) {
      c.target = r(c.target);
      c.replacement = r(c.replacement);
      c.backtrack = c.backtrack.map(r).toList();
      c.lookahead = c.lookahead.map(r).toList();
    }
    for (final gg in glyphs) {
      for (final c in gg.components) {
        c.glyph = r(c.glyph);
      }
    }
    for (final k in kernClasses.keys.toList()) {
      kernClasses[k] = kernClasses[k]!.map(r).toList();
    }
    reindex();
    return true;
  }

  /// Glyph names matched by a glyph name or @class reference.
  List<String> membersOf(String ref) =>
      ref.startsWith('@') ? (kernClasses[ref.substring(1)] ?? const []).where(hasGlyph).toList() : (hasGlyph(ref) ? [ref] : const []);

  /// target -> replacement mapping of a contextual rule (only pairs where both exist).
  Map<String, String> contextMapping(ContextRule r) {
    final out = <String, String>{};
    for (final t in membersOf(r.target)) {
      final rep = r.replacement.startsWith('.') ? '$t${r.replacement}' : r.replacement;
      if (hasGlyph(rep) && rep != t) out[t] = rep;
    }
    return out;
  }

  int advanceOf(Glyph g) {
    if (metrics.monospace) return metrics.defaultWidth + metrics.spacing;
    return g.advance ?? g.width + metrics.spacing;
  }

  /// Flatten components into one bitmap.
  BitmapView resolve(Glyph g, [int depth = 0]) {
    final h = metrics.height;
    if (g.components.isEmpty || depth > 8) return BitmapView(g.width, h, g.pixels, g.xOffset);
    final out = Uint8List(g.width * h);
    for (final c in g.components) {
      final cg = _byName[c.glyph];
      if (cg == null) continue;
      final r = resolve(cg, depth + 1);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < r.width; x++) {
          final v = r.pixels[y * r.width + x];
          if (v == 0) continue;
          final nx = x + c.dx, ny = y + c.dy;
          if (nx >= 0 && ny >= 0 && nx < g.width && ny < h) out[ny * g.width + nx] = v;
        }
      }
    }
    for (var i = 0; i < out.length; i++) {
      if (g.pixels[i] != 0) out[i] = g.pixels[i];
    }
    return BitmapView(g.width, h, out, g.xOffset);
  }

  void flatten(Glyph g) {
    g.pixels = Uint8List.fromList(resolve(g).pixels);
    g.components.clear();
  }

  bool isEmpty(Glyph g) => !resolve(g).pixels.any((v) => v != 0);

  void setGlyphWidth(Glyph g, int newW, {bool anchorRight = false}) {
    newW = newW.clamp(1, 256);
    final h = metrics.height;
    final out = Uint8List(newW * h);
    final shift = anchorRight ? newW - g.width : 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < g.width; x++) {
        final nx = x + shift;
        if (nx >= 0 && nx < newW) out[y * newW + nx] = g.pixels[y * g.width + x];
      }
    }
    g.width = newW;
    g.pixels = out;
  }

  /// True when [g]'s width is set automatically from its ink.
  bool usesAutoWidth(Glyph g) => g.autoWidth && g.advance == null && !metrics.monospace;

  /// Ink extent of [g]'s components alone (own pixels ignored), in glyph columns.
  Box? _componentInk(Glyph g) {
    if (g.components.isEmpty) return null;
    final tmp = Glyph(name: g.name, width: g.width, height: metrics.height)..components = g.components;
    final bv = resolve(tmp);
    return bitmapBox(bv.pixels, bv.width, bv.height);
  }

  /// Store [buf] ([w] columns x metrics.height rows, column 0 = glyph column [left]) as
  /// [g]'s own pixels and choose the glyph's frame: with automatic width the grid is
  /// trimmed to the ink; otherwise it grows to include any ink drawn outside it.
  /// Components and cursive anchors move with the ink.
  /// [trim] and [keepPosition] override what automatic width would choose.
  /// Returns the old column that became column 0.
  int commitFrame(Glyph g, Uint8List buf, int w, int left, {bool? trim, bool? keepPosition}) {
    final h = metrics.height;
    int? lo, hi;
    final own = bitmapBox(buf, w, h);
    if (own != null) {
      lo = own.x0 + left;
      hi = own.x1 + left;
    }
    final cb = _componentInk(g);
    if (cb != null) {
      lo = lo == null || cb.x0 < lo ? cb.x0 : lo;
      hi = hi == null || cb.x1 > hi ? cb.x1 : hi;
    }
    final auto = trim ?? usesAutoWidth(g);
    int x0, x1;
    if (lo == null || hi == null) {
      x0 = 0;
      x1 = g.width - 1;
    } else if (auto) {
      x0 = lo;
      x1 = hi;
    } else {
      x0 = lo < 0 ? lo : 0;
      x1 = hi > g.width - 1 ? hi : g.width - 1;
    }
    if (x1 - x0 + 1 > 256) x1 = x0 + 255;
    final nw = x1 - x0 + 1;
    final out = Uint8List(nw * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < nw; x++) {
        final bx = x + x0 - left;
        if (bx >= 0 && bx < w) out[y * nw + x] = buf[y * w + bx];
      }
    }
    g.pixels = out;
    g.width = nw;
    if (x0 != 0) {
      for (final c in g.components) {
        c.dx -= x0;
      }
      for (final a in g.allAnchors) {
        a.x -= x0;
      }
      // keep the drawing where it was relative to the pen unless the width is automatic
      if (keepPosition ?? !auto) g.xOffset += x0;
    }
    return x0;
  }

  /// True for combining marks: they sit on the letter before them and take no space.
  bool isMark(Glyph g) => g.unicodes.any(isCombiningMark) || g.anchors.keys.any((k) => k.startsWith('_'));

  /// Trim [g] to its ink if its width is automatic.
  void autoFit(Glyph g) {
    if (usesAutoWidth(g)) commitFrame(g, g.pixels, g.width, 0);
  }

  /// Trim [g] to its ink, keeping the drawing where it is relative to the pen.
  void trimToInk(Glyph g) => commitFrame(g, g.pixels, g.width, 0, trim: true, keepPosition: true);

  /// Change ascent/descent of every glyph keeping the baseline fixed.
  void setVertical(int ascent, int descent) {
    ascent = ascent.clamp(1, 200);
    descent = descent.clamp(0, 200);
    final oldAsc = metrics.baseline, oldH = metrics.height;
    final newH = ascent + descent;
    final dy = ascent - oldAsc;
    for (final g in glyphs) {
      final out = Uint8List(g.width * newH);
      for (var y = 0; y < oldH; y++) {
        final ny = y + dy;
        if (ny < 0 || ny >= newH) continue;
        out.setRange(ny * g.width, (ny + 1) * g.width, g.pixels, y * g.width);
      }
      g.pixels = out;
      for (final a in g.allAnchors) {
        a.y += dy;
      }
    }
    metrics.height = newH;
    metrics.baseline = ascent;
    metrics.xHeight = metrics.xHeight.clamp(1, ascent);
    metrics.capHeight = metrics.capHeight.clamp(1, ascent);
  }

  /// Expand @class kerning into concrete pairs; explicit glyph pairs win.
  List<KernPair> expandKerning() {
    final pairs = <String, KernPair>{};
    List<String> members(String n) => n.startsWith('@') ? (kernClasses[n.substring(1)] ?? const []) : [n];
    final classFirst = [
      ...kerning.where((k) => k.left.startsWith('@') || k.right.startsWith('@')),
      ...kerning.where((k) => !k.left.startsWith('@') && !k.right.startsWith('@')),
    ];
    for (final k in classFirst) {
      for (final l in members(k.left)) {
        for (final r in members(k.right)) {
          if (!hasGlyph(l) || !hasGlyph(r)) continue;
          if (k.value == 0) {
            pairs.remove('$l\u0000$r');
          } else {
            pairs['$l\u0000$r'] = KernPair(l, r, k.value);
          }
        }
      }
    }
    return pairs.values.toList();
  }

  int kernValue(String left, String right) {
    var v = 0;
    var explicit = false;
    for (final k in kerning) {
      final lm = k.left.startsWith('@') ? (kernClasses[k.left.substring(1)]?.contains(left) ?? false) : k.left == left;
      final rm = k.right.startsWith('@') ? (kernClasses[k.right.substring(1)]?.contains(right) ?? false) : k.right == right;
      if (!lm || !rm) continue;
      final isExplicit = !k.left.startsWith('@') && !k.right.startsWith('@');
      if (isExplicit || !explicit) {
        v = k.value;
        explicit = explicit || isExplicit;
      }
    }
    return v;
  }

  /// Palette index -> ARGB int. index 1 (ink) returns [ink].
  int colorOf(int index, int ink) {
    if (index <= 0) return 0;
    if (index >= palette.length) return ink;
    final c = palette[index];
    if (c == null || c == 'ink') return ink;
    return parseHexColor(c);
  }

  bool get usesColor => glyphs.any((g) => resolve(g).pixels.any((v) => v > 1));

  // ---------- serialisation ----------
  Map<String, dynamic> toJson() {
    final h = metrics.height;
    return {
      'format': 'fontknight',
      'version': 1,
      'meta': meta.toJson(),
      'metrics': metrics.toJson(),
      'render': render.toJson(),
      'palette': palette,
      'presets': presets,
      if (strikes.isNotEmpty) 'strikes': strikes.map((s) => s.toJson()).toList(),
      'kerning': kerning.map((k) => k.toJson()).toList(),
      'kernClasses': kernClasses,
      'ligatures': ligatures.map((l) => l.toJson()).toList(),
      'substitutions': substitutions.map((s) => s.toJson()).toList(),
      'contextRules': contextRules.map((r) => r.toJson()).toList(),
      'glyphs': glyphs.map((g) {
        final rows = <String>[];
        for (var y = 0; y < h; y++) {
          final sb = StringBuffer();
          for (var x = 0; x < g.width; x++) {
            final v = g.pixels[y * g.width + x];
            sb.write(v < pixelChars.length ? pixelChars[v] : '1');
          }
          rows.add(sb.toString());
        }
        return {
          'name': g.name,
          'unicodes': g.unicodes.map(cpLabel).toList(),
          'width': g.width,
          if (g.advance != null) 'advance': g.advance,
          if (g.xOffset != 0) 'xOffset': g.xOffset,
          if (!g.autoWidth) 'autoWidth': false,
          if (g.components.isNotEmpty) 'components': g.components.map((c) => c.toJson()).toList(),
          if (g.entry != null) 'entry': g.entry!.toJson(),
          if (g.exit != null) 'exit': g.exit!.toJson(),
          if (g.anchors.isNotEmpty) 'anchors': g.anchors.map((k, a) => MapEntry(k, a.toJson())),
          'rows': rows,
        };
      }).toList(),
    };
  }

  String toJsonString() => const JsonEncoder.withIndent(' ').convert(toJson());

  static Project fromJsonString(String s) => fromJson(jsonDecode(s) as Map<String, dynamic>);

  static Project fromJson(Map<String, dynamic> j) {
    if (j['format'] != 'fontknight') throw const FormatException('Not a FontKnight project file');
    final p = Project();
    p.meta.fromJson(Map<String, dynamic>.from(j['meta'] ?? {}));
    p.metrics.fromJson(Map<String, dynamic>.from(j['metrics'] ?? {}));
    p.render.fromJson(Map<String, dynamic>.from(j['render'] ?? {}));
    if (j['palette'] is List) p.palette = (j['palette'] as List).map((e) => e as String?).toList();
    p.presets.addAll(((j['presets'] ?? []) as List).cast<String>());
    for (final k in (j['kerning'] ?? []) as List) {
      p.kerning.add(KernPair(k['left'], k['right'], k['value']));
    }
    (j['kernClasses'] as Map? ?? {}).forEach((k, v) => p.kernClasses[k as String] = (v as List).cast<String>().toList());
    for (final l in (j['ligatures'] ?? []) as List) {
      p.ligatures.add(Ligature((l['components'] as List).cast<String>().toList(), l['glyph'], l['feature'] ?? 'liga'));
    }
    for (final s in (j['substitutions'] ?? []) as List) {
      p.substitutions.add(Substitution(s['from'], s['to'], s['feature']));
    }
    for (final r in (j['contextRules'] ?? []) as List) {
      p.contextRules.add(ContextRule.fromJson(r as Map));
    }
    final h = p.metrics.height;
    for (final gd in (j['glyphs'] ?? []) as List) {
      final unis = ((gd['unicodes'] ?? []) as List).map<int>((u) {
        if (u is int) return u;
        return int.parse(u.toString().replaceFirst(RegExp(r'^U\+', caseSensitive: false), ''), radix: 16);
      }).toList();
      final g = Glyph(name: gd['name'], unicodes: unis, width: gd['width'], height: h);
      g.advance = gd['advance'];
      g.xOffset = gd['xOffset'] ?? 0;
      g.autoWidth = gd['autoWidth'] ?? true;
      g.entry = Anchor.fromJson(gd['entry']);
      g.exit = Anchor.fromJson(gd['exit']);
      (gd['anchors'] as Map? ?? {}).forEach((k, a) => g.anchors[k as String] = Anchor.fromJson(a)!);
      for (final c in (gd['components'] ?? []) as List) {
        g.components.add(Component(c['glyph'], c['dx'], c['dy']));
      }
      final rows = ((gd['rows'] ?? []) as List).cast<String>();
      for (var y = 0; y < h && y < rows.length; y++) {
        final row = rows[y];
        for (var x = 0; x < g.width && x < row.length; x++) {
          final ch = row[x];
          if (ch == '.' || ch == ' ') continue;
          var v = pixelChars.indexOf(ch.toLowerCase());
          if (v < 0) v = 1;
          g.pixels[y * g.width + x] = v;
        }
      }
      p.glyphs.add(g);
    }
    for (final s in (j['strikes'] ?? []) as List) {
      p.strikes.add(fromJson(Map<String, dynamic>.from(s as Map)));
    }
    p.reindex();
    return p;
  }

  Project clone() => fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);
}

int parseHexColor(String s) {
  var h = s.replaceFirst('#', '');
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  final v = int.tryParse(h, radix: 16) ?? 0;
  return h.length == 8 ? v : (0xff000000 | v);
}

String toHexColor(int argb) => '#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0')}';

// ---------- bitmap ops used by the editor ----------
class BitmapOps {
  static Uint8List shift(Uint8List px, int w, int h, int dx, int dy, {bool wrap = false}) {
    final o = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var nx = x + dx, ny = y + dy;
        if (wrap) {
          nx = (nx + w) % w;
          ny = (ny + h) % h;
        }
        if (nx >= 0 && ny >= 0 && nx < w && ny < h) o[ny * w + nx] = px[y * w + x];
      }
    }
    return o;
  }

  static Uint8List flipH(Uint8List px, int w, int h) {
    final o = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        o[y * w + (w - 1 - x)] = px[y * w + x];
      }
    }
    return o;
  }

  static Uint8List flipV(Uint8List px, int w, int h) {
    final o = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      o.setRange((h - 1 - y) * w, (h - y) * w, px, y * w);
    }
    return o;
  }

  /// Italic shear: rows above [baseline] shift right by 1 px every [rowsPerPx] rows
  /// (rows below the baseline shift left), keeping the baseline row fixed.
  static Uint8List slant(Uint8List px, int w, int h, int baseline, int rowsPerPx, {bool reverse = false}) {
    final o = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final up = baseline - 1 - y; // rows above the baseline row
      var dx = up >= 0 ? up ~/ rowsPerPx : -((-up + rowsPerPx - 1) ~/ rowsPerPx);
      if (reverse) dx = -dx;
      for (var x = 0; x < w; x++) {
        final nx = x + dx;
        if (nx >= 0 && nx < w) o[y * w + nx] = px[y * w + x];
      }
    }
    return o;
  }

  static Uint8List bold(Uint8List px, int w, int h) {
    final o = Uint8List.fromList(px);
    for (var y = 0; y < h; y++) {
      for (var x = w - 1; x > 0; x--) {
        if (o[y * w + x] == 0 && px[y * w + x - 1] != 0) o[y * w + x] = px[y * w + x - 1];
      }
    }
    return o;
  }

  static Uint8List outline(Uint8List px, int w, int h, int color) {
    final o = Uint8List.fromList(px);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (px[y * w + x] != 0) continue;
        for (final d in const [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1],
        ]) {
          final nx = x + d[0], ny = y + d[1];
          if (nx >= 0 && ny >= 0 && nx < w && ny < h && px[ny * w + nx] != 0) {
            o[y * w + x] = color;
            break;
          }
        }
      }
    }
    return o;
  }

  static Uint8List flood(Uint8List px, int w, int h, int sx, int sy, int color) {
    final o = Uint8List.fromList(px);
    final target = o[sy * w + sx];
    if (target == color) return o;
    final stack = <int>[sx, sy];
    while (stack.isNotEmpty) {
      final y = stack.removeLast(), x = stack.removeLast();
      if (x < 0 || y < 0 || x >= w || y >= h || o[y * w + x] != target) continue;
      o[y * w + x] = color;
      stack
        ..addAll([x + 1, y])
        ..addAll([x - 1, y])
        ..addAll([x, y + 1])
        ..addAll([x, y - 1]);
    }
    return o;
  }

  static List<List<int>> line(int x0, int y0, int x1, int y1) {
    final pts = <List<int>>[];
    final dx = (x1 - x0).abs(), dy = -(y1 - y0).abs();
    final sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
    var err = dx + dy;
    while (true) {
      pts.add([x0, y0]);
      if (x0 == x1 && y0 == y1) break;
      final e2 = 2 * err;
      if (e2 >= dy) {
        err += dy;
        x0 += sx;
      }
      if (e2 <= dx) {
        err += dx;
        y0 += sy;
      }
    }
    return pts;
  }

  static List<List<int>> rect(int x0, int y0, int x1, int y1, bool filled) {
    final pts = <List<int>>[];
    final ax = x0 < x1 ? x0 : x1, bx = x0 < x1 ? x1 : x0;
    final ay = y0 < y1 ? y0 : y1, by = y0 < y1 ? y1 : y0;
    for (var y = ay; y <= by; y++) {
      for (var x = ax; x <= bx; x++) {
        if (filled || x == ax || x == bx || y == ay || y == by) pts.add([x, y]);
      }
    }
    return pts;
  }

  static List<List<int>> ellipse(int x0, int y0, int x1, int y1, bool filled) {
    final pts = <List<int>>[];
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    final rx = (x1 - x0).abs() / 2 + 0.5, ry = (y1 - y0).abs() / 2 + 0.5;
    bool inside(num x, num y) => ((x - cx) / rx) * ((x - cx) / rx) + ((y - cy) / ry) * ((y - cy) / ry) <= 1;
    final ax = x0 < x1 ? x0 : x1, bx = x0 < x1 ? x1 : x0;
    final ay = y0 < y1 ? y0 : y1, by = y0 < y1 ? y1 : y0;
    for (var y = ay; y <= by; y++) {
      for (var x = ax; x <= bx; x++) {
        if (!inside(x, y)) continue;
        if (filled || !inside(x + 1, y) || !inside(x - 1, y) || !inside(x, y + 1) || !inside(x, y - 1)) pts.add([x, y]);
      }
    }
    return pts;
  }
}
