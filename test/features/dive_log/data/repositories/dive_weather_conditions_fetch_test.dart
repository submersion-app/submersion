import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5578: a forecast's WMO code fills fog and thunderstorm. A fill
/// adds them only beside a code it writes; a replace swaps the conditions
/// the old code implied for the ones the new code implies, and leaves a
/// diver's own picks alone.
void main() {
  late DiveRepository repository;
  late AppDatabase db;
  final fetchedAt = DateTime.utc(2024, 5, 1, 12);
  final entry = DateTime.utc(2024, 5, 1, 9);
  final fetchedFor = (siteId: null, entryTime: entry);

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDive({
    String? conditions,
    int? weatherCode,
    String? cloudCover,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: entry.millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
            weatherConditions: Value(conditions),
            weatherCode: Value(weatherCode),
            cloudCover: Value(cloudCover),
          ),
        );
  }

  Future<String?> storedConditions() async => (await (db.select(
    db.dives,
  )..where((t) => t.id.equals('d1'))).getSingle()).weatherConditions;

  Future<bool> fill({int? weatherCode, CloudCover? cloudCover}) =>
      repository.fillDiveConditions(
        'd1',
        weatherCode: weatherCode,
        cloudCover: cloudCover,
        source: WeatherSource.openMeteo,
        fetchedAt: fetchedAt,
      );

  Future<bool> replace({int? weatherCode, required ReplacedWeather was}) =>
      repository.replaceDiveConditions(
        'd1',
        fetchedFor: fetchedFor,
        replacing: was,
        weatherCode: weatherCode,
        cloudCover: CloudCover.overcast,
        source: WeatherSource.openMeteo,
        fetchedAt: fetchedAt,
      );

  ReplacedWeather was({int? weatherCode, String? conditions}) => (
    windSpeed: null,
    windDirection: null,
    cloudCover: null,
    precipitation: null,
    humidity: null,
    weatherCode: weatherCode,
    weatherConditions: conditions,
  );

  group('fill', () {
    test('fill adds fog with code 45, beside the diver\'s own', () async {
      await insertDive(conditions: '["storm"]');
      expect(await fill(weatherCode: 45), isTrue);
      expect(await storedConditions(), '["fog","storm"]');
    });

    test('fill adds nothing when the code column was already set', () async {
      await insertDive(weatherCode: 3);
      expect(await fill(weatherCode: 95, cloudCover: CloudCover.clear), isTrue);
      expect(await storedConditions(), isNull);
    });

    test('fill adds nothing when the diver set the sky', () async {
      // A hand-set sky dropped the code, so the fill writes one; the
      // diver's sky still decides, so no forecast condition joins it.
      await insertDive(cloudCover: 'clear');
      expect(await fill(weatherCode: 45), isTrue);
      expect(await storedConditions(), isNull);
    });

    test('fill with only a condition to add reports unchanged', () async {
      await insertDive(weatherCode: 45, cloudCover: 'overcast');
      expect(
        await fill(weatherCode: 45, cloudCover: CloudCover.clear),
        isFalse,
      );
      expect(await storedConditions(), isNull);
    });
  });

  group('replace', () {
    test('replace swaps fog for thunderstorm', () async {
      await insertDive(weatherCode: 45, conditions: '["fog","haze"]');
      expect(
        await replace(
          weatherCode: 95,
          was: was(weatherCode: 45, conditions: '["fog","haze"]'),
        ),
        isTrue,
      );
      expect(await storedConditions(), '["haze","thunderstorm"]');
    });

    test('replace keeps hand-set conditions when no code is stored', () async {
      await insertDive(conditions: '["fog"]');
      expect(
        await replace(weatherCode: 3, was: was(conditions: '["fog"]')),
        isTrue,
      );
      expect(await storedConditions(), '["fog"]');
    });

    test(
      'replace clears what the old code implied when the new says nothing',
      () async {
        await insertDive(weatherCode: 95, conditions: '["thunderstorm"]');
        expect(
          await replace(
            weatherCode: 1,
            was: was(weatherCode: 95, conditions: '["thunderstorm"]'),
          ),
          isTrue,
        );
        expect(await storedConditions(), isNull);
      },
    );

    test('replace accepts conditions stored out of order', () async {
      // A peer or hand edit stored the set out of enum order; the snapshot
      // the dive page took is canonical, and the two must still match.
      await insertDive(conditions: '["storm","fog"]');
      expect(
        await replace(weatherCode: 3, was: was(conditions: '["fog","storm"]')),
        isTrue,
      );
      expect(await storedConditions(), '["fog","storm"]');
    });

    test('replace is refused when conditions changed meanwhile', () async {
      await insertDive(conditions: '["storm"]');
      expect(await replace(weatherCode: 45, was: was()), isFalse);
      expect(await storedConditions(), '["storm"]');
    });
  });
}
