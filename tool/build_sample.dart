// Builds sample fonts from the starter project: dart run tool/build_sample.dart <outdir>
import 'dart:io';

import 'package:fontknight/core/starter.dart';
import 'package:fontknight/core/sfnt.dart';
import 'package:fontknight/core/presets.dart';
import 'package:fontknight/core/model.dart';
import 'package:fontknight/core/bitmap_export.dart';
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
  File('$out/sample.fontknight.json').writeAsStringSync(p.toJsonString());
  final re = Project.fromJsonString(p.toJsonString());
  stdout.writeln('roundtrip glyphs: ${re.glyphs.length}');

  // pixel cursive demo (cursive attachment + contextual alternates + italic flags)
  final c = createCursiveDemo();
  c.meta.italic = true;
  c.metrics.slant = 3;
  final rc = Project.fromJsonString(c.toJsonString()); // exercise serialisation of anchors/rules
  File('$out/cursive.ttf').writeAsBytesSync(buildFont(rc).bytes);
  File('$out/cursive.otf').writeAsBytesSync(buildFont(rc, FontBuildOptions(format: OutlineFormat.cff)).bytes);
  final shaped = shapeLine(rc, 'moon lime', ShapeOptions());
  stdout.writeln('engine shaping: ${shaped.glyphs.map((g) => '${g.glyph.name}@${g.x},${g.y}').join(' ')}');
  final (w, h, rgba) = renderTextRgba(rc, shaped.glyphs, scale: 4, ink: 0xff000000, bg: 0xffffffff);
  File('$out/cursive_engine.png').writeAsBytesSync(encodePng(w, h, rgba));
}
