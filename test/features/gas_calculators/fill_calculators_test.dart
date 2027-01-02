import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/nitrox_fill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/top_up_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/transfill_calculator.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

void main() {
  late List<Object> base;
  setUp(
    () async => base = await getBaseOverrides(
      tankPresets: [
        TankPresetEntity.fromBuiltIn(TankPresets.steel12),
        TankPresetEntity.fromBuiltIn(TankPresets.al80),
      ],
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
    // The sheet is on top of a chip that may carry the same name.
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  const analyse = 'Always analyze the finished mix before diving it.';

  group('nitrox', () {
    testWidgets('shows the procedure, the MOD and the oxygen note', (
      tester,
    ) async {
      await pump(tester, const NitroxFillCalculator());
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      expect(find.text('Add oxygen'), findsOneWidget);
      expect(find.text('27.8 bar'), findsOneWidget);
      expect(find.text('Add air'), findsOneWidget);
      expect(find.text('172.2 bar'), findsOneWidget);
      expect(find.text('1. O₂ up to 27.8 bar'), findsOneWidget);
      expect(find.text('2. Air up to 200.0 bar'), findsOneWidget);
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

    testWidgets('names a drain pressure at which the blend works', (
      tester,
    ) async {
      await pump(tester, const NitroxFillCalculator());
      await tester.enterText(field('Pressure (bar)'), '150');
      await tester.enterText(field('O₂ (%)'), '40');
      await tester.pump();
      // The limit is 115.8 bar.
      expect(find.textContaining('Drain to 115 bar'), findsOneWidget);
      await tester.enterText(field('Pressure (bar)'), '115');
      await tester.pump();
      expect(find.textContaining('Drain to'), findsNothing);
    });

    testWidgets('lists only the gases that are needed', (tester) async {
      await pump(tester, const NitroxFillCalculator());
      await tester.enterText(field('O₂ (%)', 1), '21');
      await tester.pump();
      expect(find.text('0.0 bar'), findsOneWidget);
      expect(find.text('1. Air up to 200.0 bar'), findsOneWidget);
      expect(find.textContaining('2. '), findsNothing);
    });

    testWidgets('adds to what is left in the cylinder', (tester) async {
      await pump(tester, const NitroxFillCalculator());
      await tester.enterText(field('Pressure (bar)'), '50');
      await tester.pump();
      // 200 x 0.32 = 50 x 0.21 + x + (150 - x) x 0.21
      expect(find.text('27.8 bar'), findsOneWidget);
      expect(find.text('122.2 bar'), findsOneWidget);
      expect(find.text('1. O₂ up to 77.8 bar'), findsOneWidget);
    });

    testWidgets('refuses a cylinder last filled with trimix, until its helium '
        'is set to zero', (tester) async {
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
      GasMix start() => container.read(nitroxFillProvider).start.mix;
      expect(start().he, 45);
      expect(field('He (%)'), findsOneWidget);
      expect(find.textContaining('holds helium'), findsOneWidget);

      // Another cylinder does not inherit it.
      await choose(tester, 'Steel 12L');
      expect(start().he, 0);
      expect(find.widgetWithText(TextField, 'He (%)'), findsNothing);
      await choose(tester, 'Twin');
      expect(start().he, 45);

      // An edit of the O2 share says nothing about the helium, nor does
      // letting go of the cylinder.
      for (final o2 in ['', '32']) {
        await tester.enterText(field('O₂ (%)'), o2);
        await tester.pump();
        expect(start().he, 45);
        expect(find.textContaining('holds helium'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(start(), const GasMix(o2: 32, he: 45));
      expect(find.textContaining('holds helium'), findsOneWidget);

      // An empty cylinder holds none, whatever was in it.
      await tester.enterText(field('Pressure (bar)'), '0');
      await tester.pump();
      expect(find.textContaining('holds helium'), findsNothing);
      await tester.enterText(field('Pressure (bar)'), '20');
      await tester.pump();
      expect(find.textContaining('holds helium'), findsOneWidget);

      await tester.enterText(field('He (%)'), '0');
      await tester.pump();
      expect(start(), const GasMix(o2: 32));
      expect(find.textContaining('holds helium'), findsNothing);
      // Still there to correct a slip.
      expect(field('He (%)'), findsOneWidget);
    });

    testWidgets('warns when a warm fill stops above the working pressure', (
      tester,
    ) async {
      final container = await pump(tester, const NitroxFillCalculator());
      await choose(tester, 'Steel 12L');
      expect(find.textContaining('above the working pressure'), findsNothing);
      container.read(blenderFillTempProvider.notifier).state = 30;
      await tester.pump();
      expect(find.text('2. Air up to 206.8 bar'), findsOneWidget);
      expect(
        find.textContaining('207 bar is above the working pressure'),
        findsOneWidget,
      );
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

    testWidgets('says Air only for air', (tester) async {
      await pump(tester, const TopUpCalculator());
      expect(find.text('Air'), findsOneWidget);
      await tester.enterText(field('Pressure (bar)'), '15');
      await tester.enterText(field('O₂ (%)'), '32');
      await tester.pump();
      expect(find.text('EAN21.8'), findsOneWidget);
      // 1.4 / 0.21825 is 6.41 bar.
      expect(find.textContaining('MOD at ppO₂ 1.40: 54.1m'), findsOneWidget);
    });

    testWidgets('asks for a clean cylinder when only the finished mix is '
        'rich', (tester) async {
      await pump(tester, const TopUpCalculator());
      await tester.enterText(field('O₂ (%)'), '80');
      await tester.pump();
      expect(
        find.textContaining('finished mix holds 50.5% O₂'),
        findsOneWidget,
      );
    });

    testWidgets('refuses pure nitrogen as the top-up gas', (tester) async {
      await pump(tester, const TopUpCalculator());
      await tester.enterText(field('O₂ (%)', 1), '0');
      await tester.pump();
      expect(
        find.textContaining('top-up gas has neither oxygen'),
        findsOneWidget,
      );
    });

    testWidgets('gives the warm gauge reading when temperatures differ', (
      tester,
    ) async {
      final container = await pump(tester, const TopUpCalculator());
      container.read(blenderFillTempProvider.notifier).state = 40;
      await tester.pump();
      expect(find.text('Fill to, at 40°C'), findsOneWidget);
      expect(find.text('213.6 bar'), findsOneWidget);

      // A cylinder rated for the settled pressure is over it while warm.
      await choose(tester, 'Steel 12L');
      expect(
        find.textContaining('214 bar is above the working pressure'),
        findsOneWidget,
      );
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
      expect(find.textContaining('MOD at ppO₂ 1.40: 64.'), findsOneWidget);
      expect(find.textContaining('MOD at ppO₂ 1.60: '), findsOneWidget);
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

  group('transfill between own cylinders', () {
    const bare = EquipmentItem(
      id: 'bare',
      name: 'Bare tank',
      type: EquipmentType.tank,
    );

    testWidgets('asks for the volume one of them has not recorded', (
      tester,
    ) async {
      await pump(tester, const TransfillCalculator(), tanks: [bare]);
      await choose(tester, 'Bare tank');
      expect(find.text('Enter a cylinder volume.'), findsOneWidget);

      await tester.enterText(field('Cylinder water capacity (L)'), '12');
      await tester.pump();
      expect(find.text('Enter a cylinder volume.'), findsNothing);
      expect(find.text('Result'), findsOneWidget);
    });

    testWidgets('refuses the same one on both sides', (tester) async {
      await pump(tester, const TransfillCalculator(), tanks: [bare]);
      await choose(tester, 'Bare tank');
      await choose(tester, 'Bare tank', 1);
      expect(
        find.textContaining('same cylinder is chosen on both sides'),
        findsOneWidget,
      );
    });

    testWidgets('takes one preset on both sides', (tester) async {
      await pump(tester, const TransfillCalculator());
      await choose(tester, 'Steel 12L');
      await choose(tester, 'Steel 12L', 1);
      expect(find.textContaining('same cylinder'), findsNothing);
      expect(find.text('Result'), findsOneWidget);
    });
  });

  test('a new cylinder does not inherit what the last one filled in', () {
    final typed = const FillCylinderInput(
      pressureBar: 60,
    ).copyWith(mix: const GasMix(o2: 30), volumeLiters: 7);
    const bare = FillCylinder(name: 'Bare');
    // Typed values describe the cylinder at hand, so they stay.
    expect(typed.withCylinder(bare).mix, const GasMix(o2: 30));
    expect(typed.withCylinder(bare).volumeLiters, 7);
    // But not for the cylinder after it.
    final next = typed.withCylinder(bare).withCylinder(bare);
    expect(next.mix, const GasMix(o2: 21));
    expect(next.volumeLiters, 0);

    final after = typed
        .withCylinder(
          const FillCylinder(
            name: 'Full',
            volumeLiters: 24,
            mix: GasMix(o2: 18, he: 45),
          ),
        )
        .withCylinder(bare);
    expect(after.mix, const GasMix(o2: 21));
    expect(after.volumeLiters, 0);
    expect(after.pressureBar, 60);
  });

  test('a mix typed for a chosen cylinder is not the next one\'s', () {
    const bare = FillCylinder(name: 'Bare');
    final typed = const FillCylinderInput(
      pressureBar: 60,
    ).withCylinder(bare).copyWith(mix: const GasMix(o2: 18, he: 45));
    expect(typed.mix, const GasMix(o2: 18, he: 45));
    expect(typed.withCylinder(bare).mix, const GasMix(o2: 21));
  });

  test('a removed cylinder leaves nothing to the next one', () {
    const bare = FillCylinder(name: 'Bare');
    const full = FillCylinder(
      name: 'Full',
      volumeLiters: 24,
      mix: GasMix(o2: 18, he: 45),
    );
    const start = FillCylinderInput(pressureBar: 60);

    final removed = start.withCylinder(full).withoutCylinder();
    // What it filled in stays on screen until another one is chosen.
    expect(removed.mix, const GasMix(o2: 18, he: 45));
    expect(removed.volumeLiters, 24);
    expect(removed.withCylinder(bare).mix, const GasMix(o2: 21));
    expect(removed.withCylinder(bare).volumeLiters, 0);

    // Nor does what the diver typed about the removed one.
    final typed = start
        .withCylinder(bare)
        .copyWith(mix: const GasMix(o2: 32), volumeLiters: 7)
        .withoutCylinder()
        .withCylinder(bare);
    expect(typed.mix, const GasMix(o2: 21));
    expect(typed.volumeLiters, 0);

    // Typed after the removal, it describes the cylinder at hand again.
    final again = removed
        .copyWith(mix: const GasMix(o2: 32))
        .withCylinder(bare);
    expect(again.mix, const GasMix(o2: 32));
  });

  group('transfill in cubic feet', () {
    Future<ProviderContainer> pumpImperial(
      WidgetTester tester, {
      List<EquipmentItem> tanks = const [],
    }) async {
      final container = await pump(
        tester,
        const TransfillCalculator(),
        tanks: tanks,
      );
      final settings = container.read(settingsProvider.notifier);
      await settings.setVolumeUnit(VolumeUnit.cubicFeet);
      await settings.setPressureUnit(PressureUnit.psi);
      await tester.pumpAndSettle();
      return container;
    }

    String text(WidgetTester tester, String label, [int index = 0]) =>
        tester.widget<TextField>(field(label, index)).controller!.text;

    testWidgets('sizes a cylinder by its rating', (tester) async {
      final container = await pumpImperial(tester);
      expect(field('Rated capacity (cuft)'), findsOneWidget);
      expect(find.textContaining('water capacity'), findsNothing);

      await tester.enterText(field('Rated capacity (cuft)'), '300');
      await tester.enterText(field('Working pressure (psi)'), '2400');
      await tester.enterText(field('Pressure (psi)'), '2400');
      await choose(tester, 'AL80', 1);
      expect(text(tester, 'Rated capacity (cuft)', 1), '77.4');
      expect(text(tester, 'Working pressure (psi)', 1), '3000');
      await tester.enterText(field('Pressure (psi)', 1), '500');
      await tester.pump();

      // 51.3 L of water, not the 8495 L that 300 cuft of water would be.
      final fill = container.read(transfillProvider);
      expect(fill.storage.volumeLiters, closeTo(51.3, 0.1));
      expect(fill.receiver.volumeLiters, 11.1);
      expect(find.text('2062 psi'), findsNWidgets(2));
    });

    testWidgets('keeps the typed size when the form is rebuilt', (
      tester,
    ) async {
      final container = await pumpImperial(tester);
      await tester.enterText(field('Rated capacity (cuft)'), '80');
      await tester.enterText(field('Working pressure (psi)'), '3000');
      await tester.pump();
      // "An 80" is an AL80.
      expect(container.read(transfillProvider).storage.volumeLiters, 11.1);
      await choose(tester, 'AL80', 1);
      expect(text(tester, 'Rated capacity (cuft)'), '80');
      expect(text(tester, 'Working pressure (psi)'), '3000');
    });

    testWidgets('a corrected rating keeps a known water volume', (
      tester,
    ) async {
      final own = EquipmentItem(
        id: 'own',
        name: 'Own tank',
        type: EquipmentType.tank,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'own',
            key: EquipmentAttrKeys.volumeL,
            valueNum: 11.1,
          ),
        ],
      );
      final container = await pumpImperial(tester, tanks: [own]);
      await choose(tester, 'Own tank');
      await tester.enterText(field('Working pressure (psi)'), '3000');
      await tester.pump();
      expect(container.read(transfillProvider).storage.volumeLiters, 11.1);
      expect(text(tester, 'Rated capacity (cuft)'), '77.4');
    });

    testWidgets('warns above the rating on the form', (tester) async {
      final container = await pumpImperial(tester);
      final above = find.textContaining('is above the working pressure');
      await tester.enterText(field('Pressure (psi)'), '4350');
      await tester.enterText(field('Rated capacity (cuft)', 1), '80');
      await tester.enterText(field('Working pressure (psi)', 1), '2400');
      await tester.pump();
      expect(
        find.textContaining('of the receiving cylinder (2400 psi)'),
        findsOneWidget,
      );
      await tester.enterText(field('Working pressure (psi)', 1), '5000');
      await tester.pump();
      expect(above, findsNothing);

      // A corrected rating replaces the chosen cylinder's own.
      await choose(tester, 'AL80', 1);
      expect(
        find.textContaining('above the working pressure of AL80 (3000 psi)'),
        findsOneWidget,
      );
      await tester.enterText(field('Working pressure (psi)', 1), '2400');
      await tester.pump();
      expect(
        find.textContaining('above the working pressure of AL80 (2400 psi)'),
        findsOneWidget,
      );

      // In liters a removed cylinder leaves no rating to see or correct.
      await container
          .read(settingsProvider.notifier)
          .setVolumeUnit(VolumeUnit.liters);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('above the working pressure of AL80 (2400 psi)'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(above, findsNothing);
    });

    testWidgets('warns above the rating the form filled in', (tester) async {
      await pumpImperial(tester);
      final shown = text(tester, 'Working pressure (psi)', 1);
      await tester.enterText(field('Pressure (psi)'), '4350');
      await tester.pump();
      expect(
        find.textContaining('of the receiving cylinder ($shown psi)'),
        findsOneWidget,
      );
    });

    testWidgets('asks for the rating a size needs', (tester) async {
      const bare = EquipmentItem(
        id: 'bare',
        name: 'Bare tank',
        type: EquipmentType.tank,
      );
      final container = await pumpImperial(tester, tanks: [bare]);
      await choose(tester, 'Bare tank');
      expect(text(tester, 'Rated capacity (cuft)'), '');
      expect(text(tester, 'Working pressure (psi)'), '');
      await tester.enterText(field('Rated capacity (cuft)'), '80');
      await tester.pump();
      expect(container.read(transfillProvider).storage.volumeLiters, 0);
      expect(find.textContaining('Enter the working pressure'), findsOneWidget);
      // In full, on a phone too.
      tester.view.physicalSize = const Size(360, 2400);
      await tester.pumpAndSettle();
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.textContaining('Enter the working pressure'),
            )
            .didExceedMaxLines,
        isFalse,
      );

      await tester.enterText(field('Working pressure (psi)'), '3000');
      await tester.pump();
      expect(container.read(transfillProvider).storage.volumeLiters, 11.1);
      expect(find.textContaining('Enter the working pressure'), findsNothing);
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
