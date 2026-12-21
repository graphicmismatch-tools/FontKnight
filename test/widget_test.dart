import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/main.dart';
import 'package:fontknight/ui/app_state.dart';
import 'package:fontknight/ui/editor_canvas.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('app starts, draws a pixel and undoes it', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState()..recoveryEnabled = false;
    await tester.pumpWidget(FontKnightApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Glyphs'), findsWidgets);

    final g = state.glyph!;
    final h = state.project.metrics.height;
    final before = g.pixels.where((v) => v != 0).length;
    final widthBefore = g.width;
    final canvas = find.byType(EditorCanvas);
    final topLeft = tester.getTopLeft(canvas);
    final size = tester.getSize(canvas);
    final cell = state.cellSize;
    // the glyph box is centred in a larger drawing field
    final padX = ((size.width / cell).round() - g.width) ~/ 2;
    final padY = ((size.height / cell).round() - h) ~/ 2;
    Offset at(int x, int y) => topLeft + Offset((padX + x + 0.5) * cell, (padY + y + 0.5) * cell);

    // an empty cell inside the glyph box
    var ex = -1, ey = -1;
    for (var y = 0; y < h && ex < 0; y++) {
      for (var x = 1; x < g.width - 1; x++) {
        if (g.get(x, y, h) == 0) {
          ex = x;
          ey = y;
          break;
        }
      }
    }
    await tester.tapAt(at(ex, ey), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(g.pixels.where((v) => v != 0).length, before + 1);
    expect(g.width, widthBefore);
    state.undo();
    expect(state.glyph!.pixels.where((v) => v != 0).length, before);

    // drawing two columns left of the box widens the glyph (automatic width)
    await tester.tapAt(at(-2, state.project.metrics.baseline - 1), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(g.width, widthBefore + 2);
    state.undo();
    expect(g.width, widthBefore);

    // drawing above the box asks before making every glyph taller
    final heightBefore = state.project.metrics.height;
    await tester.tapAt(at(1, -1), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('Make the font taller?'), findsOneWidget);
    await tester.tap(find.text('Keep inside'));
    await tester.pumpAndSettle();
    expect(state.project.metrics.height, heightBefore);
    await tester.tapAt(at(1, -1), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make taller'));
    await tester.pumpAndSettle();
    expect(state.project.metrics.height, heightBefore + 1);
    state.undo();
    expect(state.project.metrics.height, heightBefore);

    // typing in a text box must not trigger the one-key tool shortcuts
    state.tool = Tool.pencil;
    final selectedBefore = state.selected;
    await tester.tap(find.widgetWithText(TextField, 'Find glyph'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.pump();
    expect(state.tool, Tool.pencil);
    expect(state.selected, selectedBefore);
    // ...but they work once the text box loses focus
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    expect(state.tool, Tool.eraser);

    // every page builds
    for (final label in ['Font', 'Typography', 'Preview', 'Files', 'Glyphs']) {
      await tester.tap(find.text(label).first);
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(tester.takeException(), isNull);
    // let the live-preview font loader finish (it schedules a relayout when fonts change)
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  });

  testWidgets('phone layout: every page builds without overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final state = AppState()..recoveryEnabled = false;
    await tester.pumpWidget(FontKnightApp(state: state));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final icon in [
      Icons.tune_outlined,
      Icons.text_fields_outlined,
      Icons.visibility_outlined,
      Icons.folder_outlined,
      Icons.grid_on_outlined,
    ]) {
      await tester.tap(find.byIcon(icon));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  });

  testWidgets('typography fields check glyph names while typing and suggest them', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = AppState()..recoveryEnabled = false;
    await t.pumpWidget(FontKnightApp(state: s));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.text_fields_outlined).first);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Contextual').first);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.enterText(find.widgetWithText(TextField, 'Glyph(s)'), 'n zz');
    await t.pump();
    expect(find.text('"zz" not found'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'After (optional)'), 'uni004');
    await t.pump();
    expect(find.textContaining('uni0041'), findsWidgets);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await t.pumpAndSettle();
  });
}
