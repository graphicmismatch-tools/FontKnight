import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/core/starter.dart';
import 'package:fontknight/ui/glyph_ref_field.dart';
import 'package:fontknight/ui/glyphs_page.dart' show glyphCaption, glyphSymbol;

void main() {
  final p = createStarterProject()..kernClasses['round'] = ['uni004F'];

  test('glyph references are checked while typing', () {
    expect(GlyphRefField.check(p, '', RefKind.glyph), isNull);
    expect(GlyphRefField.check(p, 'A', RefKind.glyph), isNull);
    expect(GlyphRefField.check(p, 'uni0041', RefKind.glyphOrClass), isNull);
    expect(GlyphRefField.check(p, '@round', RefKind.glyphOrClass), isNull);
    expect(GlyphRefField.check(p, '@nope', RefKind.glyphOrClass), 'No class @nope');
    expect(GlyphRefField.check(p, '@round', RefKind.glyph), isNotNull);
    expect(GlyphRefField.check(p, 'A @round zz', RefKind.list), '"zz" not found');
    expect(GlyphRefField.check(p, 'AV', RefKind.sequence), isNull);
    expect(GlyphRefField.check(p, 'A\u4e00', RefKind.sequence), contains('\u4e00'));
    expect(GlyphRefField.check(p, '.high', RefKind.replacement), isNull);
    expect(GlyphRefField.check(p, '.', RefKind.replacement), isNotNull);
  });

  test('invisible characters get readable captions', () {
    expect(glyphCaption(0x20), 'space');
    expect(glyphSymbol(0x20), '␣');
    expect(glyphSymbol(0x301), '◌\u0301');
    expect(glyphCaption(0x41), 'A');
  });
}
