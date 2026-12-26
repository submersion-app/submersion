import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    show
        AppDatabase,
        DiveSitesCompanion,
        DiveTanksCompanion,
        DiversCompanion,
        DivesCompanion,
        EquipmentCompanion;
import 'package:submersion/core/providers/provider.dart' show ProviderContainer;
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_repository.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/test_database.dart';

/// What the dives say about a fill card (issue #6093).
void main() {
  late AppDatabase db;
  final repository = FillCardRepository();

  Future<void> dive(
    String id, {
    String diver = 'ann',
    int day = 1,
    int? number,
    String? site,
    bool planned = false,
    bool draft = false,
    List<(String card, int fills)> tanks = const [],
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diverId: Value(diver),
            diveNumber: Value(number),
            siteId: Value(site),
            diveDateTime: DateTime.utc(
              2026,
              12,
              day,
              10,
            ).millisecondsSinceEpoch,
            isPlanned: Value(planned),
            isDraft: Value(draft),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    for (final (i, (card, fills)) in tanks.indexed) {
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: '$id-$i',
              diveId: id,
            ).copyWith(fillCardId: Value(card), fillCardFills: Value(fills)),
          );
    }
  }

  setUp(() async {
    db = await setUpTestDatabase();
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
    final gear = EquipmentRepository();
    await gear.createEquipment(fillCard(diverId: 'ann', price: 80));
    await gear.createEquipment(fillCard(id: 'c2', diverId: 'ann'));
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'reg',
            name: 'Reg',
            type: 'regulator',
            diverId: const Value('ann'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 's1',
            name: 'Vobster Quay',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  test('fills are counted per card over every logged dive', () async {
    await dive('d1', tanks: [('c1', 2)]);
    await dive('d2', diver: 'bob', tanks: [('c1', 1)]);
    await dive('plan', planned: true, tanks: [('c1', 1)]);
    await dive('draft', draft: true, tanks: [('c1', 1)]);

    expect(await repository.fillsUsedByCard(), {'c1': 3});
  });

  test('a card lists the viewer\'s dives, newest first', () async {
    await dive('old', day: 1, number: 7, tanks: [('c1', 1)]);
    await dive(
      'new',
      day: 14,
      number: 8,
      site: 's1',
      tanks: [('c1', 2), ('c1', 1), ('c2', 1)],
    );
    await dive('bobs', diver: 'bob', day: 20, tanks: [('c1', 2)]);
    await dive('plan', day: 21, planned: true, tanks: [('c1', 1)]);

    final result = await repository.divesOnCard('c1', viewerDiverId: 'ann');

    expect(result.dives, [
      FillCardDive(
        diveId: 'new',
        diveNumber: 8,
        date: DateTime.utc(2026, 12, 14, 10),
        siteName: 'Vobster Quay',
        fills: 3,
      ),
      FillCardDive(
        diveId: 'old',
        diveNumber: 7,
        date: DateTime.utc(2026, 12, 1, 10),
        siteName: null,
        fills: 1,
      ),
    ]);
    expect(result.otherProfileFills, 2);
  });

  test('the providers follow a new link and hold fill cards only', () async {
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'ann'),
      ],
    );
    addTearDown(container.dispose);
    container.listen(fillCardUsagesProvider, (_, _) {});

    expect([
      for (final c in await container.read(fillCardsProvider.future)) c.id,
    ], unorderedEquals(['c1', 'c2']));
    final before = await container.read(fillCardUsagesProvider.future);
    expect(before['c1']!.left, 8);

    await dive('d1', tanks: [('c1', 3)]);
    await pumpEventQueue();

    final after = await container.read(fillCardUsagesProvider.future);
    expect(after['c1']!.left, 5);
    expect(after['c2']!.left, 8);
    final byId = await container.read(fillCardProvider('c1').future);
    expect(byId!.card.name, 'Nitrox card');
    expect(byId.usage.pricePerFill, 10);
    expect(await container.read(fillCardProvider('reg').future), isNull);
    expect(await container.read(fillCardProvider('gone').future), isNull);
  });
}
