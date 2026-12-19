import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/life_list_summary.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_line.dart';

import '../../../../helpers/test_app.dart';

const _summary = LifeListSummary(total: 60, newThisYear: 8, growth: []);

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  VoidCallback? onTap,
}) async {
  tester.view.physicalSize = Size(width, 400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (scale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: LifeListLine(summary: _summary, year: 2026, onTap: onTap),
    ),
  );
}

void main() {
  testWidgets('reads the total and the year in one line', (tester) async {
    var tapped = false;
    await _pump(tester, onTap: () => tapped = true);
    expect(find.text('60 species · 8 new in 2026'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('species_life_list_line')));
    expect(tapped, isTrue);
  });

  testWidgets('one line, shortened, on a small phone at 200% text', (
    tester,
  ) async {
    await _pump(tester, width: 320, scale: 2);
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text('60 species · 8 new in 2026'));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('without onTap it is plain text, with no chevron', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });
}
