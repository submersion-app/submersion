import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

import '../../../../helpers/test_database.dart';

/// The import summary's live count (#5336): the provider decodes its key
/// back into the import's dive ids and counts the fillable ones.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = await setUpTestDatabase();
    final service = BulkConditionsService(
      diveRepository: DiveRepository(),
      weatherService: WeatherService(
        client: MockClient((_) async => http.Response('{}', 500)),
      ),
    );
    container = ProviderContainer(
      overrides: [bulkConditionsServiceProvider.overrideWithValue(service)],
    );
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  Future<void> insertDive(String id, {bool located = true}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: now,
            createdAt: now,
            updatedAt: now,
            entryLatitude: Value(located ? 12.5 : null),
            entryLongitude: Value(located ? -68.25 : null),
          ),
        );
  }

  Future<int> countFor(List<String> ids) {
    final provider = importedDivesMissingConditionsCountProvider(
      importedDivesFindingsKey(ids),
    );
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    return container.read(provider.future);
  }

  test('an empty import counts nothing', () async {
    await insertDive('d1');

    expect(await countFor(const []), 0);
  });

  test('counts the located imported dives only', () async {
    await insertDive('d1');
    await insertDive('d2', located: false);
    await insertDive('other');

    expect(await countFor(const ['d2', 'd1']), 1);
  });
}
