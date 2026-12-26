# FontKnight

A pixel & raster font maker for games and apps. Draw glyphs on a pixel grid and get real font
files out: **TTF, OTF, WOFF, BMFont, sprite sheets, and the classic bitmap formats BDF, PCF, OTB and Windows
FON**. Kerning, ligatures, alternates,
contextual forms, cursive joining and colour all work.

FontKnight is a native app for **Windows, macOS, Linux and Android**, built from one Flutter
codebase. The font engine is plain Dart with no platform code, so every platform writes the same
files.

## Features

**Editing**
- Pixel editor with pencil, eraser, line, rectangle, ellipse, fill, colour picker and move tools,
  plus mirror drawing, onion skin and undo/redo. Mouse, touch and stylus all work (right-click or
  the stylus eraser end erases).
- Guides for baseline, x-height, cap height and advance, and an **in-context strip** that shows
  the glyph between neighbours (`HAHAH`, `nonon`).
- Transforms: shift, flip, rotate, embolden, outline, **slant (italicize)**.
- **Work on many glyphs at once**: Ctrl/Shift-click or long-press to select, then transform, copy,
  paste, set spacing, link, unlink or delete them together.
- **Several pixel sizes in one font** (Font page): draw 8, 12 and 16 px versions and export them
  together. New sizes start as a scaled copy, blank, or from a bitmap font file.
- **Check the font** (Files page) finds blank glyphs, duplicate characters, broken references,
  parts that are cut off, uneven digits and look-alike characters, with one-click fixes where
  that is safe. **Compare** shows what differs from another font file; **Merge** fills gaps from it.
- **Components**: composite glyphs (é = e + ´) that update when their parts change.
- **Colour palette**: colour 1 is "ink" and follows the text colour. Other colours become
  COLR/CPAL layers in TTF/OTF and real colours in PNG exports.

**Built-in help** (the ? button or F1): a guide to every page, an illustrated glossary (baseline, cap line,
x-height, advance, kerning, ligature, …), shortcuts, and search. A small ? beside a setting explains it.

**Languages & scripts**: one-click presets add every character a language needs:
- English, Western/Central European, Vietnamese
- Greek, Cyrillic, Armenian, Georgian
- Hebrew, Arabic and Persian/Urdu (initial/medial/final forms created for you)
- Devanagari, Thai, Japanese kana, Korean jamo
- Game UI, HUD digits, box drawing, arrows, and **game icons** in the Private Use Area. Typing
  `:heart:`, `:coin:` or `:btn_a:` gives the icon through ligatures.
- Accented letters are **built automatically** from base letters + combining marks.

**Typography** (all exported as real OpenType features)

| Feature | In the font |
|---|---|
| Kerning pairs and classes (`@round`), auto-kerning suggestions from pixel profiles | GPOS `kern` + legacy `kern` table |
| Ligatures (`liga`, `dlig`, `rlig`, `calt`, `hlig`), pre-drawn from their parts | GSUB type 4 |
| Alternates: stylistic sets `ss01`–`ss20`, `salt`, `smcp`, `case`, `zero`, `tnum`, … | GSUB type 1 |
| Arabic positional forms | GSUB `isol/init/medi/fina` |
| **Contextual alternates** (glyph X after/before Y), e.g. cursive entry variants | GSUB type 6 chaining context (`calt`, `rclt`, …) |
| **Cursive attachment** for connected scripts: entry/exit anchors | GPOS type 3 `curs` (LTR and RTL) |
| **Mark positioning** (accents and vowel signs on any letter, stacked marks), placed automatically or by hand | GPOS `mark`/`mkmk` + `GDEF` |
| Weight, width, vendor ID; styles beyond bold/italic grouped correctly | `OS/2`, `name` |
| Italic: style flags, italic angle, caret slope | `OS/2`, `head`, `post`, `hhea` |
| Colour pixels | `COLR`/`CPAL` v0 |

The kerning page has a **spacing editor**: type a word, tap a letter, and adjust its kerning or
side spacing in place.

**Pixel styles** for outline fonts: square (merged into clean contours, no overlaps), dot/LED,
rounded or diamond pixels, at any pixel size.

## Pixel cursive (connected scripts)

