import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiveDerivedMetricsRowsCompanion;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/derived_metrics_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_summary_providers.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The Warmest dive record ranks by `dive_derived_metrics.in_water_temp_c`
/// (issue #5579), which the sweep fills in after launch and never through a
/// `dives` write. Every records provider must refresh on that table, or the
/// record stays on the old winner until an unrelated dive write.
void main() {
  late SharedPreferences prefs;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    final diver = await DiverRepository().createDiver(
      Diver(
        id: '',
        name: 'D',
        isDefault: true,
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      ),
    );
    await prefs.setString(currentDiverIdKey, diver.id);
    // The lake's stored temperature is its 29 C entry reading; the reef's
    // 30 C wins until the sweep says the lake dive was spent at 35 C.
    await DiveRepository().createDive(
      Dive(
        id: 'lake',
        diverId: diver.id,
        dateTime: DateTime(2026, 1, 10),
        maxDepth: 28,
        waterTemp: 29,
      ),
    );
    await DiveRepository().createDive(
      Dive(
        id: 'reef',
        diverId: diver.id,
        dateTime: DateTime(2026, 2, 10),
        maxDepth: 18,
        waterTemp: 30,
      ),
    );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<T?> settle<T>(
    ProviderContainer container,
    ProviderListenable<AsyncValue<T>> provider,
    bool Function(T) done,
  ) async {
    for (var i = 0; i < 200; i++) {
      final value = container.read(provider).value;
      if (value != null && done(value)) return value;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return container.read(provider).value;
  }

  Future<void> sweepLake() async {
    final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;
    await db
        .into(db.diveDerivedMetricsRows)
        .insert(
          DiveDerivedMetricsRowsCompanion(
            diveId: const Value('lake'),
            engineVersion: const Value(DerivedMetricsService.version),
            sourceUpdatedAt: Value(now),
            computedAt: Value(now),
            inWaterTempC: const Value(35),
          ),
        );
  }

  final records = <String, ProviderListenable<AsyncValue<DiveRecords>>>{
    'diveRecordsProvider': diveRecordsProvider,
    'diveListScopedRecordsProvider': diveListScopedRecordsProvider,
    'filteredDiveRecordsProvider': filteredDiveRecordsProvider,
  };

  for (final MapEntry(key: name, value: provider) in records.entries) {
    test('$name follows the in-water temperature the sweep stores', () async {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      expect(
        (await settle(
          container,
          provider,
          (r) => r.warmestDive != null,
        ))?.warmestDive?.diveId,
        'reef',
      );

      await sweepLake();

      final after = await settle(
        container,
        provider,
        (r) => r.warmestDive?.diveId == 'lake',
      );
      expect(after?.warmestDive?.diveId, 'lake');
      expect(after?.warmestDive?.waterTemp, 35);
    });
  }
}
