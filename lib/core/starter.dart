// Built-in starter font: a hand-drawn 5x7 pixel face (12 px tall, baseline at row 10).
// Block format: header line = character, or U+XXXX, optional "@row" (first row, default 3)
// and "w=N" (width for empty glyphs); then pixel rows ('.' empty, '#' ink, digits = palette).
import 'model.dart';
import 'presets.dart';

const String _starterData = r'''
U+0020 w=3

A
.###.
#...#
#...#
#####
#...#
#...#
#...#

B
####.
#...#
#...#
####.
#...#
#...#
####.

C
.###.
#...#
#....
#....
#....
#...#
.###.

D
####.
#...#
#...#
#...#
#...#
#...#
####.

E
#####
#....
#....
####.
#....
#....
#####

F
#####
#....
#....
####.
#....
#....
#....

G
.###.
#...#
#....
#.###
#...#
#...#
.####

H
#...#
#...#
#...#
#####
#...#
#...#
#...#

I
###
.#.
.#.
.#.
.#.
.#.
###

J
..###
...#.
...#.
...#.
...#.
#..#.
.##..

K
#...#
#..#.
#.#..
##...
#.#..
#..#.
#...#

L
#....
#....
#....
#....
#....
#....
#####

M
#...#
##.##
#.#.#
#.#.#
#...#
#...#
#...#

N
#...#
#...#
##..#
#.#.#
#..##
#...#
#...#

O
.###.
#...#
#...#
#...#
#...#
#...#
.###.

P
####.
#...#
#...#
####.
#....
#....
#....

Q
.###.
#...#
#...#
#...#
#.#.#
#..#.
.##.#

R
####.
#...#
#...#
####.
#.#..
#..#.
#...#

S
.####
#....
#....
.###.
....#
....#
####.

T
#####
..#..
..#..
..#..
..#..
..#..
..#..

U
#...#
#...#
#...#
#...#
#...#
#...#
.###.

V
#...#
#...#
#...#
#...#
#...#
.#.#.
..#..

W
#...#
#...#
#...#
#.#.#
#.#.#
#.#.#
.#.#.

X
#...#
#...#
.#.#.
..#..
.#.#.
#...#
#...#

Y
#...#
#...#
.#.#.
..#..
..#..
..#..
..#..

Z
#####
....#
...#.
..#..
.#...
#....
#####

a @5
.###.
....#
.####
#...#
.####

b
#....
#....
####.
#...#
#...#
#...#
####.

c @5
.####
#....
#....
#....
.####

d
....#
....#
.####
#...#
#...#
#...#
.####

e @5
.###.
#...#
#####
#....
.###.

f
..##
.#..
####
.#..
.#..
.#..
.#..

g @5
.####
#...#
#...#
#...#
.####
....#
####.

h
#....
#....
####.
#...#
#...#
#...#
#...#

i
.#.
...
##.
.#.
.#.
.#.
###

j
...#
....
..##
...#
...#
...#
...#
#..#
.##.

k
#...
#...
#..#
#.#.
##..
#.#.
#..#

l
##.
.#.
.#.
.#.
.#.
.#.
###

m @5
##.#.
#.#.#
#.#.#
#.#.#
#.#.#

n @5
####.
#...#
#...#
#...#
#...#

o @5
.###.
#...#
#...#
#...#
.###.

p @5
####.
#...#
#...#
#...#
####.
#....
#....

q @5
.####
#...#
#...#
#...#
.####
....#
....#

r @5
#.##
##..
#...
#...
#...

s @5
.####
#....
.###.
....#
####.

t
.#..
.#..
####
.#..
.#..
.#..
..##

u @5
#...#
#...#
#...#
#...#
.####

v @5
#...#
#...#
#...#
.#.#.
..#..

w @5
#...#
#...#
#.#.#
#.#.#
.#.#.

x @5
#...#
.#.#.
..#..
.#.#.
#...#

y @5
#...#
#...#
#...#
#...#
.####
....#
.###.

z @5
#####
...#.
..#..
.#...
#####

U+0131 @5
##.
.#.
.#.
.#.
###

U+0237 @5
..##
...#
...#
...#
...#
#..#
.##.

0
.###.
#...#
#..##
#.#.#
##..#
#...#
.###.

1
..#..
.##..
..#..
..#..
..#..
..#..
.###.

2
.###.
#...#
....#
...#.
..#..
.#...
#####

3
####.
....#
....#
.###.
....#
....#
####.

4
...#.
..##.
.#.#.
#..#.
#####
...#.
...#.

5
#####
#....
####.
....#
....#
#...#
.###.

6
..##.
.#...
#....
####.
#...#
#...#
.###.

7
#####
....#
...#.
..#..
.#...
.#...
.#...

8
.###.
#...#
#...#
.###.
#...#
#...#
.###.

9
.###.
#...#
#...#
.####
....#
...#.
.##..

!
#
#
#
#
#
.
#

"
#.#
#.#

#
.#.#.
.#.#.
#####
.#.#.
#####
.#.#.
.#.#.

$
..#..
.####
#.#..
.###.
..#.#
####.
..#..

%
##...
##..#
...#.
..#..
.#...
#..##
...##

&
.##..
#..#.
#.#..
.#...
#.#.#
#..#.
.##.#

'
#
#

(
..#
.#.
#..
#..
#..
.#.
..#

)
#..
.#.
..#
..#
..#
.#.
#..

*
.....
..#..
#.#.#
.###.
#.#.#
..#..

+ @4
.....
..#..
..#..
#####
..#..
..#..

, @8
.#
.#
#.

- @7
####

. @9
#

/
....#
....#
...#.
..#..
.#...
#....
#....

: @6
#
.
.
#

; @6
.#
..
..
.#
#.

<
...#
..#.
.#..
#...
.#..
..#.
...#

= @6
####
....
####

>
#...
.#..
..#.
...#
..#.
.#..
#...

?
.###.
#...#
....#
...#.
..#..
.....
..#..

@
.###.
#...#
#.###
#.#.#
#.###
#....
.####

[
###
#..
#..
#..
#..
#..
###

\
#....
#....
.#...
..#..
...#.
....#
....#

]
###
..#
..#
..#
..#
..#
###

^
..#..
.#.#.
#...#

_ @11
#####

`
#.
.#

{
..#
.#.
.#.
#..
.#.
.#.
..#

|
#
#
#
#
#
#
#
#

}
#..
.#.
.#.
..#
.#.
.#.
#..

~ @6
.##.#
#..#.

U+0300
#.
.#

U+0301
.#
#.

U+0302
.#.
#.#

U+0303
.#.#
#.#.

U+0304
####

U+0306
#..#
.##.

U+0307
#

U+0308
#.#

U+030A
.#.
#.#
.#.

U+030B
.#.#
#.#.

U+030C
#.#
.#.

U+0323
#

U+0327 @10
.#
##

U+0328 @10
#.
.#

U+E000
.##.##.
2222222
2222222
2222222
.22222.
..222..
...2...

U+E003
.3333.
333363
333363
333363
333363
333333
.3333.
''';

