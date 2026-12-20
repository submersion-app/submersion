import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

/// Air and water temperature set or cleared in bulk (#5888): a clear empties
/// every dive, undo gives each its own value back, and a water temperature,
/// which a dive computer writes, is marked as the diver's (#4909).
void main() {
  late AppDatabase db;
  late BulkDiveEditService service;

  setUp(() async {
    db = await setUpTestDatabase();
    final diveRepo = DiveRepository();
    service = BulkDiveEditService(
      diveRepo,
      BuddyRepository(),
      SpeciesRepository(),
    );
    for (final (id, air, water) in [('d1', 18.0, 24.0), ('d2', 22.0, 26.0)]) {
      await diveRepo.createDive(
        domain.Dive(
          id: id,
          dateTime: DateTime(2026, 1, 1),
          airTemp: air,
          waterTemp: water,
        ),
      );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, Dive>> rows() async => {
    for (final row in await db.select(db.dives).get()) row.id: row,
  };

  BulkEditRequest edit(DivesCompanion scalars) =>
      BulkEditRequest(diveIds: const ['d1', 'd2'], scalars: scalars);

  test('a bulk clear empties air temperature on every dive', () async {
    await service.apply(edit(const DivesCompanion(airTemp: Value(null))));
    final after = await rows();
    expect(after['d1']!.airTemp, isNull);
    expect(after['d2']!.airTemp, isNull);
    expect(after['d1']!.waterTemp, 24);
    expect(after['d2']!.waterTemp, 26);
  });

  test('undo gives each dive its own air temperature back', () async {
    final snapshot = await service.apply(
      edit(const DivesCompanion(airTemp: Value(null))),
    );
    await service.undo(snapshot);
    final after = await rows();
    expect(after['d1']!.airTemp, 18);
    expect(after['d2']!.airTemp, 22);
  });

  test('a bulk water temperature is marked hand-set', () async {
    final snapshot = await service.apply(
      edit(const DivesCompanion(waterTemp: Value(-2))),
    );
    var after = await rows();
    expect(after['d1']!.waterTemp, -2);
    expect(after['d1']!.handSetFields, '["waterTemp"]');
    expect(after['d2']!.handSetFields, '["waterTemp"]');

    await service.undo(snapshot);
    after = await rows();
    expect(after['d1']!.handSetFields, isNull);
    expect(after['d2']!.handSetFields, isNull);
  });

  test('a bulk water temperature clear is marked hand-set', () async {
    await service.apply(edit(const DivesCompanion(waterTemp: Value(null))));
    final after = await rows();
    expect(after['d1']!.waterTemp, isNull);
    expect(after['d1']!.handSetFields, '["waterTemp"]');
    expect(after['d2']!.handSetFields, '["waterTemp"]');
  });
}
