import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/cylinder_configs/presentation/providers/cylinder_config_providers.dart';
import 'package:submersion/features/dive_log/data/services/diver_gas_switch_writer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_gas_switch_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';

/// The Cylinders card's "Make sidemount pair" action (issue #5484), apart
/// from the card's other tests, which are at the file size limit.
void main() {
  final l = AppLocalizationsEn();
  final t0 = DateTime.utc(2026, 3, 9, 9);
  const back = DiveTank(
    id: 'a',
    volume: 12,
    workingPressure: 232,
    startPressure: 200,
    endPressure: 60,
    gasMix: GasMix(o2: 32),
  );
  const deco = DiveTank(
    id: 'b',
    volume: 7,
    startPressure: 200,
    endPressure: 140,
    gasMix: GasMix(o2: 50),
    role: TankRole.deco,
    order: 1,
  );
  final oc = Dive(id: 'dive', dateTime: t0, entryTime: t0, tanks: const [back]);
  final twoGas = oc.copyWith(
    tanks: const [back, deco],
    runtime: const Duration(minutes: 50),
  );

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<RecordEditController<Dive>> pumpEditor(
    WidgetTester tester,
    Dive dive, {
    DiveComputer? computer,
  }) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = RecordEditController<Dive>(onSave: (_) async {})
      ..unlock(dive)
      ..openCard('tanks');
    addTearDown(controller.dispose);
    loadGasSwitches(
      controller.session!,
      read: () async => const [],
      writer: _NoWriter.new,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(settingsNotifier: MockSettingsNotifier()),
          tankPressuresProvider(dive.id).overrideWith((ref) async => const {}),
          cylinderConfigsProvider.overrideWith((ref) async => const []),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          if (computer != null)
            diveComputerByIdProvider(
              computer.id,
            ).overrideWith((ref) async => computer),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecordEditScope<Dive>(
                controller: controller,
                child: DiveTanksCardEditor(session: controller.session!),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  // Issue #5484: a computer with no sidemount mode logged the pair as Air
  // and a stand-in EAN22.
  group('make sidemount pair', () {
    const pairKey = ValueKey('make_sidemount_pair');
    const air = DiveTank(
      id: 'a',
      startPressure: 200,
      endPressure: 95,
      gasMix: GasMix(o2: 21),
    );
    const standIn = DiveTank(
      id: 'b',
      startPressure: 200,
      endPressure: 100,
      gasMix: GasMix(o2: 22),
      order: 1,
    );
    final hud = oc.copyWith(tanks: const [air, standIn]);

    testWidgets('a close pair offers the action and Apply makes the pair', (
      tester,
    ) async {
      final c = await pumpEditor(tester, hud);

      await tester.ensureVisible(find.byKey(pairKey));
      await tester.tap(find.byKey(pairKey));
      await tester.pumpAndSettle();
      expect(find.text(l.diveLog_tank_sidemountSheetTitle), findsOneWidget);
      await tester.tap(find.text(l.diveLog_tank_sidemountApply));
      await tester.pumpAndSettle();

      final tanks = c.session!.valueOf(diveTanksField);
      expect(tanks.map((t) => (t.gasMix.o2, t.role)), [
        (21.0, TankRole.sidemountLeft),
        (21.0, TankRole.sidemountRight),
      ]);
      expect(c.session!.changedCardIds, {'tanks'});
    });

    testWidgets('the sheet numbers the pair as the rows do (issue #5806)', (
      tester,
    ) async {
      // The leaner cylinder is stored second and listed first.
      final c = await pumpEditor(
        tester,
        oc.copyWith(
          tanks: [standIn.copyWith(order: 0), air.copyWith(order: 1)],
        ),
      );

      await tester.ensureVisible(find.byKey(pairKey));
      await tester.tap(find.byKey(pairKey));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('sidemount_real_gas')),
          matching: find.text(l.diveLog_edit_tankCard_title(1)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.diveLog_tank_sidemountApply));
      await tester.pumpAndSettle();

      // Cylinder 1 is the air one.
      final tanks = c.session!.valueOf(diveTanksField);
      expect(tanks.map((t) => t.gasMix.o2), [21.0, 21.0]);
    });

    testWidgets('the sheet offers Cylinder 1 before Cylinder 2, and still '
        'starts on the cylinder stored first', (tester) async {
      final c = await pumpEditor(
        tester,
        oc.copyWith(
          tanks: [standIn.copyWith(order: 0), air.copyWith(order: 1)],
        ),
      );

      await tester.ensureVisible(find.byKey(pairKey));
      await tester.tap(find.byKey(pairKey));
      await tester.pumpAndSettle();
      for (final key in ['sidemount_real_gas', 'sidemount_left']) {
        Finder button(int number) => find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text(l.diveLog_edit_tankCard_title(number)),
        );
        expect(
          tester.getCenter(button(1)).dx,
          lessThan(tester.getCenter(button(2)).dx),
          reason: key,
        );
      }
      await tester.tap(find.text(l.diveLog_tank_sidemountApply));
      await tester.pumpAndSettle();

      // The order of the buttons changes no answer.
      final tanks = c.session!.valueOf(diveTanksField);
      expect(tanks.map((t) => (t.id, t.gasMix.o2, t.role)), [
        ('b', 22.0, TankRole.sidemountLeft),
        ('a', 22.0, TankRole.sidemountRight),
      ]);
    });

    testWidgets('choosing Cylinder 2 as the real gas copies its mix', (
      tester,
    ) async {
      final c = await pumpEditor(tester, hud);

      await tester.ensureVisible(find.byKey(pairKey));
      await tester.tap(find.byKey(pairKey));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('sidemount_real_gas')),
          matching: find.text(l.diveLog_edit_tankCard_title(2)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.diveLog_tank_sidemountApply));
      await tester.pumpAndSettle();

      final tanks = c.session!.valueOf(diveTanksField);
      expect(tanks.map((t) => t.gasMix.o2), [22.0, 22.0]);
    });

    // Review round 1: the sheet starts from the dive computer's setting,
    // read before it opens, not from whatever the provider held already.
    testWidgets('the sheet starts from the computer\'s setting', (
      tester,
    ) async {
      final c = await pumpEditor(
        tester,
        hud.copyWith(
          computerId: 'hud',
          tanks: [
            air.copyWith(computerId: 'hud', sourceTankIndex: 0),
            standIn.copyWith(computerId: 'hud', sourceTankIndex: 1),
          ],
        ),
        computer: DiveComputer(
          id: 'hud',
          name: 'G2 HUD',
          sidemountStandIn: true,
          standInRealSlot: 1,
          createdAt: t0,
          updatedAt: t0,
        ),
      );

      await tester.ensureVisible(find.byKey(pairKey));
      await tester.tap(find.byKey(pairKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.diveLog_tank_sidemountApply));
      await tester.pumpAndSettle();

      final tanks = c.session!.valueOf(diveTanksField);
      expect(tanks.map((t) => t.gasMix.o2), [22.0, 22.0]);
    });

    testWidgets('a real deco gas offers no action', (tester) async {
      await pumpEditor(tester, twoGas);

      expect(find.byKey(pairKey), findsNothing);
    });

    testWidgets('a pair already made offers no action', (tester) async {
      await pumpEditor(
        tester,
        oc.copyWith(
          tanks: [
            air.copyWith(role: TankRole.sidemountLeft),
            standIn.copyWith(
              gasMix: const GasMix(o2: 21),
              role: TankRole.sidemountRight,
            ),
          ],
        ),
      );

      expect(find.byKey(pairKey), findsNothing);
    });
  });
}

class _NoWriter implements DiverGasSwitchWriter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