/// Create a project pre-filled with the built-in starter font.
Project createStarterProject({String family = 'My Pixel Font'}) {
  final p = Project();
  p.meta.family = family;
  p.metrics
    ..height = 12
    ..baseline = 10
    ..xHeight = 5
    ..capHeight = 7
    ..lineGap = 1
    ..spacing = 1
    ..defaultWidth = 5;
  loadStarterGlyphs(p);
  // a few classic kerning pairs
  void k(String a, String b, int v) {
    final ga = p.glyphForChar(a.runes.first), gb = p.glyphForChar(b.runes.first);
    if (ga != null && gb != null) p.kerning.add(KernPair(ga.name, gb.name, v));
  }

  for (final pair in [
    'AV',
    'VA',
    'AW',
    'WA',
    'AY',
    'YA',
    'LT',
    'LY',
    'Ty',
    'Te',
    'To',
    'Ta',
    'Yo',
    'Ya',
    'Ve',
    'Vo',
    'r.',
    'r,',
    'F.',
    'P.',
    'T.',
    'T,',
    'Y.',
    'V.',
  ]) {
    k(pair[0], pair[1], -1);
  }
  // demo: "fi" ligature glyph drawn from f + dotless i
  final f = p.glyphForChar(0x66), i = p.glyphForChar(0x69);
  if (f != null && i != null) {
    final fi = p.newGlyph(name: 'f_i', width: 6);
    const rows = ['..###.', '.#..#.', '####..', '.#..#.', '.#..#.', '.#..#.', '.#.###'];
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < 6; x++) {
        if (rows[y][x] == '#') fi.set(x, y + 3, p.metrics.height, 1);
      }
    }
    p.addGlyph(fi);
    p.ligatures.add(Ligature([f.name, i.name], fi.name, 'liga'));
  }
  p.presets.add('ascii');
  applyBlocks(p, ['ascii', 'gameIcons'], iconLigatures: true);
  p.reindex();
  return p;
}

void loadStarterGlyphs(Project p) {
  final h = p.metrics.height;
  for (final block in _starterData.trim().split(RegExp(r'\n\s*\n'))) {
    final lines = block.split('\n');
    final header = lines.first.trim();
    final rows = lines.skip(1).map((l) => l.trimRight()).where((l) => l.isNotEmpty).toList();
    // header: char or U+XXXX, then options
    final m = RegExp(r'^(U\+[0-9A-Fa-f]+|\S)(.*)$').firstMatch(header)!;
    final key = m.group(1)!;
    final opts = m.group(2)!;
    final cp = key.startsWith('U+') && key.length > 2 ? int.parse(key.substring(2), radix: 16) : key.runes.first;
    final startRow = int.tryParse(RegExp(r'@(\d+)').firstMatch(opts)?.group(1) ?? '') ?? 3;
    final width =
        int.tryParse(RegExp(r'w=(\d+)').firstMatch(opts)?.group(1) ?? '') ?? rows.fold<int>(1, (a, r) => r.length > a ? r.length : a);
    String? name;
    if (gameIconNames.containsKey(cp)) name = 'icon_${gameIconNames[cp]}';
    final g = p.newGlyph(name: name, unicodes: [cp], width: width);
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < rows[y].length && x < width; x++) {
        final ch = rows[y][x];
        if (ch == '.') continue;
        final v = ch == '#' ? 1 : int.tryParse(ch) ?? 1;
        g.set(x, y + startRow, h, v);
      }
    }
    if (cp >= 0x300 && cp <= 0x36F) {
      g.advance = 0;
      g.xOffset = -(width + p.metrics.spacing);
    }
    p.addGlyph(g);
  }
}

