import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/nitrox_fill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/top_up_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/transfill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_list_content.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

void main() {
  late List<Object> base;
  setUp(
    () async => base = await getBaseOverrides(
      tankPresets: [TankPresetEntity.fromBuiltIn(TankPresets.steel12)],
    ),
  );

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    List<EquipmentItem> tanks = const [],
    CylinderFill? lastFill,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          activeEquipmentProvider.overrideWith((ref) async => tanks),
          fillsForEquipmentProvider.overrideWith(
            (ref, id) async => [?lastFill],
          ),
        ].cast(),
        child: child,
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byWidget(child)),
    );
    // Round figures to compare against; the default is a real-gas model.
    container.read(blenderGasModelProvider.notifier).state =
        BlendGasModel.ideal;
    await tester.pump();
    return container;
  }

  Finder field(String label, [int index = 0]) =>
      find.widgetWithText(TextField, label).at(index);

  Future<void> choose(WidgetTester tester, String name, [int card = 0]) async {
    await tester.tap(find.text('Choose cylinder').at(card));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  const analyse = 'Always analyze the finished mix before diving it.';

  group('nitrox', () {
    testWidgets('shows the procedure, the MOD and the oxygen note', (
      tester,
    ) async {
      await pump(tester, const NitroxFillCalculator());
      expect(find.textContaining('27.8'), findsWidgets);
      expect(find.textContaining('MOD at ppO₂ 1.40: 33.7m'), findsOneWidget);
      expect(find.textContaining('100% O₂ goes into'), findsOneWidget);
      expect(find.text(analyse), findsOneWidget);
      expect(find.textContaining('He (%)'), findsNothing);
    });

    testWidgets('air on air needs no oxygen, so it has no oxygen note', (
      tester,
    ) async {
      await pump(tester, const NitroxFillCalculator());
      await tester.enterText(field('O₂ (%)', 1), '21');
      await tester.pump();
      expect(find.textContaining('oxygen clean'), findsNothing);
    });

    testWidgets('says how far to drain', (tester) async {
      await pump(tester, const NitroxFillCalculator());
      await tester.enterText(field('Pressure (bar)'), '190');
      await tester.pump();
      expect(find.textContaining('Drain to'), findsOneWidget);
      expect(find.text(analyse), findsNothing);
    });

    testWidgets('refuses a cylinder last filled with trimix, until it is '
        'cleared', (tester) async {
      final t = DateTime(2026, 1, 2);
      final container = await pump(
        tester,
        const NitroxFillCalculator(),
        tanks: [
          const EquipmentItem(id: 'e', name: 'Twin', type: EquipmentType.tank),
        ],
        lastFill: CylinderFill(
          id: 'f',
          passportId: 'p',
          equipmentId: 'e',
          filledAt: t,
          o2Percent: 18,
          hePercent: 45,
          createdAt: t,
          updatedAt: t,
        ),
      );
      await tester.enterText(field('Pressure (bar)'), '20');
      await tester.pump();
      await choose(tester, 'Twin');
      expect(container.read(nitroxFillProvider).start.mix.he, 45);
      expect(find.textContaining('holds helium'), findsOneWidget);

      // Another cylinder does not inherit helium the form never showed.
      await choose(tester, 'Steel 12L');
      expect(container.read(nitroxFillProvider).start.mix.he, 0);
      await choose(tester, 'Twin');
      expect(container.read(nitroxFillProvider).start.mix.he, 45);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(container.read(nitroxFillProvider).start.mix.he, 0);
      expect(find.textContaining('holds helium'), findsNothing);
    });
  });

  group('top-up', () {
    testWidgets('names the finished mix', (tester) async {
      await pump(tester, const TopUpCalculator());
      await tester.enterText(field('O₂ (%)'), '18');
      await tester.enterText(field('He (%)'), '45');
      await tester.pump();
      expect(find.text('Tx 19.5/22.5'), findsOneWidget);
      expect(find.textContaining('not breathable'), findsNothing);
    });

    testWidgets('warns about a hypoxic mix and an overfilled cylinder', (
      tester,
    ) async {
      await pump(tester, const TopUpCalculator());
      await choose(tester, 'Steel 12L');
      expect(find.text('Steel 12L · 200 bar'), findsOneWidget);
      expect(find.textContaining('above the working pressure'), findsNothing);
      await tester.enterText(field('O₂ (%)'), '8');
      await tester.enterText(field('He (%)'), '70');
      await tester.enterText(field('End pressure (bar)'), '230');
      await tester.pump();
      expect(
        find.textContaining('230 bar is above the working pressure'),
        findsOneWidget,
      );
      expect(find.textContaining('below 0.18'), findsOneWidget);
    });

    testWidgets('flags a mix over 100%', (tester) async {
      await pump(tester, const TopUpCalculator());
      await tester.enterText(field('He (%)'), '90');
      await tester.pump();
      expect(find.textContaining('cannot exceed 100%'), findsWidgets);
    });

    testWidgets('gives the warm gauge reading when temperatures differ', (
      tester,
    ) async {
      final container = await pump(tester, const TopUpCalculator());
      container.read(blenderFillTempProvider.notifier).state = 40;
      await tester.pump();
      expect(find.text('Fill to, at 40°C'), findsOneWidget);
      expect(find.text('213.6 bar'), findsOneWidget);
    });
  });

  group('transfill', () {
    testWidgets('equalizes trimix into a part-filled cylinder', (tester) async {
      await pump(tester, const TransfillCalculator());
      await tester.enterText(field('O₂ (%)'), '18');
      await tester.enterText(field('He (%)'), '45');
      await tester.pump();
      expect(find.text('171.0 bar'), findsNWidgets(2));
      expect(find.text('Tx 18.9/31.8'), findsOneWidget);
    });

    testWidgets('fills by an increase, then carries the pressure over', (
      tester,
    ) async {
      final container = await pump(tester, const TransfillCalculator());
      await tester.tap(find.text('Raise pressure by'));
      await tester.pump();
      expect(find.text('100.0 bar'), findsOneWidget);
      expect(find.text('188.0 bar'), findsOneWidget);

      await tester.tap(find.byKey(const Key('transfill-carry-over')));
      await tester.pumpAndSettle();
      expect(
        container.read(transfillProvider).storage.pressureBar,
        closeTo(188, 1e-6),
      );
      expect(find.widgetWithText(TextField, '188'), findsOneWidget);

      await tester.enterText(field('Raise pressure by (bar)'), '190');
      await tester.pump();
      expect(find.textContaining('too low for that increase'), findsOneWidget);
    });

    testWidgets('names what is missing', (tester) async {
      await pump(tester, const TransfillCalculator());
      await tester.enterText(field('Cylinder water capacity (L)'), '');
      await tester.pump();
      expect(find.text('Enter a cylinder volume.'), findsOneWidget);
      await tester.enterText(field('Cylinder water capacity (L)'), '50');
      await tester.enterText(field('Pressure (bar)'), '40');
      await tester.pump();
      expect(find.textContaining('must be higher'), findsOneWidget);
    });

    testWidgets('a preset fills in the volume of the card it is chosen on', (
      tester,
    ) async {
      final container = await pump(tester, const TransfillCalculator());
      await choose(tester, 'Steel 12L');
      expect(container.read(transfillProvider).storage.volumeLiters, 12);
      expect(container.read(transfillProvider).receiver.cylinder, isNull);
    });
  });

  testWidgets('the hub lists and resets its calculators', (tester) async {
    final container = await pump(tester, const GasBlenderListContent());
    for (final title in [
      'Trimix blender',
      'Nitrox blender',
      'Top-up',
      'Transfill',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    container.read(topUpFillProvider.notifier).state = const TopUpFill(
      fillGas: GasMix(o2: 50),
    );
    container.read(blenderTargetPressureProvider.notifier).state = 99;
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(container.read(topUpFillProvider).fillGas, const GasMix(o2: 21));
    expect(container.read(blenderTargetPressureProvider), 200);
  });
}
