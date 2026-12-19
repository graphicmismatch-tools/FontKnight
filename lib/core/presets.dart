// Character-set, script and language presets.
import 'model.dart';
import 'unicode_data.dart';

class CharBlock {
  final String id;
  final String name;
  final String script; // OpenType script tag
  final List<List<int>> ranges; // inclusive [start, end]
  final String sample;
  final bool rtl;
  const CharBlock(this.id, this.name, this.script, this.ranges, this.sample, {this.rtl = false});

  List<int> get codepoints {
    final out = <int>[];
    for (final r in ranges) {
      for (var cp = r[0]; cp <= r[1]; cp++) {
        if (isUsableCodepoint(cp)) out.add(cp);
      }
    }
    return out;
  }
}

final RegExp _unusable = RegExp(r'[\p{Cn}\p{Cc}\p{Cs}]', unicode: true);

bool isUsableCodepoint(int cp) {
  if (cp >= 0xE000 && cp <= 0xF8FF) return true; // private use (game icons)
  if (cp >= 0xF0000) return true;
  return !_unusable.hasMatch(String.fromCharCode(cp));
}

const List<CharBlock> charBlocks = [
  CharBlock('ascii', 'Basic Latin (ASCII)', 'latn', [
    [0x20, 0x7E],
  ], 'The quick brown fox jumps over the lazy dog. 0123456789'),
  CharBlock('digits', 'Digits & score symbols', 'DFLT', [
    [0x30, 0x39],
    [0x2B, 0x2E],
    [0x3A, 0x3A],
    [0x25, 0x25],
    [0x78, 0x78],
    [0x20, 0x20],
  ], 'SCORE 012345 x99 +10%'),
  CharBlock('latin1', 'Latin-1 Supplement', 'latn', [
    [0xA0, 0xFF],
  ], 'Ça va? Größe, señor, déjà vu, ¿Qué? £5 ©'),
  CharBlock('latinA', 'Latin Extended-A', 'latn', [
    [0x100, 0x17F],
  ], 'Łódź, Šťastný, Ğüneş, Ővé, Čeština'),
  CharBlock('latinB', 'Latin Extended-B (common)', 'latn', [
    [0x180, 0x24F],
  ], 'Ș ș Ț ț ǅ ǈ ǋ'),
  CharBlock('vietnamese', 'Vietnamese', 'latn', [
    [0x1EA0, 0x1EF9],
    [0x102, 0x103],
    [0x110, 0x111],
    [0x128, 0x129],
    [0x168, 0x169],
    [0x1A0, 0x1A1],
    [0x1AF, 0x1B0],
  ], 'Tiếng Việt có dấu: Xin chào thế giới'),
  CharBlock('combining', 'Combining marks (accents)', 'latn', [
    [0x300, 0x30C],
    [0x323, 0x328],
  ], 'a\u0301 e\u0300 o\u0308'),
  CharBlock('punct', 'General punctuation', 'DFLT', [
    [0x2010, 0x2027],
    [0x2030, 0x203A],
    [0x20AC, 0x20AC],
    [0x2122, 0x2122],
  ], '“Quotes” — dashes… ‰ € ™'),
  CharBlock('greek', 'Greek', 'grek', [
    [0x370, 0x3FF],
  ], 'Γειά σου κόσμε! Ξεσκεπάζω την ψυχοφθόρα βδελυγμία'),
  CharBlock('cyrillic', 'Cyrillic', 'cyrl', [
    [0x400, 0x45F],
    [0x490, 0x491],
  ], 'Съешь же ещё этих мягких французских булок'),
  CharBlock('cyrillicExt', 'Cyrillic (extended)', 'cyrl', [
    [0x460, 0x4FF],
  ], 'Ғ ғ Қ қ Ң ң Ү ү Ұ ұ Һ һ Ә ә Ө ө'),
  CharBlock('armenian', 'Armenian', 'armn', [
    [0x531, 0x58A],
  ], 'Բարեւ աշխարհ'),
  CharBlock('georgian', 'Georgian', 'geor', [
    [0x10D0, 0x10FF],
  ], 'გამარჯობა მსოფლიო'),
  CharBlock(
    'hebrew',
    'Hebrew',
    'hebr',
    [
      [0x5D0, 0x5EA],
      [0x5BE, 0x5BE],
      [0x5F3, 0x5F4],
    ],
    'שלום עולם',
    rtl: true,
  ),
  CharBlock(
    'arabic',
    'Arabic (with positional forms)',
    'arab',
    [
      [0x621, 0x63A],
      [0x640, 0x64A],
      [0x660, 0x669],
      [0x60C, 0x60C],
      [0x61B, 0x61B],
      [0x61F, 0x61F],
    ],
    'مرحبا بالعالم',
    rtl: true,
  ),
  CharBlock(
    'persian',
    'Persian / Urdu additions',
    'arab',
    [
      [0x67E, 0x67E],
      [0x686, 0x686],
      [0x698, 0x698],
      [0x6A9, 0x6A9],
      [0x6AF, 0x6AF],
      [0x6CC, 0x6CC],
      [0x6F0, 0x6F9],
    ],
    'سلام دنیا',
    rtl: true,
  ),
  CharBlock('devanagari', 'Devanagari', 'dev2', [
    [0x900, 0x97F],
  ], 'नमस्ते दुनिया'),
  CharBlock('thai', 'Thai', 'thai', [
    [0xE01, 0xE5B],
  ], 'สวัสดีชาวโลก'),
  CharBlock('hiragana', 'Hiragana', 'kana', [
    [0x3041, 0x3096],
    [0x3099, 0x309F],
  ], 'こんにちは せかい'),
  CharBlock('katakana', 'Katakana', 'kana', [
    [0x30A0, 0x30FF],
  ], 'ゲーム スタート'),
  CharBlock('cjkPunct', 'CJK symbols & punctuation', 'hani', [
    [0x3000, 0x303F],
  ], '「こんにちは。」'),
  CharBlock('fullwidth', 'Fullwidth ASCII', 'hani', [
    [0xFF01, 0xFF5E],
  ], 'ＦＵＬＬＷＩＤＴＨ'),
  CharBlock('hangulJamo', 'Hangul compatibility jamo', 'hang', [
    [0x3131, 0x318E],
  ], 'ㄱㄴㄷㄹㅁㅂㅅㅇㅈ ㅏㅑㅓㅕ'),
  CharBlock('arrows', 'Arrows', 'DFLT', [
    [0x2190, 0x21FF],
  ], '← ↑ → ↓ ↔ ↕'),
  CharBlock('math', 'Math operators (common)', 'DFLT', [
    [0x2200, 0x2222],
    [0x2260, 0x2265],
    [0xB1, 0xB1],
    [0xD7, 0xD7],
    [0xF7, 0xF7],
  ], '∀x ∈ ℝ: x² ≥ 0 ≠ ±'),
  CharBlock('box', 'Box drawing', 'DFLT', [
    [0x2500, 0x257F],
  ], '┌─┬─┐\n│ │ │\n└─┴─┘'),
  CharBlock('blocks', 'Block elements', 'DFLT', [
    [0x2580, 0x259F],
  ], '▀▄█▌▐░▒▓'),
  CharBlock('shapes', 'Geometric shapes', 'DFLT', [
    [0x25A0, 0x25FF],
  ], '■□▲△▶▼◆○●'),
  CharBlock('misc', 'Misc symbols (cards, weather, chess)', 'DFLT', [
    [0x2600, 0x2667],
    [0x2669, 0x266F],
  ], '☀☁☂★☆♠♣♥♦♪♫'),
  CharBlock('gameIcons', 'Game icons (Private Use Area)', 'DFLT', [
    [0xE000, 0xE01F],
  ], ':heart: :coin: :key:'),
];

