import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The Automatic trip photo setting (issue #6062) on the real notifier and
/// repository, and as another device's sync leaves it.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'me',
            name: 'me',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await prefs.setString(currentDiverIdKey, 'me');
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    await container.read(settingsProvider.notifier).initialLoad;
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  Future<bool> stored() async =>
      (await DiverSettingsRepository().getSettingsForDiver(
        'me',
      ))!.autoTripCover;

  test('on for a new diver', () async {
    expect(container.read(autoTripCoverProvider), isTrue);
    expect(await stored(), isTrue);
  });

  test('turned off, it is stored and read back off', () async {
    await container.read(settingsProvider.notifier).setAutoTripCover(false);
    expect(container.read(autoTripCoverProvider), isFalse);
    expect(await stored(), isFalse);
  });

  group('a settings row synced from a device without it', () {
    Future<Map<String, dynamic>> olderPayload() async {
      final row = await db.select(db.diverSettings).getSingle();
      final payload = await SyncDataSerializer().fetchRecord(
        'diverSettings',
        row.id,
      );
      return Map<String, dynamic>.from(payload!)..remove('autoTripCover');
    }

    test('keeps this device\'s off', () async {
      final payload = await olderPayload();
      await container.read(settingsProvider.notifier).setAutoTripCover(false);
      await SyncDataSerializer().upsertRecord('diverSettings', payload);
      expect(await stored(), isFalse);
    });

    test('reads on where the row is new', () async {
      final payload = await olderPayload();
      await db.delete(db.diverSettings).go();
      await SyncDataSerializer().upsertRecord('diverSettings', payload);
      expect(await stored(), isTrue);
    });
  });
}
