import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_blender_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/nitrox_fill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/top_up_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/transfill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_blender_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_summary_widget.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';

import '../../helpers/info_sheets.dart';
import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

void main() {
  late List<Object> base;
  setUp(() async => base = await getBaseOverrides());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1400, 1600),
    Locale? locale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: base.cast(),
        locale: locale ?? const Locale('en'),
        child: child,
      ),
    );
    await tester.pump();
  }

  final widgetForId = <String, Type>{
    'trimix': GasBlenderCalculator,
    'nitrox': NitroxFillCalculator,
    'top-up': TopUpCalculator,
    'transfill': TransfillCalculator,
  };

  testWidgets('ids, tools and widgets cover the same calculators', (
    tester,
  ) async {
    late List<String> ids;
    await pump(
      tester,
      Builder(
        builder: (context) {
          ids = [for (final tool in gasBlenderToolsOf(context)) tool.id];
          return const SizedBox.shrink();
        },
      ),
    );
    expect(ids, kGasBlenderIds);
    expect(widgetForId.keys, kGasBlenderIds);
  });

  for (final MapEntry(key: id, value: type) in widgetForId.entries) {
    testWidgets('$id has its title, its actions and one info sheet', (
      tester,
    ) async {
      await pump(tester, GasBlenderDetailPage(toolId: id));
      expect(find.byType(type), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.byKey(const Key('blender-settings')),
        id == 'nitrox' ? findsNothing : findsOneWidget,
      );

      await pump(tester, GasBlenderDetailPage(toolId: id, embedded: true));
      expect(find.byType(type), findsOneWidget);
      expect(find.byType(PlanningToolPane), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(await openEveryInfoSheet(tester), 1);
    });

    // German has the longest labels, and 320 is the narrowest phone.
    for (final locale in ['en', 'de', 'ar']) {
      testWidgets('$id fits a narrow phone ($locale)', (tester) async {
        await pump(
          tester,
          GasBlenderDetailPage(toolId: id),
          size: const Size(320, 3000),
          locale: Locale(locale),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('an unknown id falls back to the summary', (tester) async {
    await pump(tester, const GasBlenderDetailPage(toolId: 'nope'));
    expect(find.byType(GasCalculatorsSummaryWidget), findsOneWidget);
    expect(find.text('Gas blender'), findsWidgets);
  });
}
