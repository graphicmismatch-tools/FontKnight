// The text of the in-app help: guides, terms and shortcuts. Layout is in help_page.dart.
import 'package:material_ui/material_ui.dart';

/// A small drawing shown next to a term.
enum HelpFigure { lines, widths, kerning, ligature, components, cursive, marks, sizes, monospace, slant }

class HelpTerm {
  /// Stable key, used by [HelpButton] and [see].
  final String id;
  final String name;

  /// Other names for the same thing, found by search.
  final List<String> aliases;
  final String text;

  /// Where it is in the app.
  final String? where;
  final List<String> see;
  final HelpFigure? figure;
  const HelpTerm(this.id, this.name, this.text, {this.aliases = const [], this.where, this.see = const [], this.figure});
}

class HelpGroup {
  final String title;
  final IconData icon;
  final List<HelpTerm> terms;
  const HelpGroup(this.title, this.icon, this.terms);
}

class HelpTopic {
  final String title;
  final IconData icon;

  /// The app page this topic explains (index in the navigation), if any.
  final int? page;
  final String intro;

  /// Heading and explanation.
  final List<(String, String)> points;
  final List<String> see;
  const HelpTopic(this.title, this.icon, this.intro, this.points, {this.page, this.see = const []});
}

const helpTopics = [
  HelpTopic(
    'Make your first font',
    Icons.flag_outlined,
    'A new project is already a working font. Change it into yours, then export it.',
    [
      ('1. Pick a starting point', 'Files > New offers a ready-drawn 5×7 font, a cursive demo, and blank grids from 3×5 to 32 px.'),
      ('2. Add your languages', 'On the Font page, tap a language to add every character it needs. Accented letters are built for you.'),
      ('3. Draw', 'On the Glyphs page, pick a letter and draw. The strip under the grid shows it between other letters as you work.'),
      ('4. Fix the spacing', 'On the Typography page, type a word and adjust the gaps that look wrong. Auto-kerning gives you a start.'),
      ('5. Check', 'On the Files page, Find problems lists blank glyphs, duplicates and more, with one-tap fixes where that is safe.'),
      ('6. Export', 'On the Files page, choose TTF for most games and apps. Save the project too: it is the file you can edit later.'),
    ],
    see: ['glyph', 'baseline', 'kerning', 'outline-font'],
  ),
  HelpTopic(
    'Glyphs: draw letters',
    Icons.grid_on_outlined,
    'The list holds every glyph in the font. The grid is where you draw the selected one.',
    [
      (
        'Draw and erase',
        'Use the pencil, line, shape and fill tools. Right-click or the eraser end of a pen erases with any drawing tool.',
      ),
      (
        'Draw past the edge',
        'The glyph gets wider by itself. Drawing above or below the line height asks first, because that makes every glyph taller.',
      ),
      (
        'Coloured lines on the grid',
        'They mark the baseline, x-height, cap height and advance. Turn them on or off in the view menu (eye icon).',
      ),
      (
        'Mirror and transform',
        'Mirror draws both halves at once. The transform menu shifts, flips, rotates, slants or thickens the glyph.',
      ),
      (
        'Change many glyphs at once',
        'Ctrl/Shift-click, or long-press on a touch screen, to select several. Edit all then transforms, spaces, copies or deletes them.',
      ),
      ('Reuse drawings', 'Paste as reference makes a copy that follows the original, so changing e also changes é.'),
      (
        'Properties',
        'Width, joins, anchors, components, name and Unicode value. On small screens, open them with the sliders icon at the top.',
      ),
    ],
    page: 0,
    see: ['glyph', 'baseline', 'x-height', 'cap-height', 'advance', 'component', 'onion-skin'],
  ),
  HelpTopic(
    'Font: languages, sizes and style',
    Icons.tune_outlined,
    'Settings for the whole font.',
    [
      ('Languages & scripts', 'Adds missing characters. Glyphs you have already drawn are never overwritten.'),
      ('Font info', 'The names shown in font menus, plus weight, width, designer and license.'),
      ('Metrics', 'The heights and spacing every glyph shares. Changing ascent or descent adds or removes rows in every glyph.'),
      ('Pixel sizes', 'Draw the same font at several sizes, such as 8 and 16 px. Edit switches the whole app to that size.'),
      ('Pixel style', 'Draws each pixel as a square, dot, rounded square or diamond in TTF, OTF and WOFF files.'),
      ('Colour palette', 'Colour 1 is ink and follows the text colour. The others keep their own colour.'),
    ],
    page: 1,
    see: ['ascent', 'descent', 'line-gap', 'strike', 'weight', 'monospace', 'ink'],
  ),
  HelpTopic(
    'Typography: spacing and smart letters',
    Icons.text_fields_outlined,
    'How letters behave next to each other. Everything here is written into the font as OpenType features.',
    [
      ('Kerning', 'Type a word, tap a letter and change the gap before it. Suggest finds loose pairs such as To and AV.'),
      ('Ligatures', 'Replace several characters with one glyph: f + i becomes a joined fi, and :heart: becomes an icon.'),
      ('Alternates', 'Second versions of a glyph that a game or app can switch on, such as a slashed zero.'),
      ('Contextual', 'Swap a glyph only after or before certain others. Pixel cursive uses this for letters that join high or low.'),
      ('Marks', 'Puts accents and vowel signs in the right place on any letter, including stacked ones.'),
    ],
    page: 2,
    see: ['kerning', 'ligature', 'alternate', 'contextual', 'mark-anchor', 'glyph-class', 'feature'],
  ),
  HelpTopic(
    'Preview: try it out',
    Icons.visibility_outlined,
    'Type any text to see it in your font.',
    [
      ('Engine preview', 'Drawn pixel by pixel by FontKnight, the way a game engine with a sprite font would.'),
      ('System text engine', 'The real exported TTF, drawn by your device. If both look the same, the font works.'),
      ('Pixel-perfect sizes', 'Outline fonts look sharp at whole multiples of the line height, such as 12, 24 and 36 px for a 12 px font.'),
    ],
    page: 3,
    see: ['pixel-perfect', 'anti-aliasing', 'shaping'],
  ),
  HelpTopic(
    'Files: save, check, import and export',
    Icons.folder_outlined,
    'Save the project to keep working on it. Export makes files for other programs.',
    [
      ('Unity, Godot, Unreal, phones, desktop', 'Export TTF. Turn anti-aliasing off in the engine and use a pixel-perfect size.'),
      ('Websites', 'Export WOFF.'),
      ('Engines with sprite fonts', 'Export BMFont for Phaser, LibGDX, MonoGame, Defold and similar, or a sprite sheet for your own code.'),
      ('Microcontrollers and Linux', 'Export BDF for u8g2 or LVGL converters, PCF for X11 and SDL, OTB for terminals and desktops.'),
      ('Windows consoles and old games', 'Export FON. It holds one character set and no kerning.'),
      ('Import', 'Start from a sprite sheet, a TTF or OTF drawn at a chosen size, or a bitmap font. Merge only fills in what is missing.'),
      ('Check and compare', 'Find problems before you export, or see what changed against another font file.'),
    ],
    page: 4,
    see: ['outline-font', 'bitmap-font', 'embedded-bitmaps', 'bmfont', 'feature-file'],
  ),
  HelpTopic(
    'Make a pixel cursive font',
    Icons.gesture,
    'Joined handwriting needs each letter to end where the next one starts. Files > New > Pixel cursive demo is a finished example.',
    [
      ('1. Mark the joins', 'On the Glyphs page, use the entry and exit tools to tap the pixel where a letter starts and ends its join.'),
      ('2. Or join them all', 'Font > Make lowercase connect adds a join on the baseline to every lowercase letter.'),
      ('3. Handle high exits', 'Letters like o end high. Duplicate the next letter as, say, n.high and draw its start higher.'),
      (
        '4. Add a rule',
        'In Typography > Contextual: after @highExit, @join becomes .high. The classes are lists of letters you name yourself.',
      ),
    ],
    see: ['cursive', 'entry-exit', 'contextual', 'glyph-class'],
  ),
];