1. **New → Pixel cursive demo** gives a working example (`moon`, `lime`, `mellon`).
2. In the Glyphs tab, use the **entry** (→]) and **exit** ([→) tools to mark where a letter
   connects. The next letter is positioned so its *entry pixel lands on this letter's exit
   pixel*, even when the two are at different heights. *Font → Make lowercase connect* adds
   baseline joins to every letter at once.
3. When a letter exits at a different height (like the high exit of `o`), make a variant (e.g.
   `n.high`, via Alternates or Duplicate). Then add a **Contextual** rule:
   after `@highExit`, `@join` → `.high`.
4. The engine preview, the system text preview and the exported fonts all join the same way. The
   test suite checks this against HarfBuzz.

## Export formats

| Format | Use it for |
|---|---|
| `.ttf` / `.otf` | Unity, Godot, Unreal, GameMaker, Defold, LÖVE, web, iOS/Android apps, desktop. Pixel-perfect at multiples of the grid height (e.g. 12, 24, 36 px) with anti-aliasing off. |
| `.woff` | Websites and HTML5 games |
| BMFont (`.fnt` text / XML / JSON + PNG atlas) | Phaser, LibGDX, MonoGame, Godot, Defold, Cocos, Love2D, Unity (via importers). Scalable ×1–×16, white ink for tinting. |
| Sprite sheet (`.png` + `.json`) | Custom renderers. Includes metrics, kerning, ligatures, contextual rules and cursive anchors. |
| `.bdf` | X11, embedded / microcontroller font converters (u8g2, LVGL) |
| `.pcf` | Compiled BDF for X11, SDL_ttf, pygame and other FreeType programs |
| `.otb` | Bitmap-only OpenType with every pixel size: Linux terminals and desktops |
| `.fon` | Windows bitmap font with every pixel size, in CP1252 or CP437: consoles, PuTTY, old games. No side bearings or kerning; 224 characters at most (255 in CP437). |
| `.ttf` / `.otf` with embedded bitmaps | Outlines plus the exact pixels (EBDT/EBLC), for Windows and FreeType programs |
| `.fea` | Kerning, ligatures, alternates, joins and marks as an OpenType feature file for other font tools |
| `.fontknight` | The project itself: plain JSON, readable in diffs and version control |

**Importing** works from sprite-sheet images (slicing grid, optional colours), from any TTF/OTF
(rasterized at a chosen pixel size), or from bitmap fonts: BDF, PCF, FNT, FON, OTB and TTF/OTF with
embedded bitmaps, including every size they hold and older character sets such as KOI8-R.

## Building

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) 3.50 or newer.

```sh
flutter pub get
flutter run                      # run on this machine / a connected Android device
flutter build windows            # on Windows (Visual Studio with C++ workload)
flutter build macos              # on macOS (Xcode)
flutter build linux              # on Linux (clang, cmake, ninja, libgtk-3-dev)
flutter build apk                # Android (Android SDK, Java 17)
```

[GitHub Actions](.github/workflows/build.yml) builds all four platforms on every push and
attaches them to a GitHub release when you push a `v*` tag. Android release builds are signed
with the debug key until you configure your own signing in `android/app/build.gradle.kts`.

## Testing

```sh
flutter test                                  # model, shaping, font structure, importers, UI smoke test
dart run tool/build_sample.dart build/sample  # writes sample TTF/OTF/WOFF/BMFont/BDF + a cursive font
pip install fonttools uharfbuzz freetype-py opentype-sanitizer
python3 tool/validate_fonts.py build/sample   # independent checks
python3 -m ots build/sample/sample.ttf        # the sanitizer Chrome/Firefox use
```

`validate_fonts.py` checks the output independently of FontKnight's own code:
- fontTools parses every table.
- HarfBuzz must produce the expected ligatures, kerning, Arabic joining, contextual alternates
  and cursive positions.
- FreeType must render the glyphs pixel-perfect at their native size, and must read the same pixels
  from the PCF, FNT, FON, OTB and embedded-bitmap files as from the BDF.
- The feature file is compiled with fontTools and must shape text like the built font.

## Code layout

```
lib/core/      font engine (pure Dart, no Flutter)
  model.dart         project, glyphs, anchors, rules, JSON format, bitmap ops
  presets.dart       scripts & language presets, accent composition, Arabic forms
  outline.dart       pixels -> contours (merged squares, dots, rounded, diamond)
  sfnt.dart          TTF/OTF/WOFF writer (all tables, checksums)
  cff.dart           CFF / Type 2 charstrings for .otf
  layout.dart        GSUB/GPOS: single, ligature, chaining context, pair, cursive, marks
  shaper.dart        engine-style shaper for pixel-exact previews
  bitmap_export.dart BMFont, sprite sheet, BDF, PNG encoder
  bitmap_fonts.dart  PCF, FNT/FON, EBDT/EBLC (OTB) read and write, pixel sizes
  codepages.dart     older character sets, for importing
  batch.dart         transforms, spacing, copy/paste, automatic mark anchors
  check.dart         find problems, compare, merge
  fea.dart           OpenType feature file export
  importers.dart     BDF import, sprite-sheet slicing, auto-kerning
  starter.dart       built-in starter font and pixel cursive demo
lib/ui/        Flutter app (responsive: desktop 3-pane, tablet 2-pane, phone tabs)
  help_content.dart  all help text: guides, terms, shortcuts
tool/          sample builder + Python validator
```
