import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The seamarks and NOAA chart switches (issue #5356) are per-diver settings:
/// they must survive a real write and read through SQLite.
void main() {
  group('DiverSettingsRepository map overlay switches', () {
    late DiverSettingsRepository repository;

    setUp(() async {
      final db = await setUpTestDatabase();
      repository = DiverSettingsRepository();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd1',
              name: 'Test Diver',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test('both default to off', () async {
      expect(const AppSettings().mapSeamarks, isFalse);
      expect(const AppSettings().mapNoaaCharts, isFalse);
      await repository.createSettingsForDiver('d1');
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.mapSeamarks, isFalse);
      expect(loaded.mapNoaaCharts, isFalse);
    });

    test('each round-trips on, then off, on its own', () async {
      await repository.createSettingsForDiver('d1');

      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings().copyWith(mapSeamarks: true),
      );
      var loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.mapSeamarks, isTrue);
      expect(loaded.mapNoaaCharts, isFalse);

      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings().copyWith(mapNoaaCharts: true),
      );
      loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.mapSeamarks, isFalse);
      expect(loaded.mapNoaaCharts, isTrue);
    });
  });
}
