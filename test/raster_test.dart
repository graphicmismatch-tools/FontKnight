// Bitmap font formats, pixel sizes, batch work, checks, merging and feature files.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/core/batch.dart';
import 'package:fontknight/core/bitmap_export.dart';
import 'package:fontknight/core/bitmap_fonts.dart';
import 'package:fontknight/core/check.dart';
import 'package:fontknight/core/fea.dart';
import 'package:fontknight/core/model.dart';
import 'package:fontknight/core/sfnt.dart';
import 'package:fontknight/core/shaper.dart';
import 'package:fontknight/core/starter.dart';

/// Colours do not survive one-bit formats.
Project oneColour() {
  final p = createStarterProject();
  for (final g in p.glyphs) {
    g.pixels = Uint8List.fromList([for (final v in g.pixels) v == 0 ? 0 : 1]);
  }
  return p;
}

Glyph draw(Project p, int cp, List<String> rows) {
  final g = p.addGlyph(p.newGlyph(unicodes: [cp], width: rows.first.length));
  final top = p.metrics.baseline - rows.length;
  for (var y = 0; y < rows.length; y++) {
    for (var x = 0; x < rows[y].length; x++) {
      if (rows[y][x] == '#') g.set(x, top + y, p.metrics.height, 1);
    }
  }
  return g;
}

List<String> ink(Project p, Glyph g) {
  final i = InkGlyph.of(p, g);
  return [
    for (var y = 0; y < i.h; y++) [for (var x = 0; x < i.w; x++) i.at(x, y) ? '#' : '.'].join(),
  ];
}

