"""Independent validation of FontKnight output with fontTools, HarfBuzz and FreeType.
Usage: python3 tool/validate_fonts.py build/sample
"""
import sys, os, io
from fontTools.ttLib import TTFont
import uharfbuzz as hb

d = sys.argv[1] if len(sys.argv) > 1 else 'build/sample'
fails = []
def check(cond, msg):
    print(('  ok   ' if cond else '  FAIL ') + msg)
    if not cond: fails.append(msg)

def shape(path, text, features=None):
    blob = hb.Blob.from_file_path(path)
    font = hb.Font(hb.Face(blob))
    buf = hb.Buffer(); buf.add_str(text); buf.guess_segment_properties()
    hb.shape(font, buf, features or {})
    names = [font.glyph_to_string(i.codepoint) for i in buf.glyph_infos]
    advs = [p.x_advance for p in buf.glyph_positions]
    return names, advs

for fn in ['sample.ttf', 'sample.otf', 'sample-dots.ttf', 'sample-dots.otf', 'sample.woff']:
    path = os.path.join(d, fn)
    print(fn)
    f = TTFont(path)
    # force full decompile of every table
    for tag in f.keys():
        f[tag]
    out = io.StringIO()
    f.saveXML(out)  # decompiles everything
    check('GSUB' in f and 'GPOS' in f and 'kern' in f, 'layout tables present')
    upm = f['head'].unitsPerEm
    check(f.getBestCmap().get(ord('A')) is not None, 'cmap maps A')
    if 'glyf' in f:
        g = f['glyf']['uni0041']
        check(g.numberOfContours >= 1, 'A has contours')
    else:
        cs = f['CFF '].cff.topDictIndex[0].CharStrings['uni0041']
        cs.decompile(); check(len(cs.program) > 4, 'A charstring')
    if fn.endswith('.woff'):
        continue
    names, advs = shape(path, 'fi')
    check(names == ['f_i'], f'liga fi -> {names}')
    names, _ = shape(path, ':heart: :coin:')
    check(names[0] == 'icon_heart' and names[-1] == 'icon_coin', f'icon ligatures -> {names}')
    _, a1 = shape(path, 'AV', {'kern': False})
    _, a2 = shape(path, 'AV')
    check(a2[0] == a1[0] - upm // 12, f'kerning AV {a1} -> {a2}')
    names, _ = shape(path, 'بتب')
    check(names == ['uni0628.init', 'uni062A.medi', 'uni0628.fina'][::-1] or names == ['uni0628.fina', 'uni062A.medi', 'uni0628.init'], f'arabic joining -> {names}')
    names, _ = shape(path, 'é')
    check(names == ['uni00E9'], f'precomposed é -> {names}')
    check('COLR' in f and 'CPAL' in f, 'COLR/CPAL colour layers')

# Pixel cursive: cursive attachment (GPOS curs) + contextual alternates (GSUB calt) + italic flags
def shape_pos(path, text, features=None):
    font = hb.Font(hb.Face(hb.Blob.from_file_path(path)))
    buf = hb.Buffer(); buf.add_str(text); buf.guess_segment_properties()
    hb.shape(font, buf, features or {})
    x, out = 0, []
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        out.append((font.glyph_to_string(info.codepoint), x + pos.x_offset, pos.y_offset))
        x += pos.x_advance
    return out
for fn in ['cursive.ttf', 'cursive.otf']:
    path = os.path.join(d, fn)
    print(fn)
    f = TTFont(path); f.saveXML(io.StringIO())
    u = f['head'].unitsPerEm // 12
    got = shape_pos(path, 'moon lime')
    names = [g[0] for g in got]
    check(names == ['uni006D', 'uni006F', 'uni006F.high', 'uni006E.high', 'space', 'uni006C', 'uni0069', 'uni006D', 'uni0065'], f'calt high-entry alternates -> {names}')
    xs = [g[1] // u for g in got]
    check(xs == [0, 7, 11, 15, 22, 26, 29, 31, 38], f'cursive joins match engine positions -> {xs}')
    got = shape_pos(path, 'on', {'calt': False})
    check(got[1][2] == 4 * u and got[1][1] == 4 * u, f'cursive vertical attach (exit high -> entry low): {got}')
    check(f['post'].italicAngle < 0 and f['OS/2'].fsSelection & 1 and f['head'].macStyle & 2, 'italic flags')

# Raster check with FreeType: render "Hi" at native size and look at the pixels
import freetype
face = freetype.Face(os.path.join(d, 'sample.ttf'))
face.set_pixel_sizes(0, 12)
face.load_char('H', freetype.FT_LOAD_RENDER | freetype.FT_LOAD_TARGET_MONO)
bm = face.glyph.bitmap
rows = []
for y in range(bm.rows):
    row = ''
    for x in range(bm.width):
        byte = bm.buffer[y * bm.pitch + (x >> 3)]
        row += '#' if byte & (0x80 >> (x & 7)) else '.'
    rows.append(row)
print('FreeType render of H @12px:'); print('\n'.join(rows))
check(rows == ['#...#'] * 3 + ['#####'] + ['#...#'] * 3, 'pixel-perfect H at native size')

# Bitmap font formats: FreeType must open every one and give the same pixels as the BDF
def glyph_rows(face, ch):
    flags = freetype.FT_LOAD_RENDER | freetype.FT_LOAD_TARGET_MONO
    if face.get_format() == b'Windows FNT':  # by index: FreeType's character lookup stops short here
        face.load_glyph(ord(ch) - 32 + 1, flags)
    else:
        face.load_char(ch, flags)
    b = face.glyph.bitmap
    r = [''.join('#' if b.buffer[y * b.pitch + (x >> 3)] & (0x80 >> (x & 7)) else '.' for x in range(b.width)) for y in range(b.rows)]
    top = face.glyph.bitmap_top
    while r and '#' not in r[0]: r.pop(0); top -= 1
    while r and '#' not in r[-1]: r.pop()
    if not r: return [], 0, 0, face.glyph.advance.x >> 6  # blank: only the advance matters
    left = min(x.index('#') for x in r if '#' in x)
    right = max(x.rindex('#') for x in r if '#' in x)
    return [x[left:right + 1] for x in r], face.glyph.bitmap_left + left, top, face.glyph.advance.x >> 6

latin = [chr(c) for c in list(range(0x21, 0x7f)) + list(range(0xa1, 0x100))]
def open_at(fn, size):
    f = freetype.Face(os.path.join(d, fn))
    # FreeType adds the line gap to the height of .fnt/.fon, so go by ppem
    f.select_size([s.y_ppem >> 6 for s in f.available_sizes].index(size))
    return f
ref = open_at('sample.bdf', 12)
want = {c: glyph_rows(ref, c) for c in latin if ref.get_char_index(c)}
check(len(want) > 150, f'BDF has {len(want)} Latin characters')
for fn in ['sample.pcf', 'sample.fnt', 'sample.fon', 'sample.otb', 'sample-strikes.ttf', 'sample-strikes.otf']:
    f = open_at(fn, 12)
    bad = [c for c in want if glyph_rows(f, c) != want[c]]
    if fn in ('sample.fnt', 'sample.fon'):  # no bearings: ink left of the pen or past the advance is cut
        bad = [c for c in bad if want[c][1] >= 0 and want[c][1] + len((want[c][0] or [''])[0]) <= want[c][3]]
    check(not bad, f'{fn}: same pixels and advances as the BDF {bad[:10]}')
for fn in ['sample-strikes.ttf', 'sample.otb']:
    f = open_at(fn, 24)
    rows, _, _, adv = glyph_rows(f, 'H')
    check(rows == ['##......##'] * 6 + ['#' * 10] * 2 + ['##......##'] * 6 and adv == 2 * want['H'][3], f'{fn}: 24 px strike')
check(len(freetype.Face(os.path.join(d, 'sample.fon'), 1).available_sizes) == 1, 'FON holds a second size')
for fn in ['sample.otb', 'sample-strikes.ttf', 'sample-strikes.otf', 'marks.ttf']:
    TTFont(os.path.join(d, fn)).saveXML(io.StringIO())

# Mark positioning, and the same thing through the exported feature file
from fontTools.feaLib.builder import addOpenTypeFeatures
want_marks = [l.split() for l in open(os.path.join(d, 'marks.txt')).read().splitlines()]
path = os.path.join(d, 'marks.ttf')
f = TTFont(path); u = f['head'].unitsPerEm // 12
check(f['OS/2'].usWeightClass == 900 and f['head'].macStyle & 1 and f['name'].getDebugName(16) == 'Knight Marks', 'weight class and typographic family')
check(f['GDEF'].table.GlyphClassDef.classDefs['uni0301'] == 3, 'GDEF mark class')
def same_marks(path, label):
    got = sorted((n, x // u, -y // u) for n, x, y in shape_pos(path, 'a\u0301o\u0302\u0301'))
    exp = sorted((n, int(x), int(y)) for n, x, y in want_marks)
    check(got == exp, f'{label}: marks sit where the editor shows them {got}')
same_marks(path, 'marks.ttf')
def same_rtl(path, label):
    exp = open(os.path.join(d, 'rtl.txt')).read().splitlines()
    got = [' '.join(str(x // u) for _, x, _ in shape_pos(path, t)) for t in ['\u0631\u062f', '\u0623\u062f']]
    check(got == exp, f'{label}: right-to-left kerning closes the gap between the two letters {got}')
same_rtl(path, 'marks.ttf')
for tag in ('GSUB', 'GPOS', 'GDEF', 'kern'):
    if tag in f: del f[tag]
addOpenTypeFeatures(f, os.path.join(d, 'marks.fea'))
fea = os.path.join(d, 'marks-fea.ttf'); f.save(fea)
same_marks(fea, 'marks.fea')
same_rtl(fea, 'marks.fea')
for text in ['fi', 'AV', 'بتب', ':heart:']:
    check(shape(fea, text) == shape(path, text), f'marks.fea shapes {text} like the built font')
path = os.path.join(d, 'cursive.ttf'); f = TTFont(path)
for tag in ('GSUB', 'GPOS'): del f[tag]
addOpenTypeFeatures(f, os.path.join(d, 'cursive.fea'))
fea = os.path.join(d, 'cursive-fea.ttf'); f.save(fea)
check(shape_pos(fea, 'moon lime') == shape_pos(path, 'moon lime'), 'cursive.fea joins like the built font')

# BMFont sanity
fnt = open(os.path.join(d, 'Knight_Sample.fnt')).read()
check('char id=65 ' in fnt and 'kerning first=65 second=86 amount=-2' in fnt, 'BMFont chars + kerning')
print('\nFAILURES:' if fails else '\nALL CHECKS PASSED', *fails, sep='\n')
sys.exit(1 if fails else 0)