// ---------------- pixel cursive demo ----------------
// Each entry: rows for x-height rows 5..9 (plus optional ascender rows 3..4 given with "@3"),
// entry/exit anchors as pixel cells. Letters join on the baseline; "o" exits at the top,
// so a contextual rule (calt) swaps the next letter for its ".high" form that enters at the top.
const String _cursiveData = r'''
n entry=0,9 exit=5,9
.###..
.#..#.
.#..#.
.#..#.
##..##

n.high entry=0,5 exit=5,9
####..
.#..#.
.#..#.
.#..#.
.#..##

u entry=0,9 exit=5,9
.#..#.
.#..#.
.#..#.
.#..#.
#.##.#

u.high entry=0,5 exit=5,9
##..#.
.#..#.
.#..#.
.#..#.
..##.#

o entry=0,9 exit=4,5
..###
.#..#
.#..#
.#..#
#.##.

o.high entry=0,5 exit=4,5
#.###
.#..#
.#..#
.#..#
..##.

i @3 entry=0,9 exit=2,9
.#.
...
.#.
.#.
.#.
.#.
#.#

i.high @3 entry=0,5 exit=2,9
.#.
...
##.
.#.
.#.
.#.
..#

e entry=0,9 exit=4,9
..##.
.#..#
.###.
.#...
#.###

e.high entry=0,5 exit=4,9
####.
.#..#
.###.
.#...
..###

l @3 entry=0,9 exit=3,9
..#.
.#.#
.#.#
.##.
.#..
.#..
#.##

l.high @3 entry=0,5 exit=3,9
..#.
.#.#
##.#
.##.
.#..
.#..
..##

m entry=0,9 exit=7,9
.##.##..
.#.#..#.
.#.#..#.
.#.#..#.
##.#..##

m.high entry=0,5 exit=7,9
###.##..
.#.#..#.
.#.#..#.
.#.#..#.
.#.#..##
''';

/// A small connected-script ("pixel cursive") demo built on the starter font.
Project createCursiveDemo() {
  final p = createStarterProject(family: 'Knight Script');
  p.ligatures.removeWhere((l) => l.glyph == 'f_i');
  p.removeGlyph('f_i');
  final h = p.metrics.height;
  for (final block in _cursiveData.trim().split(RegExp(r'\n\s*\n'))) {
    final lines = block.split('\n');
    final head = lines.first.trim().split(RegExp(r'\s+'));
    final rows = lines.skip(1).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final key = head.first;
    var start = 5;
    Anchor? entry, exit;
    for (final opt in head.skip(1)) {
      if (opt.startsWith('@')) start = int.parse(opt.substring(1));
      if (opt.startsWith('entry=')) {
        final v = opt.substring(6).split(',').map(int.parse).toList();
        entry = Anchor(v[0], v[1]);
      }
      if (opt.startsWith('exit=')) {
        final v = opt.substring(5).split(',').map(int.parse).toList();
        exit = Anchor(v[0], v[1]);
      }
    }
    final base = key.split('.').first;
    final cp = base.runes.first;
    final name = key.contains('.') ? '${glyphNameFor(cp)}.${key.split('.').last}' : glyphNameFor(cp);
    var g = p.glyph(name);
    if (g == null) {
      g = p.newGlyph(name: name, unicodes: key.contains('.') ? [] : [cp], width: rows.first.length);
      p.addGlyph(g);
    }
    p.setGlyphWidth(g, rows.first.length);
    g.pixels.fillRange(0, g.pixels.length, 0);
    g.components.clear();
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < rows[y].length; x++) {
        if (rows[y][x] == '#') g.set(x, y + start, h, 1);
      }
    }
    g.entry = entry;
    g.exit = exit;
  }
  String n(String ch) => glyphNameFor(ch.runes.first);
  p.kernClasses['join'] = [for (final c in 'nuoielm'.split('')) n(c)];
  p.kernClasses['highExit'] = [n('o'), '${n('o')}.high'];
  p.contextRules.add(ContextRule(backtrack: ['@highExit'], target: '@join', replacement: '.high'));
  // accented letters built from these keep joining (anchors are inherited)
  for (final g in p.glyphs) {
    if (g.components.isNotEmpty && g.components.first.dx == 0) {
      final base = p.glyph(g.components.first.glyph);
      if (base != null && (base.entry != null || base.exit != null)) {
        p.setGlyphWidth(g, base.width);
        g.entry = base.entry?.copy();
        g.exit = base.exit?.copy();
      }
    }
  }
  p.reindex();
  return p;
}
