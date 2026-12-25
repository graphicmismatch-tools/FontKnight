// Builds sample fonts from the starter project: dart run tool/build_sample.dart <outdir>
import 'dart:io';

import 'package:fontknight/core/starter.dart';
import 'package:fontknight/core/sfnt.dart';
import 'package:fontknight/core/presets.dart';
import 'package:fontknight/core/model.dart';
import 'package:fontknight/core/bitmap_export.dart';
import 'package:fontknight/core/bitmap_fonts.dart';
import 'package:fontknight/core/batch.dart';
import 'package:fontknight/core/check.dart';
import 'package:fontknight/core/fea.dart';
import 'package:fontknight/core/shaper.dart';

void main(List<String> args) {
  final out = args.isEmpty ? 'build/sample' : args.first;
  Directory(out).createSync(recursive: true);
  final p = createStarterProject(family: 'Knight Sample');
  final r = applyBlocks(p, ['latin1', 'latinA', 'cyrillic', 'arabic']);
  stdout.writeln('preset: $r');
  stdout.writeln('glyphs: ${p.glyphs.length}');
  final ttf = buildFont(p);
  File('$out/sample.ttf').writeAsBytesSync(ttf.bytes);
  File('$out/sample.woff').writeAsBytesSync(buildWoff(ttf));
  final otf = buildFont(p, FontBuildOptions(format: OutlineFormat.cff));
  File('$out/sample.otf').writeAsBytesSync(otf.bytes);
  p.render.shape = PixelShape.circle;
  p.render.pixelSize = 0.85;
  File('$out/sample-dots.ttf').writeAsBytesSync(buildFont(p).bytes);
  File('$out/sample-dots.otf').writeAsBytesSync(buildFont(p, FontBuildOptions(format: OutlineFormat.cff)).bytes);
  p.render.shape = PixelShape.square;
  p.render.pixelSize = 1;
  final bm = buildBmFont(p, BmFontOptions(scale: 2));
  for (final f in bm.files.entries) {
    File('$out/${f.key}').writeAsBytesSync(f.value);
  }
  File('$out/sample.bdf').writeAsStringSync(buildBdf(p));
  // classic bitmap formats, each read back and compared with the original
  p.strikes.add(resizedProject(p, 24));
  final binaries = {
    'sample.pcf': buildPcf(p),
    'sample.fnt': buildFnt(p),
    'sample.fon': buildFon([p, ...p.strikes]),
    'sample.otb': buildFont(p, FontBuildOptions(bitmapOnly: true)).bytes,
    'sample-strikes.ttf': buildFont(p, FontBuildOptions(includeBitmaps: true)).bytes,
    'sample-strikes.otf': buildFont(p, FontBuildOptions(includeBitmaps: true, format: OutlineFormat.cff)).bytes,
  };
  for (final e in binaries.entries) {
    File('$out/${e.key}').writeAsBytesSync(e.value);
    final back = loadFontFile(e.key, e.value);
    final d = compareFonts(back.first, p);
    stdout.writeln(
      '${e.key}: ${back.length} size(s), ${back.first.glyphs.length} glyphs read back, ${d.changed.length} differ ${d.changed.take(8)}',
    );
  }
  p.strikes.clear();

  // mark positioning, on a copy without the precomposed letters that would hide it
  final k = p.clone();
  k.meta
    ..family = 'Knight Marks'
    ..style = 'Black'
    ..weight = 900;
  for (final g in k.glyphs.where((g) => g.components.length > 1).toList()) {
    k.removeGlyph(g.name);
  }
  stdout.writeln('anchored glyphs: ${autoAnchors(k, k.glyphs)}');
  // right-to-left kerning, in reading order
  k.kerning.add(KernPair(k.glyphForChar(0x623)!.name, k.glyphForChar(0x62F)!.name, -2));
  File('$out/marks.ttf').writeAsBytesSync(buildFont(k).bytes);
  File('$out/marks.fea').writeAsStringSync(buildFea(k));
  final ms = shapeLine(k, 'a\u0301o\u0302\u0301', ShapeOptions());
  File('$out/rtl.txt').writeAsStringSync(
    [
      for (final text in ['\u0631\u062F', '\u0623\u062F']) shapeLine(k, text, ShapeOptions()).glyphs.map((g) => '${g.x}').join(' '),
    ].join('\n'),
  );
  File('$out/marks.txt').writeAsStringSync(ms.glyphs.map((g) => '${g.glyph.name} ${g.x} ${g.y}').join('\n'));
  for (final i in checkFont(k)) {
    stdout.writeln('check ${i.severity.name}: ${i.title}: ${i.detail}');
  }
  File('$out/sample.fontknight.json').writeAsStringSync(p.toJsonString());
  final re = Project.fromJsonString(p.toJsonString());
  stdout.writeln('roundtrip glyphs: ${re.glyphs.length}');

  // pixel cursive demo (cursive attachment + contextual alternates + italic flags)
  final c = createCursiveDemo();
  c.meta.italic = true;
  c.metrics.slant = 3;
  final rc = Project.fromJsonString(c.toJsonString()); // exercise serialisation of anchors/rules
  File('$out/cursive.ttf').writeAsBytesSync(buildFont(rc).bytes);
  File('$out/cursive.fea').writeAsStringSync(buildFea(rc));
  File('$out/cursive.otf').writeAsBytesSync(buildFont(rc, FontBuildOptions(format: OutlineFormat.cff)).bytes);
  final shaped = shapeLine(rc, 'moon lime', ShapeOptions());
  stdout.writeln('engine shaping: ${shaped.glyphs.map((g) => '${g.glyph.name}@${g.x},${g.y}').join(' ')}');
  final (w, h, rgba) = renderTextRgba(rc, shaped.glyphs, scale: 4, ink: 0xff000000, bg: 0xffffffff);
  File('$out/cursive_engine.png').writeAsBytesSync(encodePng(w, h, rgba));
}
