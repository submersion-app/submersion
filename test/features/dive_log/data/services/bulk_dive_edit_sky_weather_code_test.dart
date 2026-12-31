import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

/// A bulk edit that changes a dive's sky (cloud cover, precipitation or
/// weather conditions) drops that dive's forecast weather code, as the dive
/// editor does (issue #5683): the dive page names the sky from the code
/// before the diver's own values, and a refetch reads Fog and Thunderstorm
/// back from it. A dive whose sky the edit leaves as it was keeps its code.
void main() {
  late AppDatabase db;
  late BulkDiveEditService service;

  setUp(() async {
    db = await setUpTestDatabase();
    service = BulkDiveEditService(
      DiveRepository(),
      BuddyRepository(),
      SpeciesRepository(),
    );
  });
  tearDown(() async => tearDownTestDatabase());

  Future<void> insertDive(
    String id, {
    String? cloudCover,
    String? precipitation,
    String? weatherConditions,
    int? weatherCode = 45,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            cloudCover: Value(cloudCover),
            precipitation: Value(precipitation),
            weatherConditions: Value(weatherConditions),
            weatherCode: Value(weatherCode),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<int?> codeOf(String id) async => (await (db.select(
    db.dives,
  )..where((t) => t.id.equals(id))).getSingle()).weatherCode;

  test('conditions set to none clear the code of a foggy dive', () async {
    await insertDive('fog', weatherConditions: '["fog"]');
    await service.apply(
      const BulkEditRequest(
        diveIds: ['fog'],
        scalars: DivesCompanion(weatherConditions: Value(null)),
        ops: [],
      ),
    );
    expect(await codeOf('fog'), isNull);
  });

  test('only the dives whose sky changes lose their code', () async {
    await insertDive('cloudy', cloudCover: 'overcast');
    await insertDive('clear', cloudCover: 'clear');
    await service.apply(
      const BulkEditRequest(
        diveIds: ['cloudy', 'clear'],
        scalars: DivesCompanion(cloudCover: Value('clear')),
        ops: [],
      ),
    );
    expect(await codeOf('cloudy'), isNull);
    expect(await codeOf('clear'), 45);
  });

  test('a precipitation change clears the code', () async {
    await insertDive('wet', precipitation: 'rain');
    await service.apply(
      const BulkEditRequest(
        diveIds: ['wet'],
        scalars: DivesCompanion(precipitation: Value('drizzle')),
        ops: [],
      ),
    );
    expect(await codeOf('wet'), isNull);
  });

  test('an edit that leaves the sky alone keeps the code', () async {
    await insertDive('d1', cloudCover: 'overcast');
    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        scalars: DivesCompanion(humidity: Value(80)),
        ops: [],
      ),
    );
    expect(await codeOf('d1'), 45);
  });

  test('a write that names the code itself keeps the code it names', () async {
    await insertDive('d1', cloudCover: 'overcast');
    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        scalars: DivesCompanion(
          cloudCover: Value('clear'),
          weatherCode: Value(1),
        ),
        ops: [],
      ),
    );
    expect(await codeOf('d1'), 1);
  });

  test('undo puts the cleared code back', () async {
    await insertDive('fog', weatherConditions: '["fog"]');
    final snapshot = await service.apply(
      const BulkEditRequest(
        diveIds: ['fog'],
        scalars: DivesCompanion(weatherConditions: Value(null)),
        ops: [],
      ),
    );
    expect(await codeOf('fog'), isNull);
    await service.undo(snapshot);
    expect(await codeOf('fog'), 45);
  });
}
