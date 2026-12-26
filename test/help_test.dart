import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fontknight/main.dart';
import 'package:fontknight/ui/app_state.dart';
import 'package:fontknight/ui/help_content.dart';
import 'package:fontknight/ui/help_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('help links point to terms, and ids are unique', () {
    final ids = [
      for (final g in helpGroups)
        for (final t in g.terms) t.id,
    ];
    expect(ids.toSet().length, ids.length);
    final links = [
      for (final t in helpTopics) ...t.see,
      for (final g in helpGroups)
        for (final t in g.terms) ...t.see,
    ];
    expect(links.where((l) => !ids.contains(l)), isEmpty);
  });

  test('search finds terms by their other names, best match first', () {
    for (final (q, id) in [
      ('capline', 'cap-height'),
      ('Baseline', 'baseline'),
      ('midline', 'x-height'),
      ('leading', 'line-gap'),
      ('tracking', 'letter-spacing'),
      ('ss01', 'alternate'),
      ('bdf', 'bitmap-font'),
    ]) {
      expect(searchTerms(q).first.id, id, reason: q);
    }
    expect(searchTerms('qqqq'), isEmpty);
  });

  for (final size in const [Size(1400, 900), Size(360, 740)]) {
    testWidgets('help opens, links, searches and closes at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = AppState()..recoveryEnabled = false;
      await t.pumpWidget(FontKnightApp(state: s));
      await t.pumpAndSettle();

      // the guide for the current page is open and leads to a term
      await t.tap(find.byTooltip('Help (F1)'));
      await t.pumpAndSettle();
      expect(find.text('Draw past the edge'), findsOneWidget);
      final chip = find.widgetWithText(ActionChip, 'Baseline').first;
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(find.textContaining('The line letters stand on').hitTestable(), findsOneWidget);

      // search
      await t.enterText(find.byType(TextField).hitTestable(), 'capline');
      await t.pumpAndSettle();
      expect(find.text('Cap height (cap line)').hitTestable(), findsWidgets);
      await t.enterText(find.byType(TextField).hitTestable(), 'qqqq');
      await t.pumpAndSettle();
      expect(find.textContaining('Nothing found'), findsOneWidget);
      await t.tap(find.byTooltip('Clear search'));
      await t.pumpAndSettle();
      await t.tap(find.text('Shortcuts'));
      await t.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(HelpPage), findsNothing);

      // "?" beside a heading opens its term
      s.showPage!(1);
      await t.pumpAndSettle();
      final button = find.byTooltip('What is this? (Baseline)');
      await t.scrollUntilVisible(
        button,
        200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable().first,
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.textContaining('The line letters stand on').hitTestable(), findsOneWidget);

      // a guide can lead back to its page
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      final files = find.text('Files: save, check, import and export');
      await t.ensureVisible(files);
      await t.pumpAndSettle();
      await t.tap(files);
      await t.pumpAndSettle();
      final go = find.text('Go to this page');
      await t.ensureVisible(go);
      await t.pumpAndSettle();
      await t.tap(go);
      await t.pumpAndSettle();
      expect(find.byType(HelpPage), findsNothing);
      expect(find.text('Find problems').hitTestable().evaluate().isNotEmpty || size.width < 700, isTrue);
      expect(t.takeException(), isNull);

      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await t.pumpAndSettle();
    });
  }
}