const helpGroups = [
  HelpGroup('Lines and heights', Icons.height, [
    HelpTerm(
      'baseline',
      'Baseline',
      'The line letters stand on. Tails such as the one on p hang below it. All heights are counted from here.',
      aliases: ['base line'],
      where: 'The blue line on the drawing grid.',
      see: ['descent', 'x-height'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'x-height',
      'x-height',
      'The height of small letters without tails or tall strokes, such as x, a and n. A bigger x-height is easier to read at small sizes. '
          'The line at this height is also called the mean line or midline.',
      aliases: ['mean line', 'midline', 'waist line', 'xheight'],
      where: 'Font > Metrics, and the grey x-height line on the grid.',
      see: ['cap-height', 'baseline'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'cap-height',
      'Cap height (cap line)',
      'The height of capital letters such as H. The line at their top is the cap line, or capline.',
      aliases: ['capline', 'capital height', 'caps'],
      where: 'Font > Metrics, and the grey cap line on the grid.',
      see: ['x-height', 'ascent'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'ascent',
      'Ascent and ascender',
      'Ascent is the room above the baseline, in pixels. It must fit accents on capitals, such as É. '
          'An ascender is the part of a letter that rises above the x-height, as in b, d and h.',
      aliases: ['ascender line', 'top'],
      where: 'Font > Metrics > Ascent.',
      see: ['descent', 'line-height'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'descent',
      'Descent and descender',
      'Descent is the room below the baseline, in pixels. A descender is the part of a letter that hangs there, as in g, p and y.',
      aliases: ['descender line', 'tail', 'bottom'],
      where: 'Font > Metrics > Descent.',
      see: ['ascent', 'baseline'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'line-height',
      'Line height (pixel size)',
      'Ascent plus descent: the number of rows in every glyph. It is also the size of the font, so a font with 12 rows is a 12 px font.',
      aliases: ['em height', 'font size', 'grid height', 'ppem'],
      see: ['ascent', 'descent', 'em', 'pixel-perfect'],
      figure: HelpFigure.lines,
    ),
    HelpTerm(
      'line-gap',
      'Line gap',
      'Empty rows added between two lines of text.',
      aliases: ['leading', 'line spacing', 'external leading'],
      where: 'Font > Metrics > Line gap.',
      see: ['line-height'],
      figure: HelpFigure.lines,
    ),
  ]),
  HelpGroup('Width and spacing', Icons.space_bar, [
    HelpTerm(
      'width',
      'Glyph width',
      'The number of columns in the drawing. With automatic width on, it always fits what you drew.',
      aliases: ['automatic width', 'ink width', 'bounding box'],
      where: 'Glyphs > properties.',
      see: ['advance', 'bearing'],
      figure: HelpFigure.widths,
    ),
    HelpTerm(
      'advance',
      'Advance width',
      'How far the text moves right after a glyph, so where the next one starts. Normally the glyph width plus letter spacing.',
      aliases: ['advance', 'xadvance', 'set width', 'dwidth'],
      where: 'Glyphs > properties, and the red line on the right of the grid.',
      see: ['bearing', 'letter-spacing', 'kerning'],
      figure: HelpFigure.widths,
    ),
    HelpTerm(
      'bearing',
      'Side bearings (space before and after)',
      'The empty columns on the left and right of the drawing, inside its advance. A negative bearing lets a glyph reach over its neighbour.',
      aliases: ['left bearing', 'right bearing', 'lsb', 'rsb', 'x offset', 'xoffset'],
      where: 'X offset in the glyph properties, or Space before and Space after in Typography > Kerning.',
      see: ['advance', 'kerning'],
      figure: HelpFigure.widths,
    ),
    HelpTerm(
      'letter-spacing',
      'Letter spacing',
      'The gap added after every glyph, usually 1 pixel.',
      aliases: ['tracking', 'spacing'],
      where: 'Font > Metrics > Letter spacing.',
      see: ['advance', 'kerning'],
    ),
    HelpTerm(
      'kerning',
      'Kerning',
      'A change to the gap between two particular letters. The facing sides of A and V slope the same way, so the two look too far apart unless moved closer. '
          'Negative values are tighter.',
      aliases: ['kern pair', 'kern'],
      where: 'Typography > Kerning.',
      see: ['auto-kerning', 'glyph-class', 'letter-spacing'],
      figure: HelpFigure.kerning,
    ),
    HelpTerm(
      'auto-kerning',
      'Auto-kerning',
      'Compares the shapes of letter pairs and suggests kerning where the gap looks too wide. Look the results over before you export.',
      where: 'Typography > Kerning.',
      see: ['kerning'],
    ),
    HelpTerm(
      'monospace',
      'Monospace and proportional',
      'In a monospace font every glyph takes the same space, which suits terminals and code. '
          'In a proportional font an i is narrower than a W, which reads better.',
      aliases: ['fixed width', 'proportional', 'fixed pitch'],
      where: 'Font > Metrics > Monospace.',
      see: ['tabular', 'advance'],
      figure: HelpFigure.monospace,
    ),
    HelpTerm(
      'tabular',
      'Tabular figures',
      'Digits that all have the same advance, so scores and timers do not jump about as they change.',
      aliases: ['tnum', 'monospaced digits', 'numbers'],
      where: 'Files > Find problems offers a fix when digits differ.',
      see: ['monospace'],
    ),
  ]),
  HelpGroup('Characters and glyphs', Icons.font_download_outlined, [
    HelpTerm(
      'glyph',
      'Glyph and character',
      'A character is what you type; a glyph is a drawing of it. One character can have several glyphs, and one glyph can stand for '
          'several characters.',
      aliases: ['letter', 'symbol'],
      see: ['unicode', 'ligature', 'alternate'],
    ),
    HelpTerm(
      'unicode',
      'Unicode value (code point)',
      'The number that identifies a character everywhere. Capital A is U+0041. '
          'A glyph without one is "unmapped" and appears only through a ligature, alternate or rule.',
      aliases: ['codepoint', 'encoding', 'unmapped', 'u+', 'unicode block'],
      where: 'Glyphs > properties > Unicode.',
      see: ['glyph', 'glyph-name', 'private-use'],
    ),
    HelpTerm(
      'glyph-name',
      'Glyph name',
      'The name of a glyph inside the font, such as uni0041 or n.high. Use it wherever the app asks for a glyph that you cannot type.',
      where: 'Glyphs > properties > Rename.',
      see: ['unicode', 'alternate'],
    ),
    HelpTerm(
      'private-use',
      'Private Use Area',
      'Unicode values with no fixed meaning, free for your own symbols. The game icons live here.',
      aliases: ['pua', 'icons', 'emoji'],
      see: ['unicode', 'ligature'],
    ),
    HelpTerm(
      'script',
      'Script',
      'A writing system, such as Latin, Cyrillic, Arabic or Thai. Many languages can share one.',
      aliases: ['language', 'alphabet', 'writing system'],
      where: 'Font > Languages & scripts.',
      see: ['positional', 'rtl'],
    ),
    HelpTerm(
      'rtl',
      'Right-to-left',
      'Hebrew and Arabic are written from right to left. FontKnight previews and exports them in that direction by itself.',
      aliases: ['rtl', 'bidi', 'hebrew', 'arabic'],
      see: ['positional', 'script'],
    ),
    HelpTerm(
      'diacritic',
      'Accent, diacritic and combining mark',
      'A sign added to a letter, like the ´ in é. A combining mark is an accent that is its own character and sits on the letter before it.',
      aliases: ['accent', 'mark', 'vowel sign', 'umlaut'],
      see: ['mark-anchor', 'component'],
    ),
    HelpTerm(
      'component',
      'Component (composite, reference)',
      'A glyph used as a part of another one. é can be made of e and ´, and changes when either does. Decompose turns the parts into '
          'ordinary pixels.',
      aliases: ['composite', 'reference', 'link', 'decompose', 'unlink'],
      where: 'Glyphs > properties > Components, or Paste as reference.',
      see: ['diacritic'],
      figure: HelpFigure.components,
    ),
    HelpTerm(
      'missing-glyph',
      'Missing glyph (.notdef)',
      'The empty box shown for a character the font does not have. FontKnight adds it to every outline font.',
      aliases: ['notdef', 'tofu', 'box'],
      see: ['unicode'],
    ),
    HelpTerm(
      'onion-skin',
      'Onion skin',
      'Another glyph shown faintly behind the one you are drawing, to help you match shapes.',
      aliases: ['reference glyph', 'tracing'],
      where: 'Glyphs > properties > Onion skin.',
    ),
    HelpTerm(
      'letter-parts',
      'Stem, bowl, counter, serif',
      'A stem is a main upright stroke, as in l. A bowl is a round part, as in b. A counter is the space inside a letter, as in o; keep it '
          'at least 1 pixel wide. A serif is a small foot at the end of a stroke.',
      aliases: ['crossbar', 'stroke', 'sans serif', 'anatomy'],
      see: ['x-height', 'weight'],
    ),
  ]),
  HelpGroup('Smart letters', Icons.auto_awesome_outlined, [
    HelpTerm(
      'feature',
      'OpenType feature',
      'A named behaviour stored in the font, such as kern or liga. Some are on by default; others are switched on by the app or game. '
          'Its name always has four characters.',
      aliases: ['opentype', 'gsub', 'gpos', 'feature tag'],
      see: ['ligature', 'alternate', 'feature-file'],
    ),
    HelpTerm(
      'ligature',
      'Ligature',
      'One glyph that replaces several characters, such as f + i. The typed text stays the same. Also handy for icons and arrows.',
      aliases: ['liga', 'dlig', 'rlig', 'hlig', 'fi'],
      where: 'Typography > Ligatures.',
      see: ['feature', 'glyph'],
      figure: HelpFigure.ligature,
    ),
    HelpTerm(
      'alternate',
      'Alternate and stylistic set',
      'Another version of a glyph, used when a feature is on. Stylistic sets (ss01 to ss20) switch a group of alternates together. '
          'Small capitals and the slashed zero work the same way.',
      aliases: ['salt', 'ss01', 'small caps', 'smcp', 'swash', 'slashed zero', 'variant'],
      where: 'Typography > Alternates.',
      see: ['feature', 'contextual'],
    ),
    HelpTerm(
      'contextual',
      'Contextual alternate',
      'A swap that happens only next to certain letters: "after b or o, use n.high". The first matching rule wins.',
      aliases: ['calt', 'context rule', 'backtrack', 'lookahead'],
      where: 'Typography > Contextual.',
      see: ['alternate', 'glyph-class', 'cursive'],
    ),
    HelpTerm(
      'glyph-class',
      'Glyph class (@name)',
      'A named list of glyphs. With @round = O C G Q, one kerning pair or rule covers all four.',
      aliases: ['kerning class', 'group', '@'],
      where: 'Typography > Kerning or Contextual > Glyph classes.',
      see: ['kerning', 'contextual'],
    ),
    HelpTerm(
      'positional',
      'Initial, medial and final forms',
      'Arabic letters change shape at the start, middle and end of a word. The Arabic presets add these forms and their rules for you.',
      aliases: ['init', 'medi', 'fina', 'isol', 'isolated', 'arabic forms'],
      see: ['script', 'cursive'],
    ),
    HelpTerm(
      'cursive',
      'Cursive attachment',
      'Joins letters like handwriting. Each letter is moved, up or down too, so its entry pixel lands on the exit pixel of the one before.',
      aliases: ['curs', 'joined', 'connected', 'handwriting'],
      where: 'The entry and exit tools on the Glyphs page.',
      see: ['entry-exit', 'contextual'],
      figure: HelpFigure.cursive,
    ),
    HelpTerm(
      'entry-exit',
      'Entry and exit anchors',
      'The two pixels where a joined letter connects: entry to the letter before it, exit to the letter after it.',
      aliases: ['anchor', 'join'],
      where: 'Glyphs > toolbar, or Cursive connection in the properties.',
      see: ['cursive', 'mark-anchor'],
    ),
    HelpTerm(
      'mark-anchor',
      'Mark anchor',
      'The point where an accent attaches. The letter has an anchor called "top", the accent one called "_top", and the two are placed '
          'on each other. Accents can carry "top" as well, so more can stack on them.',
      aliases: ['anchor', '_top', 'mkmk', 'accent position', 'stacked'],
      where: 'Typography > Marks, or Mark anchors in the glyph properties.',
      see: ['diacritic', 'component'],
      figure: HelpFigure.marks,
    ),
    HelpTerm(
      'shaping',
      'Shaping',
      'Turning typed text into placed glyphs: applying ligatures, forms, kerning and joins. Browsers and most systems do it fully. '
          'Simple game text may skip it, so test in your engine.',
      aliases: ['harfbuzz', 'text engine', 'layout'],
      where: 'Compare the two previews on the Preview page.',
      see: ['feature'],
    ),
  ]),
  HelpGroup('Style', Icons.format_italic, [
    HelpTerm(
      'family',
      'Family and style',
      'A family is a set of matching fonts with one name. The style tells them apart: Regular, Bold, Italic. '
          'Export each style from its own project, with the same family name.',
      aliases: ['font name', 'typeface', 'bold'],
      where: 'Font > Font info.',
      see: ['weight', 'italic'],
    ),
    HelpTerm(
      'weight',
      'Weight and width class',
      'Weight says how thick the strokes are, from 100 (thin) to 900 (black); 400 is regular and 700 bold. Width class says how narrow or wide '
          'the font is. Both only label the font for menus and do not change the drawings.',
      aliases: ['bold', 'light', 'condensed', 'expanded'],
      where: 'Font > Font info. To thicken letters, use Embolden.',
      see: ['family'],
    ),
    HelpTerm(
      'italic',
      'Italic and slant',
      'Italic letters lean right. Slant sets the step: 3 means 1 pixel right for every 3 rows up. The switch labels the font as italic; '
          'the Slant transform leans the drawings.',
      aliases: ['oblique', 'italicize', 'caret'],
      where: 'Font > Metrics, and the transform menu.',
      see: ['family'],
      figure: HelpFigure.slant,
    ),
    HelpTerm(
      'vendor',
      'Vendor ID',
      'Up to four letters that identify who made the font. You can leave it empty.',
      where: 'Font > Font info.',
    ),
    HelpTerm(
      'ink',
      'Ink and colour layers',
      'Ink pixels take the colour of the text. Other palette colours stay as you drew them. In TTF and OTF these are colour layers '
          '(COLR/CPAL), which some programs ignore.',
      aliases: ['palette', 'colr', 'cpal', 'color', 'colour', 'tint'],
      where: 'Font > Colour palette.',
      see: ['bmfont'],
    ),
  ]),
  HelpGroup('Pixels and files', Icons.folder_outlined, [
    HelpTerm(
      'outline-font',
      'Outline font (TTF, OTF, WOFF)',
      'Stores shapes, so it can be drawn at any size. FontKnight turns each pixel into a shape. TTF works nearly everywhere, OTF is the same '
          'with another curve format, and WOFF is a compressed TTF for websites.',
      aliases: ['ttf', 'otf', 'woff', 'truetype', 'opentype', 'vector', 'cff'],
      where: 'Files > Export.',
      see: ['bitmap-font', 'pixel-perfect', 'em'],
    ),
    HelpTerm(
      'bitmap-font',
      'Bitmap font (BDF, PCF, FON, OTB)',
      'Stores the pixels themselves for fixed sizes. Always sharp, but does not scale. BDF and PCF hold one size per file; FON and OTB hold all.',
      aliases: ['raster font', 'bdf', 'pcf', 'fon', 'fnt', 'otb', 'screen font'],
      where: 'Files > Export.',
      see: ['outline-font', 'strike', 'embedded-bitmaps'],
    ),
    HelpTerm(
      'strike',
      'Pixel size (strike)',
      'One drawn size of a font. A font can hold several, such as 8, 12 and 16 px, each with its own drawings.',
      aliases: ['strike', 'multiple sizes'],
      where: 'Font > Pixel sizes.',
      see: ['line-height', 'embedded-bitmaps'],
      figure: HelpFigure.sizes,
    ),
    HelpTerm(
      'embedded-bitmaps',
      'Embedded bitmaps',
      'Exact pixels stored inside a TTF or OTF next to its outlines, used at the sizes you drew. Windows and FreeType programs can use them; '
          'game engines ignore them.',
      aliases: ['ebdt', 'eblc', 'sbit'],
      where: 'Files > Embed bitmaps in TTF and OTF.',
      see: ['strike', 'outline-font'],
    ),
    HelpTerm(
      'bmfont',
      'BMFont, atlas and sprite sheet',
      'An atlas is one image with every glyph in it. BMFont pairs it with a list of where each glyph is, a format many game engines read. '
          'The sprite sheet export uses equal cells and a JSON file instead.',
      aliases: ['fnt', 'texture', 'angelcode', 'sprite font', 'png'],
      where: 'Files > Bitmap exports.',
      see: ['bitmap-font', 'ink'],
    ),
    HelpTerm(
      'pixel-perfect',
      'Pixel-perfect size',
      'A size where every font pixel covers a whole number of screen pixels: the line height times 1, 2, 3 and so on. '
          'Other sizes look uneven or blurry.',
      aliases: ['blurry', 'scaling', 'integer scale', 'sharp'],
      where: 'Font > Metrics lists them for your font.',
      see: ['anti-aliasing', 'line-height'],
    ),
    HelpTerm(
      'anti-aliasing',
      'Anti-aliasing and filtering',
      'Softening edges with in-between shades. Good for smooth fonts, but it blurs pixel fonts, so turn it off in your game engine.',
      aliases: ['antialiasing', 'smoothing', 'point filter', 'blurry', 'hinting'],
      see: ['pixel-perfect'],
    ),
    HelpTerm(
      'em',
      'Em and units per pixel',
      'The em is the square an outline font is drawn in, measured in font units. Units per pixel says how many units one of your pixels gets. '
          'Leave it on 0 (auto) unless a tool asks for a certain value.',
      aliases: ['upm', 'units per em', 'font units'],
      where: 'Font > Metrics > Units per pixel.',
      see: ['line-height', 'outline-font'],
    ),
    HelpTerm(
      'feature-file',
      'Feature file (.fea)',
      'A text file that lists the kerning, ligatures and other rules, for use in other font editors.',
      aliases: ['fea', 'adobe'],
      where: 'Files > Export.',
      see: ['feature'],
    ),
    HelpTerm(
      'project-file',
      'Project file (.fontknight)',
      'Your editable font, with everything FontKnight knows about it. Exported fonts leave some of that out, so keep this file.',
      aliases: ['json', 'save'],
      where: 'Files > Save.',
    ),
  ]),
];

const shortcutKeys = [
  ('B', 'Pencil'),
  ('E', 'Eraser'),
  ('L', 'Line'),
  ('R', 'Rectangle'),
  ('O', 'Ellipse'),
  ('G', 'Fill'),
  ('I', 'Pick colour'),
  ('M', 'Move pixels'),
  ('[  ]', 'Previous / next glyph'),
  ('Ctrl+C  /  Ctrl+V', 'Copy / paste the selected glyphs'),
  ('Ctrl+Shift+V', 'Paste as reference (follows the original)'),
  ('Ctrl+A  /  Esc', 'Select all glyphs / clear the selection'),
  ('Ctrl+Z', 'Undo'),
  ('Ctrl+Y  /  Ctrl+Shift+Z', 'Redo'),
  ('Ctrl+S', 'Save'),
  ('Ctrl+O', 'Open'),
  ('F1', 'Help'),
  ('?', 'This list'),
];

const pointerGestures = [
  (Icons.checklist, 'Ctrl/Shift-click, long press', 'Select several glyphs in the list'),
  (Icons.mouse, 'Right-click', 'Erase while any drawing tool is active'),
  (Icons.zoom_in, 'Ctrl + scroll wheel', 'Zoom the editor'),
  (Icons.swipe, 'Two fingers', 'Cancel the current stroke and pan'),
  (Icons.draw, 'Stylus eraser end', 'Erase'),
  (Icons.open_in_full, 'Draw outside the box', 'Widens the glyph; above or below asks to make the font taller'),
];
