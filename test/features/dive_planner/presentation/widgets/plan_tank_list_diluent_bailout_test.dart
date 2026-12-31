import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_tank_list.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The cylinder dialog's "Also usable as bailout" tick on a diluent (issue
/// #5499), and how the list shows such a cylinder.
void main() {
  late String? previousLocale;

  setUp(() {
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en';
  });

  tearDown(() {
    Intl.defaultLocale = previousLocale;
  });

  Future<ProviderContainer> pumpList(
    WidgetTester tester, {
    PlanMode mode = PlanMode.ccr,
  }) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: const SingleChildScrollView(child: PlanTankList()),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanTankList)),
    );
    container.read(divePlanNotifierProvider.notifier).updateMode(mode);
    await tester.pumpAndSettle();
    return container;
  }

  final alsoBailout = find.byKey(const ValueKey('diluentAlsoBailout'));
  Finder diluentTile() => find.widgetWithText(CheckboxListTile, 'Diluent');

  // The tick sits at the foot of the dialog's scrolling form, below the
  // default 800x600 test surface: bring it into view before tapping.
  Future<void> tapAlsoBailout(WidgetTester tester) async {
    await tester.ensureVisible(alsoBailout);
    await tester.pumpAndSettle();
    await tester.tap(alsoBailout);
    await tester.pumpAndSettle();
  }

  Future<void> tapDiluent(WidgetTester tester) async {
    await tester.ensureVisible(diluentTile());
    await tester.pumpAndSettle();
    await tester.tap(diluentTile());
    await tester.pumpAndSettle();
  }

  const sharedDiluent = DiveTank(
    id: 'dil2',
    name: 'Side left',
    volume: 11.1,
    startPressure: 207,
    gasMix: GasMix(o2: 21),
    role: TankRole.diluent,
    order: 2,
    diluentAlsoBailout: true,
  );

  testWidgets('the tick shows only once Diluent is ticked', (tester) async {
    await pumpList(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    expect(alsoBailout, findsNothing);
    await tapDiluent(tester);
    await tester.pumpAndSettle();
    expect(alsoBailout, findsOneWidget);
    expect(find.text('Also usable as bailout'), findsOneWidget);
  });

  testWidgets('ticking it saves a diluent that is also the bailout', (
    tester,
  ) async {
    final container = await pumpList(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tapDiluent(tester);
    await tester.pumpAndSettle();
    await tapAlsoBailout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = container.read(divePlanNotifierProvider).tanks.last;
    expect(added.role, TankRole.diluent);
    expect(added.diluentAlsoBailout, isTrue);
  });

  testWidgets('unticking Diluent clears it', (tester) async {
    final container = await pumpList(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tapDiluent(tester);
    await tester.pumpAndSettle();
    await tapAlsoBailout(tester);
    await tester.pumpAndSettle();
    await tapDiluent(tester);
    await tester.pumpAndSettle();
    expect(alsoBailout, findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = container.read(divePlanNotifierProvider).tanks.last;
    expect(added.role, isNot(TankRole.diluent));
    expect(added.diluentAlsoBailout, isFalse);
  });

  testWidgets('editing such a diluent shows both ticks set', (tester) async {
    final container = await pumpList(tester);
    container.read(divePlanNotifierProvider.notifier).addTank(sharedDiluent);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InputChip, 'Side left'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(diluentTile()).value, isTrue);
    expect(tester.widget<CheckboxListTile>(alsoBailout).value, isTrue);
  });

  testWidgets('the list names it diluent and bailout and says the bailout '
      'comes from it', (tester) async {
    final container = await pumpList(tester);
    expect(find.text('No bailout cylinder yet'), findsOneWidget);

    container.read(divePlanNotifierProvider.notifier).addTank(sharedDiluent);
    await tester.pumpAndSettle();
    expect(find.textContaining('Diluent / Bailout • '), findsOneWidget);
    expect(find.text('Bailout from the diluent cylinder'), findsOneWidget);
    expect(find.text('No bailout cylinder yet'), findsNothing);
  });

  testWidgets('absent on open circuit', (tester) async {
    await pumpList(tester, mode: PlanMode.oc);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(alsoBailout, findsNothing);
  });

  for (final mode in [PlanMode.scr, PlanMode.pscr]) {
    testWidgets('absent on ${mode.name}, where the diluent is the supply', (
      tester,
    ) async {
      await pumpList(tester, mode: mode);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tapDiluent(tester);
      await tester.pumpAndSettle();
      expect(alsoBailout, findsNothing);
    });
  }
}