void main() {
  group('formats', () {
    test('BDF, PCF, OTB and embedded bitmaps read back unchanged', () {
      final p = oneColour();
      p.meta
        ..weight = 700
        ..italic = true
        ..copyright = 'He said "hi"';
      p.glyphs.first.xOffset = -2;
      final files = {
        'a.bdf': Uint8List.fromList(utf8.encode(buildBdf(p))),
        'a.pcf': buildPcf(p),
        'a.otb': buildFont(p, FontBuildOptions(bitmapOnly: true)).bytes,
        'a.ttf': buildFont(p, FontBuildOptions(includeBitmaps: true)).bytes,
      };
      files.forEach((name, bytes) {
        final d = compareFonts(p, loadFontFile(name, bytes).single);
        expect([d.changed, d.onlyA, d.onlyB], [[], [], []], reason: name);
      });
      for (final n in ['a.bdf', 'a.pcf']) {
        final m = loadFontFile(n, files[n]!).single.meta;
        expect([m.weight, m.italic, m.style, m.copyright], [700, true, 'Bold Italic', 'He said "hi"'], reason: n);
      }
    });

    test('FON holds several sizes in both character sets and reports clipped ink', () {
      final p = oneColour();
      p.strikes.add(resizedProject(p, p.metrics.height * 2));
      final a = p.glyphForChar(0x41)!;
      setBearings(p, a, left: -1);
      for (final cs in FonCharset.values) {
        final notes = <String>[];
        final back = loadFontFile('x.fon', buildFon([p, ...p.strikes], charset: cs, warnings: notes));
        expect(back.map((b) => b.metrics.height), [p.metrics.height, p.metrics.height * 2]);
        expect(compareFonts(back.first, p).changed, [a.name]);
        expect(notes.single, contains('A'));
      }
    });

    test('a font with only outlines explains itself, and damaged files do not crash', () {
      final p = oneColour();
      expect(
        () => loadFontFile('x.ttf', buildFont(p).bytes),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('Rasterize'))),
      );
      final pcf = buildPcf(p);
      expect(() => loadFontFile('x.pcf', Uint8List.sublistView(pcf, 0, pcf.length ~/ 2)), throwsFormatException);
      expect(() => loadFontFile('x.bin', Uint8List.fromList(List.filled(64, 7))), throwsFormatException);
    });

    test('older character sets become Unicode', () {
      final p = Project();
      draw(p, 0xC1, ['#']); // KOI8-R 0xC1 = а
      final bdf = buildBdf(p)
          .replaceFirst('REGISTRY "ISO10646"', 'REGISTRY "KOI8"')
          .replaceFirst('CHARSET_ENCODING "1"', 'CHARSET_ENCODING "R"');
      expect(loadFontFile('x.bdf', Uint8List.fromList(utf8.encode(bdf))).single.glyphs.single.unicodes, [0x430]);
    });

    test('sizes over 127 px are refused for embedding', () {
      final p = resizedProject(oneColour(), 144);
      expect(() => buildFont(p, FontBuildOptions(bitmapOnly: true)), throwsStateError);
      expect(buildFont(p).bytes, isNotEmpty);
    });
  });

  group('pixel sizes', () {
    test('whole-number scales keep parts, anchors and kerning', () {
      final p = Project();
      draw(p, 0x61, ['##', '.#']).exit = Anchor(1, 9);
      final comp = p.addGlyph(p.newGlyph(unicodes: [0xE1], width: 2))..components = [Component('uni0061', 0, -1)];
      p.kerning.add(KernPair('uni0061', 'uni0061', -1));
      final d = resizedProject(p, 24);
      expect(ink(d, d.glyphForChar(0x61)!), ['####', '####', '..##', '..##']);
      expect(d.glyph(comp.name)!.components.single.dy, -2);
      expect(d.glyphForChar(0x61)!.exit!.toJson(), {'x': 2, 'y': 18});
      expect(d.kerning.single.value, -2);
      expect(resizedProject(p, 17, blank: true).glyphs.every((g) => g.pixels.every((v) => v == 0)), isTrue);
    });

    test('switching size keeps every size and saves with the project', () {
      final p = oneColour()..meta.family = 'Two';
      p.strikes.add(resizedProject(p, 24));
      final q = Project.fromJsonString(switchStrike(p, 0).toJsonString());
      expect([q.metrics.height, q.strikes.single.metrics.height, q.meta.family], [24, 12, 'Two']);
      expect(q.strikes.single.strikes, isEmpty);
    });
  });

  group('batch', () {
    test('rotation', () {
      final p = Project();
      final g = draw(p, 0x4C, ['#..', '#..', '###', '...']);
      transformGlyph(p, g, PixelTransform.rotateCw);
      expect(ink(p, g), ['###', '#..', '#..']);
      transformGlyph(p, g, PixelTransform.rotateCcw);
      expect(ink(p, g), ['#..', '#..', '###']);
      transformGlyph(p, g, PixelTransform.rotate180);
      expect(ink(p, g), ['###', '..#', '..#']);
      final wide = draw(p, 0x2014, ['#' * 20]);
      expect(transformGlyph(p, wide, PixelTransform.rotateCw), isFalse);
      expect(ink(p, wide), ['#' * 20]);
    });

    test('bearings, centring', () {
      final p = Project();
      final g = draw(p, 0x31, ['##']);
      setBearings(p, g, left: 1, right: 2);
      expect([g.xOffset, p.advanceOf(g)], [1, 5]);
      setAdvance(p, g, 8, center: true);
      expect(inkSpan(p, g), (left: 3, right: 5));
      expect(p.advanceOf(g), 8);
    });

    test('paste lines up baselines; references cannot loop', () {
      final p = Project(), q = resizedProject(Project(), 24);
      final a = draw(p, 0x61, ['##', '.#']);
      final b = draw(q, 0x62, ['#']);
      pasteClip(q, b, GlyphClip.of(p, a));
      expect(InkGlyph.of(q, b).top, InkGlyph.of(p, a).top);
      final c = p.addGlyph(p.newGlyph(unicodes: [0x63]));
      expect(pasteReference(p, c, a.name), isTrue);
      expect(ink(p, c), ink(p, a));
      expect(pasteReference(p, a, c.name), isFalse);
      expect(pasteReference(p, a, a.name), isFalse);
    });
  });

  test('marks stack on letters in the preview; GDEF, mark and mkmk are written', () {
    final p = Project();
    final x = draw(p, 0x78, ['#.#', '.#.', '#.#']);
    final acute = draw(p, 0x301, ['#']);
    expect(autoAnchors(p, p.glyphs), 2);
    final s = shapeLine(p, 'x\u0301\u0301x', ShapeOptions()).glyphs;
    expect(s.map((g) => g.glyph), [x, x, acute, acute]);
    expect(s[1].x, p.advanceOf(x)); // marks take no space
    int top(int i) => InkGlyph.of(p, s[i].glyph).top - s[i].y;
    expect([top(2), top(3)], [5, 7]); // one blank row each time
    final t = buildFont(p).tables;
    expect(t.keys, containsAll(['GDEF', 'GPOS']));
    final gpos = latin1.decode(t['GPOS']!);
    expect(gpos.contains('mark') && gpos.contains('mkmk'), isTrue);
    expect(buildFea(p), contains('pos base uni0078'));
    // round trip
    expect(Project.fromJsonString(p.toJsonString()).glyphForChar(0x301)!.anchors.keys, ['_top', 'top']);
  });

  test('checks find problems and fixes clear them', () {
    final p = Project();
    draw(p, 0x4F, ['##', '##']);
    draw(p, 0x30, ['##', '##']);
    draw(p, 0x31, ['#', '#']);
    p.glyphs.last.unicodes.add(0x4F);
    p.reindex();
    p.kerning.add(KernPair('gone', 'uni0031', -1));
    p.addGlyph(p.newGlyph(unicodes: [0x41]));
    List<String> titles() => checkFont(p).map((i) => i.title).toList();
    expect(titles(), [
      'Same character on several glyphs',
      'References to missing glyphs',
      'No space character',
      'Not drawn yet',
      'Digits have different widths',
      'Characters that look identical',
    ]);
    for (final i in checkFont(p)) {
      i.fix?.call(p);
    }
    expect(titles(), ['Not drawn yet', 'Characters that look identical']);
  });

  test('merge adds what is missing, keeps drawings, and brings kerning', () {
    final p = Project(), q = resizedProject(Project(), 24);
    final a = draw(p, 0x41, ['#']);
    draw(q, 0x41, ['###', '###']);
    draw(q, 0x56, ['##', '##']);
    q.kerning.add(KernPair('uni0041', 'uni0056', -1));
    expect(mergeFont(p, q), ['uni0056']);
    expect(ink(p, a), ['#']);
    expect(ink(p, p.glyphForChar(0x56)!), ['##', '##']);
    expect(p.metrics.height, 24);
    expect(p.kernValue('uni0041', 'uni0056'), -1);
    expect(mergeFont(p, q), isEmpty);
  });

  test('right-to-left kerning uses reading order in the preview', () {
    final p = Project();
    final a = draw(p, 0x5D0, ['##']), b = draw(p, 0x5D1, ['##']);
    p.kerning.add(KernPair(a.name, b.name, -1));
    expect(shapeLine(p, '\u05D0\u05D1', ShapeOptions()).glyphs.last.x, 2);
    expect(shapeLine(p, '\u05D1\u05D0', ShapeOptions()).glyphs.last.x, 3);
  });

  test('styles outside the basic four get their own family group', () {
    final p = oneColour()
      ..meta.family = 'Pix'
      ..meta.style = 'Black';
    final name = String.fromCharCodes(buildFont(p).tables['name']!.where((b) => b != 0));
    expect(name, contains('Pix Black'));
  });
}
