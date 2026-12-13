import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_sky_weather_code.dart';

import '../../../../helpers/test_database.dart';

/// A bulk write of the sky clears the forecast weather code on each dive
/// whose sky it changes, as the dive editor does (issue #5683).
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  /// A stored dive with this sky and forecast code.
  Future<Dive> row({
    String? cloudCover,
    String? precipitation,
    String? weatherConditions,
    int? weatherCode = 45,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: 0,
            createdAt: 0,
            updatedAt: 0,
            cloudCover: Value(cloudCover),
            precipitation: Value(precipitation),
            weatherConditions: Value(weatherConditions),
            weatherCode: Value(weatherCode),
          ),
        );
    return db.select(db.dives).getSingle();
  }

  group('writesSky', () {
    test('is true for a cloud cover, precipitation or conditions write', () {
      expect(
        writesSky(const DivesCompanion(cloudCover: Value('clear'))),
        isTrue,
      );
      expect(
        writesSky(const DivesCompanion(precipitation: Value(null))),
        isTrue,
      );
      expect(
        writesSky(const DivesCompanion(weatherConditions: Value('["fog"]'))),
        isTrue,
      );
    });

    test('is false for a write of anything else', () {
      expect(writesSky(const DivesCompanion(humidity: Value(80))), isFalse);
      expect(writesSky(const DivesCompanion()), isFalse);
    });

    test('is false when the write names the weather code itself', () {
      expect(
        writesSky(
          const DivesCompanion(
            cloudCover: Value('clear'),
            weatherCode: Value(3),
          ),
        ),
        isFalse,
      );
    });
  });

  group('clearsWeatherCode', () {
    test('a cloud cover that changes clears the code', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(cloudCover: Value('overcast')),
          await row(cloudCover: 'clear'),
        ),
        isTrue,
      );
    });

    test('a precipitation set to none from rain clears the code', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(precipitation: Value(null)),
          await row(precipitation: 'rain'),
        ),
        isTrue,
      );
    });

    test('the value the dive already holds keeps the code', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(
            cloudCover: Value('clear'),
            precipitation: Value('rain'),
          ),
          await row(cloudCover: 'clear', precipitation: 'rain'),
        ),
        isFalse,
      );
    });

    test(
      'conditions compare as sets, so another order keeps the code',
      () async {
        expect(
          clearsWeatherCode(
            const DivesCompanion(weatherConditions: Value('["fog","storm"]')),
            await row(weatherConditions: '["storm", "fog"]'),
          ),
          isFalse,
        );
      },
    );

    test('no conditions stored as an empty list keeps the code', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(weatherConditions: Value(null)),
          await row(weatherConditions: '[]'),
        ),
        isFalse,
      );
    });

    test('conditions cleared from fog clear the code', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(weatherConditions: Value(null)),
          await row(weatherConditions: '["fog"]'),
        ),
        isTrue,
      );
    });

    test('a dive with no code has none to clear', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(cloudCover: Value('overcast')),
          await row(cloudCover: 'clear', weatherCode: null),
        ),
        isFalse,
      );
    });

    test('a write that names the code itself is left as written', () async {
      expect(
        clearsWeatherCode(
          const DivesCompanion(
            cloudCover: Value('overcast'),
            weatherCode: Value(3),
          ),
          await row(cloudCover: 'clear'),
        ),
        isFalse,
      );
    });
  });
}
