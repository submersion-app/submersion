import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A profile saved on a dive without a data source gets one from the data
/// repairs, which a healthy launch no longer runs by itself (issue #6053).
void main() {
  late AppDatabase db;
  late DiveRepository dives;

  const profile = [
    domain.DiveProfilePoint(timestamp: 0, depth: 0),
    domain.DiveProfilePoint(timestamp: 60, depth: 12),
    domain.DiveProfilePoint(timestamp: 120, depth: 0),
  ];

  domain.Dive dive({List<domain.DiveProfilePoint> profile = const []}) =>
      domain.Dive(
        id: 'd',
        dateTime: DateTime.utc(2026, 5, 1),
        profile: profile,
      );

  Future<bool> owed() async => (await OpenCheckStore.read(db)).repairsOwed;

  Future<List<String>> sources() async => [
    for (final row in await db.select(db.diveDataSources).get()) row.id,
  ];

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    await OpenCheckStore.setRepairsOwed(db, false);
  });
  tearDown(tearDownTestDatabase);

  test('a new dive with a profile leaves its source to the repairs', () async {
    await dives.createDive(dive(profile: profile));
    expect(await sources(), isEmpty);
    expect(await owed(), isTrue);

    await (await RepairDebt.begin(db)).settle();
    expect(await sources(), [legacyDataSourceId('d')]);
    expect(await owed(), isFalse);
  });

  test('a new dive without a profile owes nothing', () async {
    await dives.createDive(dive());
    expect(await owed(), isFalse);
  });

  test('a profile drawn on a dive without a source owes repairs', () async {
    await dives.createDive(dive());
    await dives.saveEditedProfile('d', profile);
    expect(await owed(), isTrue);
  });

  test('a profile edited on a dive with a source owes nothing', () async {
    await dives.createDive(dive(profile: profile));
    await (await RepairDebt.begin(db)).settle();

    await dives.saveEditedProfile('d', profile.take(2).toList());
    expect(await owed(), isFalse);
  });
}
