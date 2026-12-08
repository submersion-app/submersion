import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_scrubber_entry.dart';

import '../../../../helpers/test_database.dart';

/// The dive list's scrubber classes a dive by its breathing gas, never by a
/// suit inflation bottle (issue #4243).
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 6).millisecondsSinceEpoch;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Future<void> dive(String id, {String mode = 'oc'}) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveMode: Value(mode),
          diveDateTime: Value(now),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

  Future<void> tank(String id, String diveId, String role, double o2) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: Value(diveId),
          tankRole: Value(role),
          o2Percent: Value(o2),
          hePercent: const Value(0.0),
        ),
      );

  test('a dive with only a suit bottle has no gas class', () async {
    await dive('only');
    await tank('only-suit', 'only', 'suitInflation', 21);

    final entries = await DiveRepository().getDiveScrubberIndex();

    expect(entries.single.gas, isNull);
  });

  test('an oxygen-rich suit bottle does not make an air dive nitrox', () async {
    await dive('air');
    await tank('air-suit', 'air', 'suitInflation', 40);
    await tank('air-back', 'air', 'backGas', 21);

    final entries = await DiveRepository().getDiveScrubberIndex();

    expect(entries.single.gas, DiveScrubberGas.air);
  });

  // The scrubber names a dive by its bottom gas, as Insights and the `gas`
  // query field do (issue #5510).
  test('an EAN50 deco bottle does not make an air dive nitrox', () async {
    await dive('deco');
    await tank('deco-back', 'deco', 'backGas', 21);
    await tank('deco-50', 'deco', 'deco', 50);

    final entries = await DiveRepository().getDiveScrubberIndex();

    expect(entries.single.gas, DiveScrubberGas.air);
  });

  test('an air-diluent CCR dive with its oxygen is air', () async {
    await dive('ccr', mode: 'ccr');
    await tank('ccr-dil', 'ccr', 'backGas', 21);
    await tank('ccr-o2', 'ccr', 'backGas', 100);

    final entries = await DiveRepository().getDiveScrubberIndex();

    expect(entries.single.gas, DiveScrubberGas.air);
  });
}