/// Named icon slots for the game-icons block, with suggested ligature triggers.
const Map<int, String> gameIconNames = {
  0xE000: 'heart',
  0xE001: 'heart_half',
  0xE002: 'heart_empty',
  0xE003: 'coin',
  0xE004: 'gem',
  0xE005: 'key',
  0xE006: 'star',
  0xE007: 'skull',
  0xE008: 'sword',
  0xE009: 'shield',
  0xE00A: 'potion',
  0xE00B: 'bomb',
  0xE00C: 'btn_a',
  0xE00D: 'btn_b',
  0xE00E: 'btn_x',
  0xE00F: 'btn_y',
  0xE010: 'dpad_up',
  0xE011: 'dpad_down',
  0xE012: 'dpad_left',
  0xE013: 'dpad_right',
  0xE014: 'btn_l',
  0xE015: 'btn_r',
  0xE016: 'btn_start',
  0xE017: 'btn_select',
  0xE018: 'mouse_left',
  0xE019: 'mouse_right',
  0xE01A: 'key_enter',
  0xE01B: 'key_esc',
  0xE01C: 'clock',
  0xE01D: 'lock',
  0xE01E: 'check',
  0xE01F: 'cross',
};

class LanguagePreset {
  final String id, name;
  final List<String> blocks;
  final String sample;
  const LanguagePreset(this.id, this.name, this.blocks, this.sample);
}

