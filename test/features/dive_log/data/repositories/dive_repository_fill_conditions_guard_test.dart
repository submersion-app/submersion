import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// A fill fetched for one place and time writes nothing once the dive was
/// saved again at another (#5427): the fetch is not waited for.
void main() {
  late DiveRepository repository;
  late AppDatabase db;
  final fetchedAt = DateTime.utc(2024, 5, 1, 12);
  final entry = DateTime.utc(2024, 5, 1, 9);

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: entry.millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
          ),
        );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<Dive> row() =>
      (db.select(db.dives)..where((t) => t.id.equals('d1'))).getSingle();

  Future<bool> fill({String? siteId, DateTime? at}) =>
      repository.fillDiveConditions(
        'd1',
        windSpeed: 5.5,
        source: WeatherSource.openMeteo,
        fetchedAt: fetchedAt,
        fetchedFor: (siteId: siteId, entryTime: at ?? entry),
      );

  test('a dive still where it was fetched for is filled', () async {
    expect(await fill(), isTrue);
    expect((await row()).windSpeed, 5.5);
  });

  test('a dive moved to another site meanwhile is not filled', () async {
    expect(await fill(siteId: 'site-b'), isFalse);
    final stored = await row();
    expect(stored.windSpeed, isNull);
    expect(stored.weatherSource, isNull);
  });

  test('a dive whose entry time changed meanwhile is not filled', () async {
    expect(await fill(at: entry.add(const Duration(hours: 1))), isFalse);
    expect((await row()).windSpeed, isNull);
  });

  test('a fill without a place to check fills as before', () async {
    final wrote = await repository.fillDiveConditions(
      'd1',
      windSpeed: 5.5,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );
    expect(wrote, isTrue);
  });
}
