import 'package:flutter/gestures.dart';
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
    final state = AppState();
    await tester.pumpWidget(FontKnightApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Glyphs'), findsWidgets);

    final g = state.glyph!;
    final before = g.pixels.where((v) => v != 0).length;
    final canvas = find.byType(EditorCanvas);
    final topLeft = tester.getTopLeft(canvas);
    // cell (2, 1) of the glyph grid: the canvas has a 2-cell margin left and 1 cell on top
    final cell = state.cellSize;
    await tester.tapAt(topLeft + Offset((2 + 2.5) * cell, (1 + 1.5) * cell), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(g.pixels.where((v) => v != 0).length, before + 1);
    state.undo();
    expect(state.glyph!.pixels.where((v) => v != 0).length, before);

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
    final state = AppState();
    await tester.pumpWidget(FontKnightApp(state: state));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final icon in [Icons.tune_outlined, Icons.text_fields_outlined, Icons.visibility_outlined, Icons.folder_outlined, Icons.grid_on_outlined]) {
      await tester.tap(find.byIcon(icon));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  });
}