const List<LanguagePreset> languagePresets = [
  LanguagePreset('en', 'English', ['ascii'], 'The quick brown fox jumps over the lazy dog.'),
  LanguagePreset('weu', 'Western European (FR, DE, ES, IT, PT, NL, Nordic)', [
    'ascii',
    'latin1',
    'punct',
    'combining',
  ], 'Größe, déjà vu, señor, Ærø, ¿Qué tal?'),
  LanguagePreset('ceu', 'Central/Eastern European (PL, CZ, HU, RO, TR, Baltic)', [
    'ascii',
    'latin1',
    'latinA',
    'punct',
    'combining',
  ], 'Zażółć gęślą jaźń. Příliš žluťoučký kůň.'),
  LanguagePreset('vi', 'Vietnamese', ['ascii', 'latin1', 'vietnamese', 'combining'], 'Tiếng Việt có dấu'),
  LanguagePreset('el', 'Greek', ['ascii', 'greek'], 'Γειά σου κόσμε'),
  LanguagePreset('ru', 'Russian / Ukrainian / Bulgarian / Serbian', [
    'ascii',
    'cyrillic',
    'punct',
  ], 'Съешь же ещё этих мягких французских булок'),
  LanguagePreset('kk', 'Central Asian Cyrillic (KK, KY, TG, MN)', ['ascii', 'cyrillic', 'cyrillicExt'], 'Қазақ тілі'),
  LanguagePreset('hy', 'Armenian', ['ascii', 'armenian'], 'Բարեւ աշխարհ'),
  LanguagePreset('ka', 'Georgian', ['ascii', 'georgian'], 'გამარჯობა'),
  LanguagePreset('he', 'Hebrew', ['ascii', 'hebrew'], 'שלום עולם'),
  LanguagePreset('ar', 'Arabic', ['ascii', 'arabic'], 'مرحبا بالعالم'),
  LanguagePreset('fa', 'Persian / Urdu', ['ascii', 'arabic', 'persian'], 'سلام دنیا'),
  LanguagePreset('hi', 'Hindi / Marathi / Nepali (Devanagari)', ['ascii', 'devanagari'], 'नमस्ते दुनिया'),
  LanguagePreset('th', 'Thai', ['ascii', 'thai'], 'สวัสดีชาวโลก'),
  LanguagePreset('ja', 'Japanese kana', ['ascii', 'hiragana', 'katakana', 'cjkPunct'], 'ゲームオーバー　つづける？'),
  LanguagePreset('ko', 'Korean jamo', ['ascii', 'hangulJamo'], 'ㅎㅏㄴㄱㅡㄹ'),
  LanguagePreset('game', 'Game UI (ASCII + arrows + icons + boxes)', [
    'ascii',
    'arrows',
    'box',
    'blocks',
    'gameIcons',
  ], 'PRESS :btn_a: TO START  :heart::heart::heart:'),
  LanguagePreset('score', 'Score / HUD digits only', ['digits'], 'SCORE 0012345'),
];

CharBlock? blockById(String id) {
  for (final b in charBlocks) {
    if (b.id == id) return b;
  }
  return null;
}

/// Which OpenType script tag a code point belongs to (used for GSUB/GPOS script lists).
String scriptOf(int cp) {
  if (cp < 0x250 || (cp >= 0x1E00 && cp <= 0x1EFF)) {
    final isLetter = (cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A) || cp >= 0xC0;
    return isLetter ? 'latn' : 'DFLT';
  }
  if (cp >= 0x370 && cp <= 0x3FF) return 'grek';
  if (cp >= 0x400 && cp <= 0x52F) return 'cyrl';
  if (cp >= 0x530 && cp <= 0x58F) return 'armn';
  if (cp >= 0x590 && cp <= 0x5FF) return 'hebr';
  if ((cp >= 0x600 && cp <= 0x6FF) || (cp >= 0xFB50 && cp <= 0xFEFF)) return 'arab';
  if (cp >= 0x900 && cp <= 0x97F) return 'dev2';
  if (cp >= 0xE00 && cp <= 0xE7F) return 'thai';
  if (cp >= 0x10A0 && cp <= 0x10FF) return 'geor';
  if (cp >= 0x3040 && cp <= 0x30FF) return 'kana';
  if (cp >= 0x3130 && cp <= 0x318F) return 'hang';
  if ((cp >= 0x3000 && cp <= 0x303F) || (cp >= 0xFF00 && cp <= 0xFFEF) || (cp >= 0x4E00 && cp <= 0x9FFF)) return 'hani';
  return 'DFLT';
}

