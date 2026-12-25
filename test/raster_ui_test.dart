import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/core/bitmap_fonts.dart';
import 'package:fontknight/main.dart';
import 'package:fontknight/ui/app_state.dart';
import 'package:material_ui/material_ui.dart';

Future<AppState> start(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = AppState()..recoveryEnabled = false;
  await tester.pumpWidget(FontKnightApp(state: s));
  await tester.pumpAndSettle();
  return s;
}

Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey k, {bool shift = false}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(k);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Let the delayed preview-font build finish before the test ends.
Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('copy, paste as reference, select several, delete, undo', (tester) async {
    final s = await start(tester, const Size(1600, 1000));
    final p = s.project;
    String n(int cp) => p.glyphForChar(cp)!.name;
    s.select(n(0x41));
    await ctrl(tester, LogicalKeyboardKey.keyC);
    s.select(n(0x42));
    await ctrl(tester, LogicalKeyboardKey.keyV, shift: true);
    expect(s.glyph!.components.single.glyph, n(0x41));
    s.undo();
    expect(s.glyph!.components, isEmpty);

    s.showGlyphs([n(0x43), n(0x44)]);
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.text('Edit all'));
    await tester.pumpAndSettle();
    final widths = [s.project.glyph(n(0x43))!.width, s.project.glyph(n(0x44))!.width];
    await tester.tap(find.text('Embolden (+1 px)'));
    await tester.pumpAndSettle();
    expect([s.project.glyph(n(0x43))!.width, s.project.glyph(n(0x44))!.width], widths.map((w) => w + 1));
    await tester.scrollUntilVisible(find.text('Delete 2 glyphs'), 100, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Delete 2 glyphs'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(s.project.glyphForChar(0x43), isNull);
    s.undo();
    expect(s.project.glyphForChar(0x43), isNotNull);
    await settle(tester);
  });

  testWidgets('switching pixel size can be undone', (tester) async {
    final s = await start(tester, const Size(1600, 1000));
    s.beginProjectEdit();
    s.project.strikes.add(resizedProject(s.project, 24));
    s.touch();
    await tester.tap(find.text('Font'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Edit').first);
    await tester.tap(find.widgetWithText(TextButton, 'Edit').first);
    await tester.pumpAndSettle();
    expect(s.project.metrics.height, 24);
    s.undo();
    await tester.pumpAndSettle();
    expect([s.project.metrics.height, s.project.strikes.single.metrics.height], [12, 24]);
    await settle(tester);
  });

  for (final size in const [Size(1400, 1000), Size(393, 851)]) {
    testWidgets('every page and tab lays out at $size', (tester) async {
      final s = await start(tester, size);
      s.markAll([s.project.glyphs[1].name, s.project.glyphs[2].name]);
      await tester.pumpAndSettle();
      for (final icon in [Icons.tune_outlined, Icons.text_fields_outlined]) {
        await tester.tap(find.byIcon(icon).last);
        await tester.pumpAndSettle();
      }
      for (final tab in ['Ligatures', 'Alternates', 'Contextual', 'Marks']) {
        await tester.ensureVisible(find.text(tab));
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
      }
      expect(find.text('Place anchors automatically'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.folder_outlined).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find problems'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await settle(tester);
    });
  }
}
