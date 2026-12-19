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

# BMFont sanity
fnt = open(os.path.join(d, 'Knight_Sample.fnt')).read()
check('char id=65 ' in fnt and 'kerning first=65 second=86 amount=-2' in fnt, 'BMFont chars + kerning')
print('\nFAILURES:' if fails else '\nALL CHECKS PASSED', *fails, sep='\n')
sys.exit(1 if fails else 0)