// ---------- Arabic joining ----------
/// Right-joining letters: only isolated and final forms.
const Set<int> arabicRightJoining = {0x622, 0x623, 0x624, 0x625, 0x627, 0x629, 0x62F, 0x630, 0x631, 0x632, 0x648, 0x698};

/// Dual-joining letters: isol, init, medi, fina.
bool isArabicDualJoining(int cp) {
  if (cp == 0x626 || cp == 0x628 || (cp >= 0x62A && cp <= 0x62E) || (cp >= 0x633 && cp <= 0x63A)) return true;
  if ((cp >= 0x641 && cp <= 0x647) || cp == 0x649 || cp == 0x64A || cp == 0x640) return true;
  return const {0x67E, 0x686, 0x6A9, 0x6AF, 0x6CC}.contains(cp);
}

List<String> arabicFormsFor(int cp) {
  if (isArabicDualJoining(cp) && cp != 0x640) return const ['init', 'medi', 'fina'];
  if (arabicRightJoining.contains(cp)) return const ['fina'];
  return const [];
}

// ---------- applying presets ----------
class PresetResult {
  int added = 0, composed = 0, forms = 0, ligatures = 0;
  @override
  String toString() {
    final parts = <String>['$added glyphs added'];
    if (composed > 0) parts.add('$composed accented letters auto-built');
    if (forms > 0) parts.add('$forms Arabic positional forms');
    if (ligatures > 0) parts.add('$ligatures icon ligatures');
    return parts.join(', ');
  }
}

/// Add every glyph of the given blocks that the project doesn't already have.
PresetResult applyBlocks(Project p, List<String> blockIds, {bool autoCompose = true, bool arabicForms = true, bool iconLigatures = true}) {
  final res = PresetResult();
  final newCps = <int>[];
  for (final id in blockIds) {
    final b = blockById(id);
    if (b == null) continue;
    if (!p.presets.contains(id)) p.presets.add(id);
    for (final cp in b.codepoints) {
      if (p.glyphForChar(cp) != null) continue;
      String? name;
      if (gameIconNames.containsKey(cp)) name = 'icon_${gameIconNames[cp]}';
      final g = p.newGlyph(name: name, unicodes: [cp]);
      if (cp >= 0x300 && cp <= 0x36F) {
        g.advance = 0; // combining marks take no space
        g.xOffset = -(g.width + p.metrics.spacing);
      }
      if (cp == 0x20 || cp == 0xA0 || cp == 0x3000)
        g.width = cp == 0x3000 ? p.metrics.height : (p.metrics.defaultWidth * 0.6).round().clamp(1, 99);
      p.addGlyph(g);
      newCps.add(cp);
      res.added++;
    }
  }
  if (autoCompose) res.composed = autoComposeAccents(p, newCps);
  if (arabicForms) res.forms = addArabicForms(p);
  if (iconLigatures && blockIds.contains('gameIcons')) res.ligatures = addIconLigatures(p);
  p.reindex();
  return res;
}

/// For every (empty) precomposed glyph whose base + marks exist, add components.
int autoComposeAccents(Project p, [Iterable<int>? only]) {
  var count = 0;
  final targets = only ?? p.glyphs.expand((g) => g.unicodes).toList();
  for (final cp in targets) {
    final g = p.glyphForChar(cp);
    if (g == null || g.components.isNotEmpty || g.pixels.any((v) => v != 0)) continue;
    final d = decompose(cp);
    if (d == null) continue;
    var baseCp = d.first;
    // use dotless i/j under marks above
    final hasAbove = d.skip(1).any((m) => !belowMarks.contains(m));
    if (hasAbove && baseCp == 0x69 && p.glyphForChar(0x131) != null) baseCp = 0x131;
    if (hasAbove && baseCp == 0x6A && p.glyphForChar(0x237) != null) baseCp = 0x237;
    final base = p.glyphForChar(baseCp);
    if (base == null || p.isEmpty(base)) continue;
    final marks = <Glyph>[];
    var ok = true;
    for (final m in d.skip(1)) {
      final mg = p.glyphForChar(m);
      if (mg == null || p.isEmpty(mg)) {
        ok = false;
        break;
      }
      marks.add(mg);
    }
    if (!ok) continue;
    composeGlyph(p, g, base, marks, d.skip(1).toList());
    count++;
  }
  return count;
}

