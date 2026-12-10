import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The tank editor's regulator suggestion switch (issue #5569) is a
/// per-diver setting: it must survive a real write and read through SQLite.
void main() {
  group('DiverSettingsRepository regulator suggestion switch', () {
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

    test('defaults to on', () async {
      await repository.createSettingsForDiver('d1');
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.suggestRegulatorFromLastDive, isTrue);
    });

    test('round-trips off, then on', () async {
      await repository.createSettingsForDiver('d1');

      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings().copyWith(suggestRegulatorFromLastDive: false),
      );
      var loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.suggestRegulatorFromLastDive, isFalse);

      await repository.updateSettingsForDiver('d1', const AppSettings());
      loaded = (await repository.getSettingsForDiver('d1'))!;
      expect(loaded.suggestRegulatorFromLastDive, isTrue);
    });

    test('a new diver created from off settings keeps it off', () async {
      await repository.createSettingsForDiver(
        'd1',
        settings: const AppSettings(suggestRegulatorFromLastDive: false),
      );
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.suggestRegulatorFromLastDive, isFalse);
    });
  });
}
