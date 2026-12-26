import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Undoing a combine or a consolidation puts the saved tank rows back. A sync
/// may have deleted the fill card one names since (issue #6093): the fill
/// goes, never the undo.
void main() {
  late AppDatabase db;
  late DiveRepository dives;

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    for (final id in ['gone', 'kept']) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'fillCard',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> seed(String id, DateTime entry, String cardId) =>
      dives.createDive(
        domain.Dive(
          id: id,
          dateTime: entry,
          entryTime: entry,
          runtime: const Duration(minutes: 30),
          maxDepth: 10,
          tanks: [
            domain.DiveTank(
              id: 'tank-$id',
              startPressure: 200,
              endPressure: 60,
              fillCardId: cardId,
              fillCardFills: 2,
            ),
          ],
          profile: const [
            domain.DiveProfilePoint(timestamp: 0, depth: 0),
            domain.DiveProfilePoint(timestamp: 900, depth: 10),
            domain.DiveProfilePoint(timestamp: 1800, depth: 0),
          ],
        ),
      );

  Future<void> deleteCard() =>
      (db.delete(db.equipment)..where((t) => t.id.equals('gone'))).go();

  Future<Map<String, (String?, int?)>> links() async => {
    for (final t in await db.select(db.diveTanks).get())
      t.id: (t.fillCardId, t.fillCardFills),
  };

  const restored = {'tank-a': (null, null), 'tank-b': ('kept', 2)};

  test('undoing a combine drops a card deleted since', () async {
    await seed('a', DateTime.utc(2026, 7, 1, 9), 'gone');
    await seed('b', DateTime.utc(2026, 7, 1, 11), 'kept');
    final service = DiveMergeService(dives);
    final outcome = await service.apply(['a', 'b']);
    await deleteCard();
    await service.undo(outcome.snapshot);
    expect(await links(), restored);
  });

  test('undoing a consolidation drops a card deleted since', () async {
    await seed('a', DateTime.utc(2026, 7, 1, 9), 'gone');
    await seed('b', DateTime.utc(2026, 7, 1, 9, 1), 'kept');
    final service = DiveConsolidationService(dives);
    final outcome = await service.apply(
      targetDiveId: 'a',
      secondaryDiveIds: ['b'],
    );
    await deleteCard();
    await service.undo(outcome.snapshot);
    expect(await links(), restored);
  });
}