/// Build [target] from base + stacked marks using components.
void composeGlyph(Project p, Glyph target, Glyph base, List<Glyph> marks, List<int> markCps) {
  final h = p.metrics.height;
  target.components.clear();
  target.pixels = target.pixels..fillRange(0, target.pixels.length, 0);
  if (target.width != base.width) p.setGlyphWidth(target, base.width);
  target.advance = base.advance;
  target.xOffset = base.xOffset;
  target.entry = base.entry?.copy();
  target.exit = base.exit?.copy();
  target.components.add(Component(base.name, 0, 0));
  final bb = p.resolve(base);
  final box = bitmapBox(bb.pixels, bb.width, h)!;
  var top = box.y0, bottom = box.y1;
  for (var i = 0; i < marks.length; i++) {
    final mr = p.resolve(marks[i]);
    final mb = bitmapBox(mr.pixels, mr.width, h);
    if (mb == null) continue;
    final mw = mb.x1 - mb.x0 + 1;
    final dx = ((base.width - mw) / 2).floor() - mb.x0;
    final below = belowMarks.contains(markCps[i]);
    int dy;
    if (below) {
      dy = (bottom + 1) - mb.y0;
      if (mb.y1 + dy >= h) dy = h - 1 - mb.y1;
      bottom = mb.y1 + dy;
    } else {
      dy = (top - 2) - mb.y1; // one pixel gap
      if (mb.y0 + dy < 0) dy = (top - 1) - mb.y1; // no room: touch
      if (mb.y0 + dy < 0) dy = -mb.y0;
      top = mb.y0 + dy;
    }
    target.components.add(Component(marks[i].name, dx, dy));
  }
}

/// Create .init/.medi/.fina glyphs for Arabic letters and register substitutions.
int addArabicForms(Project p) {
  var count = 0;
  for (final g in List.of(p.glyphs)) {
    if (g.unicodes.isEmpty) continue;
    final cp = g.unicodes.first;
    for (final form in arabicFormsFor(cp)) {
      final name = '${g.name}.$form';
      if (!p.hasGlyph(name)) {
        final fg = p.newGlyph(name: name, width: g.width);
        fg.components.add(Component(g.name, 0, 0)); // starts as a copy of the isolated form
        p.addGlyph(fg);
        count++;
      }
      if (!p.substitutions.any((s) => s.from == g.name && s.feature == form)) {
        p.substitutions.add(Substitution(g.name, name, form));
      }
    }
  }
  return count;
}

/// ":heart:" -> heart icon etc. Requires glyphs for ':' and letters.
int addIconLigatures(Project p) {
  var count = 0;
  for (final e in gameIconNames.entries) {
    final icon = p.glyphForChar(e.key);
    if (icon == null) continue;
    if (p.ligatures.any((l) => l.glyph == icon.name)) continue;
    final text = ':${e.value}:';
    final comps = <String>[];
    var ok = true;
    for (final r in text.runes) {
      final g = p.glyphForChar(r);
      if (g == null) {
        ok = false;
        break;
      }
      comps.add(g.name);
    }
    if (!ok) continue;
    p.ligatures.add(Ligature(comps, icon.name, 'liga'));
    count++;
  }
  return count;
}

/// Parse text like "f i" / "fi" / "uni0066 uni0069" into glyph names.
List<String>? parseGlyphSequence(Project p, String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final out = <String>[];
  if (t.contains(' ')) {
    for (final tok in t.split(RegExp(r'\s+'))) {
      final g = p.hasGlyph(tok) ? p.glyph(tok) : (tok.runes.length == 1 ? p.glyphForChar(tok.runes.first) : null);
      if (g == null) return null;
      out.add(g.name);
    }
  } else {
    if (p.hasGlyph(t)) return [t];
    for (final r in t.runes) {
      final g = p.glyphForChar(r);
      if (g == null) return null;
      out.add(g.name);
    }
  }
  return out;
}

/// Resolve "A", "uni0041" or "@class" to a glyph name / class reference.
String? resolveGlyphRef(Project p, String text) {
  final t = text.trim();
  if (t.startsWith('@')) return p.kernClasses.containsKey(t.substring(1)) ? t : null;
  if (p.hasGlyph(t)) return t;
  if (t.runes.length == 1) return p.glyphForChar(t.runes.first)?.name;
  return null;
}
