import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show DiversCompanion;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/cylinder_configs/presentation/providers/cylinder_config_providers.dart';
import 'package:submersion/features/dive_log/data/services/diver_gas_switch_writer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_gas_switch_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tank_rules.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/tank_row.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/fill_cards.dart';
import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';

/// Fill cards on the dive page's Cylinders card (issue #6093).
void main() {
  final t0 = DateTime.utc(2026, 12, 14, 9);
  const ean32 = GasMix(o2: 32);
  Dive diveWith(List<DiveTank> tanks) =>
      Dive(id: 'dive', dateTime: t0, entryTime: t0, tanks: tanks);
  final suggestion = find.byKey(const Key('tank-fill-card-suggestion'));

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  /// [cards] with the fills used on stored dives. [elsewhere] are cards the
  /// diver cannot see, read by id.
  Future<RecordEditController<Dive>> pumpEditor(
    WidgetTester tester,
    Dive dive, {
    Map<EquipmentItem, int> cards = const {},
    List<EquipmentItem> elsewhere = const [],
    String? viewer,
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
          validatedCurrentDiverIdProvider.overrideWith((ref) async => viewer),
          fillCardsProvider.overrideWith((ref) async => [...cards.keys]),
          fillCardUsagesProvider.overrideWith(
            (ref) async => {
              for (final MapEntry(key: card, value: used) in cards.entries)
                card.id: FillCardUsage.of(card, usedOnDives: used),
            },
          ),
          for (final card in elsewhere)
            fillCardProvider(card.id).overrideWith(
              (ref) async =>
                  (card: card, usage: FillCardUsage.of(card, usedOnDives: 1)),
            ),
        ].cast(),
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

  List<(String?, int?)> links(RecordEditController<Dive> controller) => [
    for (final t in controller.session!.valueOf(diveTanksField))
      (t.fillCardId, t.fillCardFills),
  ];

  testWidgets('a stored cylinder is offered a card, one tap links it', (
    tester,
  ) async {
    final controller = await pumpEditor(
      tester,
      diveWith(const [DiveTank(id: 'a', gasMix: ean32)]),
      cards: {fillCard(): 3},
    );
    expect(find.text('Use Nitrox card? (5 of 8 left)'), findsOneWidget);
    expect(links(controller), [(null, null)]);

    await tester.tap(find.text('Use'));
    await tester.pumpAndSettle();
    expect(links(controller), [('c1', 1)]);
    expect(suggestion, findsNothing);
  });

  testWidgets('the last fill is offered to one cylinder at a time', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32),
        DiveTank(id: 'b', gasMix: ean32, order: 1),
      ]),
      cards: {fillCard(capacity: 1): 0},
    );
    expect(suggestion, findsNWidgets(2));
    await tester.tap(find.text('Use').first);
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
  });

  testWidgets('a cylinder made a hose hands the last fill to another', (
    tester,
  ) async {
    const a = DiveTank(
      id: 'a',
      gasMix: ean32,
      fillCardId: 'c1',
      fillCardFills: 1,
    );
    const b = DiveTank(id: 'b', gasMix: ean32, order: 1);
    final controller = await pumpEditor(
      tester,
      diveWith(const [a, b]),
      cards: {fillCard(capacity: 1): 1},
    );
    expect(suggestion, findsNothing);

    setTanks(controller.session!, [
      a.copyWith(role: TankRole.surfaceSupply),
      b,
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Use Nitrox card? (1 of 1 left)'), findsOneWidget);
  });

  testWidgets('a declined offer stays away for the sitting', (tester) async {
    final controller = await pumpEditor(
      tester,
      diveWith(const [DiveTank(id: 'a', gasMix: ean32)]),
      cards: {fillCard(): 0},
    );
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
    expect(links(controller), [(null, null)]);
    // Nothing on the dive changed.
    expect(controller.session!.isDirty, isFalse);
  });

  testWidgets('taking a card off does not offer it straight back', (
    tester,
  ) async {
    final controller = await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32, fillCardId: 'c1', fillCardFills: 1),
      ]),
      cards: {fillCard(): 1},
    );
    await tester.tap(find.textContaining('Fill card: Nitrox card'));
    await tester.pumpAndSettle();
    final picker = find.byKey(const Key('tank-fill-card-picker'));
    // This dive's own fill is counted once.
    expect(find.text('Nitrox card · 7 of 8 left'), findsOneWidget);
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    expect(links(controller), [(null, null)]);
    expect(suggestion, findsNothing);
  });

  testWidgets('a card no longer shared is still named', (tester) async {
    await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32, fillCardId: 'far', fillCardFills: 2),
      ]),
      elsewhere: [fillCard(id: 'far', name: 'Ann\'s card')],
    );
    expect(find.text('Fill card: Ann\'s card · 2 fills'), findsOneWidget);
  });

  testWidgets('a card no longer shared stays with the cylinder that has it', (
    tester,
  ) async {
    final controller = await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32, fillCardId: 'far', fillCardFills: 1),
        DiveTank(id: 'b', gasMix: ean32, order: 1),
      ]),
      cards: {fillCard(name: 'Own card', capacity: 1): 1},
      elsewhere: [fillCard(id: 'far', name: 'Ann\'s card')],
    );
    // The save would drop it on the second cylinder.
    expect(suggestion, findsNothing);
    for (final row in find.byType(TankRow).evaluate().toList().reversed) {
      await tester.tap(
        find
            .descendant(
              of: find.byWidget(row.widget),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }
    final picker = find.byKey(const Key('tank-fill-card-picker'));
    expect(picker, findsOneWidget);

    // Taken off by mistake, it can go back on: the fill was stored there.
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    expect(links(controller), [(null, null), (null, null)]);
    expect(picker, findsOneWidget);
    expect(suggestion, findsNothing);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Ann\'s card').last);
    await tester.pumpAndSettle();
    expect(links(controller), [('far', 1), (null, null)]);
  });

  testWidgets('the cards are those of the dive\'s own profile', (tester) async {
    final db = DatabaseService.instance.database;
    await tester.runAsync(() async {
      for (final id in ['ann', 'bob']) {
        await db
            .into(db.divers)
            .insert(
              DiversCompanion.insert(
                id: id,
                name: id,
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
      await EquipmentRepository().createEquipment(
        fillCard(id: 'bobs', name: 'Bob\'s card', diverId: 'bob'),
      );
    });
    // Ann is the active profile, with a card Bob cannot use.
    await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32),
      ]).copyWith(diverId: 'bob'),
      viewer: 'ann',
      cards: {fillCard(id: 'anns', name: 'Ann\'s card'): 0},
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Use Bob\'s card? (8 of 8 left)'), findsOneWidget);
    expect(find.textContaining('Ann\'s card'), findsNothing);
  });

  testWidgets('a planned dive has no fill cards', (tester) async {
    await pumpEditor(
      tester,
      diveWith(const [
        DiveTank(id: 'a', gasMix: ean32),
      ]).copyWith(isPlanned: true),
      cards: {fillCard(): 0},
    );
    expect(suggestion, findsNothing);
  });
}

class _NoWriter implements DiverGasSwitchWriter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
