import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/core/bitmap_export.dart';
import 'package:fontknight/core/importers.dart';
import 'package:fontknight/core/model.dart';
import 'package:fontknight/core/presets.dart';
import 'package:fontknight/core/sfnt.dart';
import 'package:fontknight/core/shaper.dart';
import 'package:fontknight/core/starter.dart';

Map<String, (int, int)> tableDir(Uint8List f) {
  final bd = ByteData.sublistView(f);
  final n = bd.getUint16(4);
  return {
    for (var i = 0; i < n; i++)
      String.fromCharCodes(f.sublist(12 + i * 16, 16 + i * 16)): (bd.getUint32(12 + i * 16 + 8), bd.getUint32(12 + i * 16 + 12)),
  };
}

String names(ShapedLine l) => l.glyphs.map((g) => g.glyph.name).join(' ');

void main() {
  group('project', () {
    test('starter font has ASCII, icons and a ligature', () {
      final p = createStarterProject();
      for (var cp = 0x20; cp <= 0x7e; cp++) {
        expect(p.glyphForChar(cp), isNotNull, reason: 'missing ${String.fromCharCode(cp)}');
      }
      expect(p.isEmpty(p.glyphForChar(0x41)!), isFalse);
      expect(p.ligatures.any((l) => l.glyph == 'f_i'), isTrue);
      expect(p.ligatures.any((l) => l.glyph == 'icon_heart'), isTrue);
    });

    test('JSON round trip keeps everything', () {
      final p = createCursiveDemo();
      p.meta.italic = true;
      p.metrics.slant = 3;
      final q = Project.fromJsonString(p.toJsonString());
      expect(q.toJsonString(), p.toJsonString());
      expect(q.glyph('uni006E')!.exit!.x, 5);
      expect(q.contextRules.single.replacement, '.high');
    });

    test('rename and remove update references', () {
      final p = createStarterProject();
      expect(p.renameGlyph('uni0066', 'f'), isTrue);
      expect(p.ligatures.any((l) => l.components.contains('f')), isTrue);
      p.removeGlyph('f');
      expect(p.ligatures.any((l) => l.components.contains('f')), isFalse);
    });

    test('presets add glyphs, accents are composed, Arabic forms are created', () {
      final p = createStarterProject();
      final r = applyBlocks(p, ['latin1', 'arabic']);
      expect(r.added, greaterThan(100));
      final eAcute = p.glyphForChar(0xE9)!;
      expect(eAcute.components.map((c) => c.glyph), containsAll(['uni0065', 'uni0301']));
      expect(p.hasGlyph('uni0628.init'), isTrue);
      expect(p.substitutions.any((s) => s.from == 'uni0628' && s.feature == 'medi'), isTrue);
    });

    test('vertical resize keeps the baseline', () {
      final p = createStarterProject();
      final a = p.glyphForChar(0x41)!;
      final before = p.resolve(a).get(0, 9);
      p.setVertical(12, 4);
      expect(p.metrics.height, 16);
      expect(p.resolve(a).get(0, 11), before);
    });
  });

  group('shaping', () {
    test('ligatures, kerning and icons', () {
      final p = createStarterProject();
      final l = shapeLine(p, 'fi :heart:', ShapeOptions());
      expect(names(l), 'f_i space icon_heart');
      final av = shapeLine(p, 'AV', ShapeOptions());
      expect(av.glyphs[1].x, p.advanceOf(p.glyphForChar(0x41)!) - 1);
      final noKern = shapeLine(p, 'AV', ShapeOptions(kerning: false));
      expect(noKern.glyphs[1].x, p.advanceOf(p.glyphForChar(0x41)!));
    });

    test('pixel cursive: contextual alternates and cursive attachment', () {
      final p = createCursiveDemo();
      final l = shapeLine(p, 'mon', ShapeOptions());
      expect(names(l), 'uni006D uni006F uni006E.high');
      // m exit (7,9) meets o entry (0,9); o exit (4,5) meets n.high entry (0,5)
      expect(l.glyphs.map((g) => g.x), [0, 7, 11]);
      expect(l.glyphs.map((g) => g.y), [0, 0, 0]);
      // without contextual alternates the n is lifted to meet the high exit
      final raw = shapeLine(p, 'on', ShapeOptions(features: {'curs'}));
      expect(raw.glyphs[1].y, -4);
    });

    test('Arabic joining picks positional forms', () {
      final p = createStarterProject();
      applyBlocks(p, ['arabic']);
      final l = shapeLine(p, 'بتب', ShapeOptions());
      expect(names(l), 'uni0628.fina uni062A.medi uni0628.init'); // visual order (RTL)
    });
  });

  group('font files', () {
    for (final fmt in OutlineFormat.values) {
      test('${fmt.name} has the required tables and valid checksums', () {
        final p = createCursiveDemo();
        applyBlocks(p, ['latin1']);
        final f = buildFont(p, FontBuildOptions(format: fmt)).bytes;
        final dir = tableDir(f);
        final required = ['cmap', 'head', 'hhea', 'hmtx', 'maxp', 'name', 'OS/2', 'post', 'GSUB', 'GPOS', 'COLR', 'CPAL'];
        expect(dir.keys, containsAll([...required, if (fmt == OutlineFormat.truetype) ...['glyf', 'loca'] else 'CFF ']));
        // whole-file checksum must be 0xB1B0AFBA after head.checkSumAdjustment
        var sum = 0;
        for (var i = 0; i < f.length; i += 4) {
          sum = (sum + ByteData.sublistView(f).getUint32(i)) & 0xffffffff;
        }
        expect(sum, 0xB1B0AFBA);
        expect(ByteData.sublistView(f).getUint32(dir['head']!.$1 + 12), 0x5F0F3CF5);
      });
    }

    test('WOFF wraps every table', () {
      final f = buildFont(createStarterProject());
      final w = buildWoff(f);
      expect(String.fromCharCodes(w.sublist(0, 4)), 'wOFF');
      expect(ByteData.sublistView(w).getUint16(12), f.tables.length);
      expect(ByteData.sublistView(w).getUint32(8), w.length);
    });

    test('dot-matrix and other pixel shapes build', () {
      final p = createStarterProject();
      for (final s in PixelShape.values) {
        p.render
          ..shape = s
          ..pixelSize = 0.8;
        expect(buildFont(p).bytes.length, greaterThan(1000));
        expect(buildFont(p, FontBuildOptions(format: OutlineFormat.cff)).bytes.length, greaterThan(1000));
      }
    });
  });

  group('bitmap exports & importers', () {
    test('BMFont text has chars, kerning and a PNG page', () {
      final p = createStarterProject();
      final b = buildBmFont(p, BmFontOptions(scale: 2));
      final fnt = utf8.decode(b.files.entries.firstWhere((e) => e.key.endsWith('.fnt')).value);
      expect(fnt, contains('char id=65 '));
      expect(fnt, contains('kerning first=65 second=86 amount=-2'));
      final png = b.files.entries.firstWhere((e) => e.key.endsWith('.png')).value;
      expect(png.sublist(1, 4), utf8.encode('PNG'));
    });

    test('BDF export -> import round trip', () {
      final p = createStarterProject();
      final q = importBdf(buildBdf(p));
      expect(q.metrics.baseline, p.metrics.baseline);
      for (final ch in 'AgQ@j'.runes) {
        final a = p.resolve(p.glyphForChar(ch)!), b = q.resolve(q.glyphForChar(ch)!);
        for (var y = 0; y < p.metrics.height; y++) {
          for (var x = 0; x < a.width; x++) {
            expect(b.get(x, y), a.get(x, y) == 0 ? 0 : 1, reason: '${String.fromCharCode(ch)} at $x,$y');
          }
        }
      }
    });

    test('sprite sheet import slices cells', () {
      // 2 cells of 4x12: an "L" shape in the first, a dot in the second
      const w = 8, h = 12;
      final rgba = Uint8List(w * h * 4);
      void px(int x, int y) => rgba[(y * w + x) * 4 + 3] = 255;
      for (var y = 3; y < 10; y++) {
        px(0, y);
      }
      px(1, 9);
      px(5, 9);
      final p = Project();
      final n = importSpriteSheet(
        p,
        RgbaImage(w, h, rgba),
        SheetImportOptions(cellW: 4, cellH: 12, characters: 'L.', baselineInCell: 10)..columns = 2,
      );
      expect(n, 2);
      expect(p.glyphForChar(0x4C)!.width, 2);
      expect(p.glyphForChar(0x2E)!.width, 1);
      expect(p.glyphForChar(0x2E)!.get(0, 9, 12), 1);
    });

    test('auto-kerning suggests tightening "To"', () {
      final p = createStarterProject();
      final sugg = suggestKerning(p, [p.glyphForChar(0x54)!, p.glyphForChar(0x6F)!]);
      expect(sugg.any((k) => k.left == 'uni0054' && k.right == 'uni006F' && k.value < 0), isTrue);
    });
  });

  group('automatic width', () {
    Project proj() => Project()..metrics.height = 8;

    test('trims to ink and moves anchors with it', () {
      final p = proj();
      final g = p.addGlyph(p.newGlyph(unicodes: [0x61], width: 5));
      g.exit = Anchor(4, 3);
      // ink in columns 1..2 of a buffer whose column 0 is glyph column -3
      final w = 10, h = p.metrics.height;
      final buf = Uint8List(w * h);
      buf[2 * w + 4] = 1; // glyph col 1
      buf[5 * w + 5] = 1; // glyph col 2
      p.commitFrame(g, buf, w, -3);
      expect(g.width, 2);
      expect(g.get(0, 2, h), 1);
      expect(g.get(1, 5, h), 1);
      expect(g.exit!.x, 3);
      expect(g.xOffset, 0);
      expect(p.advanceOf(g), 2 + p.metrics.spacing);
    });

    test('drawing left of a manual-width glyph grows it and keeps the ink in place', () {
      final p = proj();
      final g = p.addGlyph(p.newGlyph(unicodes: [0x62], width: 4))..autoWidth = false;
      final h = p.metrics.height;
      g.set(0, 1, h, 1);
      final w = 8;
      final buf = Uint8List(w * h);
      buf[1 * w + 2] = 1; // glyph col 0 (existing)
      buf[4 * w + 0] = 1; // glyph col -2 (new, left of the box)
      p.commitFrame(g, buf, w, -2);
      expect(g.width, 6);
      expect(g.xOffset, -2);
      expect(g.get(2, 1, h), 1);
      expect(g.get(0, 4, h), 1);
    });

    test('empty glyphs keep their width; setting by hand turns auto off in the file', () {
      final p = proj();
      final g = p.addGlyph(p.newGlyph(unicodes: [0x20], width: 3));
      p.autoFit(g);
      expect(g.width, 3);
      g.autoWidth = false;
      final back = Project.fromJsonString(p.toJsonString());
      expect(back.glyphForChar(0x20)!.autoWidth, isFalse);
    });

    test('raising the line height moves cursive anchors down', () {
      final p = proj();
      final g = p.addGlyph(p.newGlyph(unicodes: [0x63], width: 3));
      g.entry = Anchor(0, 4);
      p.setVertical(p.metrics.baseline + 2, p.metrics.descent);
      expect(g.entry!.y, 6);
    });
  });
}
