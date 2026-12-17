import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The settings `reparseServiceProvider` hands a re-parse for each dive: the
/// settings of the diver who owns the dive, each read the way a download
/// reads it for the diver it imports for.
void main() {
  late SharedPreferences prefs;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  /// Every value the owner settings carry, the lazy loaders called while the
  /// probe's ref is live.
  Future<
    ({
      bool trim,
      bool omit,
      String? defaultPreset,
      String? cleanupPreset,
      bool matcherLoads,
    })
  >
  load(AppSettings active, {String? diverId}) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier(active)),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    final probe = FutureProvider((ref) async {
      final settings = await loadReparseOwnerSettings(ref, diverId);
      return (
        trim: settings.trimTankPressureAtSurfacing,
        omit: settings.omitUnusedOcGases,
        defaultPreset: (await settings.defaultTankPresetLoader!())?.name,
        cleanupPreset: (await settings.cleanupTankPresetLoader!())?.name,
        matcherLoads: await settings.transmitterMatcherLoader!().then(
          (_) => true,
        ),
      );
    });
    return container.read(probe.future);
  }

  test('carries the active diver\'s settings for a dive of theirs', () async {
    final loaded = await load(
      const AppSettings(
        trimTankPressureAtSurfacing: false,
        omitUnusedOcGases: true,
        applyDefaultTankToImports: false,
        defaultTankPreset: 'al80',
      ),
    );

    expect(loaded.trim, isFalse);
    expect(loaded.omit, isTrue);
    // The added-cylinder default follows the import opt-in; the cleanup
    // preset does not, as for a download.
    expect(loaded.defaultPreset, isNull);
    expect(loaded.cleanupPreset, 'al80');
    expect(loaded.matcherLoads, isTrue);
  });

  test('carries another diver\'s saved settings, not the active '
      'diver\'s', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'mitchell',
            name: 'mitchell',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await DiverSettingsRepository().createSettingsForDiver(
      'mitchell',
      settings: const AppSettings(
        trimTankPressureAtSurfacing: true,
        omitUnusedOcGases: false,
        applyDefaultTankToImports: true,
        defaultTankPreset: 'al80',
      ),
    );

    final loaded = await load(
      const AppSettings(
        trimTankPressureAtSurfacing: false,
        omitUnusedOcGases: true,
      ),
      diverId: 'mitchell',
    );

    expect(loaded.trim, isTrue);
    expect(loaded.omit, isFalse);
    expect(loaded.defaultPreset, 'al80');
  });
}
