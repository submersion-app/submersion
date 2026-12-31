import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

void main() {
  test('the modeled buoyancy is on by default and copyWith carries it', () {
    const settings = AppSettings();
    expect(settings.showModeledBuoyancy, isTrue);
    expect(
      settings.copyWith(showModeledBuoyancy: false).showModeledBuoyancy,
      isFalse,
    );
  });

  group('DiverSettingsRepository modeled buoyancy persistence', () {
    late AppDatabase db;
    late DiverSettingsRepository repository;

    setUp(() async {
      db = await setUpTestDatabase();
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

    test('new settings start with the modeled buoyancy on', () async {
      await repository.createSettingsForDiver('d1');
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.showModeledBuoyancy, isTrue);
    });

    test('hiding it (#6320) round-trips', () async {
      await repository.createSettingsForDiver('d1');
      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings(showModeledBuoyancy: false),
      );
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.showModeledBuoyancy, isFalse);
    });
  });
}
