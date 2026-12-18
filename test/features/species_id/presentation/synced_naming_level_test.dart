import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/domain/entities/naming_level.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../helpers/test_database.dart';

/// The marine life naming level is per-diver and synced since v456 (issue
/// #5844). As a per-device pref it let two synced devices suggest, and count
/// to review, different species: 118 on one and 315 on the other.
void main() {
  late AppDatabase db;

  Future<void> insertDiver(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: id,
            name: 'Diver $id',
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  Future<ProviderContainer> containerWith(
    Map<String, Object> prefsSeed, {
    String? diverId = 'd1',
    String? storedLevel,
    bool awaitLoad = true,
    List<Override> extra = const [],
  }) async {
    SharedPreferences.setMockInitialValues({
      currentDiverIdKey: ?diverId,
      ...prefsSeed,
    });
    final prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    if (diverId != null) {
      await insertDiver(diverId);
      await DiverSettingsRepository().createSettingsForDiver(diverId);
      if (storedLevel != null) {
        await db.customStatement(
          'UPDATE diver_settings SET marine_life_naming_level = ?',
          [storedLevel],
        );
      }
    }
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        namingLevelNotifierProvider.overrideWith(syncedNamingLevel),
        ...extra,
      ],
    );
    addTearDown(container.dispose);
    if (awaitLoad) {
      await container.read(settingsProvider.notifier).settingsLoaded;
    }
    return container;
  }

  Future<String?> storedLevel(String diverId) async =>
      (await (db.select(
            db.diverSettings,
          )..where((t) => t.diverId.equals(diverId))).getSingle())
          .marineLifeNamingLevel;

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  group('adopting the per-device pref', () {
    test('an unset row adopts a level this device chose', () async {
      final container = await containerWith({
        SettingsKeys.marineLifeNamingLevel: 'surer',
      });

      expect(container.read(settingsProvider).marineLifeNamingLevel, 'surer');
      expect(await storedLevel('d1'), 'surer');
      expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
      expect(container.read(namingLevelNotifierProvider.notifier).picked, true);
    });

    test('the default level is not adopted', () async {
      // Adopting it would stamp the row's clock, and this device's default
      // could then overwrite a level chosen on a device that upgraded first.
      final container = await containerWith({
        SettingsKeys.marineLifeNamingLevel: NamingLevel.byDefault.id,
      });

      expect(container.read(settingsProvider).marineLifeNamingLevel, isNull);
      expect(await storedLevel('d1'), isNull);
      expect(
        container.read(namingLevelNotifierProvider),
        NamingLevel.byDefault,
      );
      expect(
        container.read(namingLevelNotifierProvider.notifier).picked,
        isFalse,
      );
    });

    test(
      'a level the row already holds wins over this device\'s pref',
      () async {
        // Chosen on another device and synced here before this one upgraded.
        final container = await containerWith({
          SettingsKeys.marineLifeNamingLevel: 'balanced',
        }, storedLevel: 'surer');

        expect(await storedLevel('d1'), 'surer');
        expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
      },
    );
  });

  group('the naming level reads and writes the diver\'s settings', () {
    test('a level synced from another device is the one in force', () async {
      final container = await containerWith({}, storedLevel: 'balanced');

      expect(container.read(namingLevelNotifierProvider), NamingLevel.balanced);
      expect(container.read(namingLevelNotifierProvider.notifier).picked, true);
    });

    test('choosing a level stores it in the diver\'s row', () async {
      final container = await containerWith({});
      expect(
        container.read(namingLevelNotifierProvider),
        NamingLevel.byDefault,
      );
      expect(
        container.read(namingLevelNotifierProvider.notifier).picked,
        isFalse,
      );

      await container
          .read(namingLevelNotifierProvider.notifier)
          .setLevel(NamingLevel.surer);

      expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
      expect(container.read(namingLevelNotifierProvider.notifier).picked, true);
      expect(container.read(settingsProvider).marineLifeNamingLevel, 'surer');
      expect(await storedLevel('d1'), 'surer');
    });

    test('choosing the default level stores it as a choice', () async {
      final container = await containerWith({}, storedLevel: 'surer');

      await container
          .read(namingLevelNotifierProvider.notifier)
          .setLevel(NamingLevel.eager);

      expect(await storedLevel('d1'), 'eager');
      expect(container.read(namingLevelNotifierProvider.notifier).picked, true);
    });

    test('an id this version does not know reads as Surer', () async {
      final container = await containerWith({}, storedLevel: 'newer-level');

      expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
      expect(container.read(namingLevelNotifierProvider.notifier).picked, true);
    });

    test('with no diver the pref is the store', () async {
      final container = await containerWith({}, diverId: null);

      await container
          .read(namingLevelNotifierProvider.notifier)
          .setLevel(NamingLevel.balanced);

      expect(container.read(namingLevelNotifierProvider), NamingLevel.balanced);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SettingsKeys.marineLifeNamingLevel), 'balanced');
    });

    test('loaded completes once the diver\'s settings have loaded', () async {
      final container = await containerWith({}, storedLevel: 'surer');

      await container.read(namingLevelNotifierProvider.notifier).loaded;

      expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
    });
  });

  test('a write that decides by the level waits for the diver\'s settings, '
      'not the startup default', () async {
    // Surer reads the stored flags and needs no pack; the default, Eager,
    // reads the pack. A reconcile at startup must decide at Surer here.
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    var packReads = 0;
    final container = await containerWith(
      {},
      storedLevel: 'surer',
      awaitLoad: false,
      extra: [
        installedSpeciesPackProvider.overrideWith((ref) async {
          packReads++;
          return null;
        }),
      ],
    );

    final level = await awaitLevelInForce(container);

    expect(level, isNull);
    expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
    expect(packReads, 0);
  });

  test('a settings load slower than the pack wait still decides at the '
      'diver\'s level', () async {
    // The pack wait bounds a pack read; it must not cut the settings wait
    // short and fall back to the startup default.
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    var packReads = 0;
    final container = await containerWith(
      {},
      storedLevel: 'surer',
      awaitLoad: false,
      extra: [
        diverSettingsRepositoryProvider.overrideWithValue(
          _SlowLoadRepository(),
        ),
        installedSpeciesPackProvider.overrideWith((ref) async {
          packReads++;
          return null;
        }),
      ],
    );

    final level = await awaitLevelInForce(
      container,
      wait: const Duration(milliseconds: 10),
    );

    expect(level, isNull);
    expect(container.read(namingLevelNotifierProvider), NamingLevel.surer);
    expect(packReads, 0);
  });

  test('a settings load that fails leaves the level unknown, so a reconcile '
      'writes nothing', () async {
    // The failed load leaves the default in place of the diver's level.
    // Deciding by it would accept at a level the diver may not have chosen,
    // so the failure reaches the reconcile, which skips its write.
    final container = await containerWith(
      {},
      storedLevel: 'surer',
      awaitLoad: false,
      extra: [
        diverSettingsRepositoryProvider.overrideWithValue(
          _FailingLoadRepository(),
        ),
      ],
    );

    await expectLater(awaitLevelInForce(container), throwsStateError);
  });

  test(
    'a settings load that fails leaves no error nobody listens to',
    () async {
      // The provider rebuilds with the settings; asking for the load's future
      // on every build would leave each failed one unheard, and the zone
      // would report it (the test would fail on it).
      final container = await containerWith(
        {},
        awaitLoad: false,
        extra: [
          diverSettingsRepositoryProvider.overrideWithValue(
            _FailingLoadRepository(),
          ),
        ],
      );

      expect(
        container.read(namingLevelNotifierProvider),
        NamingLevel.byDefault,
      );
      await expectLater(
        container.read(settingsProvider.notifier).settingsLoaded,
        throwsStateError,
      );
      await pumpEventQueue();

      expect(
        container.read(namingLevelNotifierProvider),
        NamingLevel.byDefault,
      );
    },
  );

  test('an unstored level has nothing to wait for', () async {
    final notifier = NamingLevelNotifier.unstored(
      NamingLevel.balanced,
      picked: true,
    );
    addTearDown(notifier.dispose);

    await notifier.loaded;
    await notifier.setLevel(NamingLevel.surer);

    expect(notifier.state, NamingLevel.surer);
    expect(notifier.picked, isTrue);
  });
}

/// A diver settings read that fails, as a corrupt row or a closed database
/// would.
class _FailingLoadRepository extends DiverSettingsRepository {
  @override
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async => throw StateError('settings read failed');
}

/// A diver settings read that takes longer than the pack wait, as a large
/// logbook on a slow device might.
class _SlowLoadRepository extends DiverSettingsRepository {
  @override
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return super.getOrCreateSettingsForDiver(
      diverId,
      defaultSettings: defaultSettings,
    );
  }
}
