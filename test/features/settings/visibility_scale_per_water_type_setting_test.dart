import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_database.dart';

/// A visibility scale per water type (issue #5212): the fresh and brackish
/// scales are stored beside the salt one, and a null preset reads as "Same
/// as salt".
void main() {
  group('AppSettings.visibilityScales', () {
    test('fresh and brackish follow salt until set', () {
      const settings = AppSettings(
        visibilityScalePreset: VisibilityScalePreset.temperate,
      );
      expect(settings.visibilityScales.salt, VisibilityScale.temperate);
      expect(settings.visibilityScales.fresh, VisibilityScale.temperate);
      expect(settings.visibilityScales.brackish, VisibilityScale.temperate);
      expect(settings.visibilityScales.isUniform, isTrue);
    });

    test('a fresh preset gives fresh dives their own scale', () {
      const settings = AppSettings(
        visibilityScaleFreshPreset: VisibilityScalePreset.coldWater,
      );
      expect(
        settings.visibilityScales.forWaterType(WaterType.fresh),
        VisibilityScale.coldWater,
      );
      expect(
        settings.visibilityScales.forWaterType(null),
        VisibilityScale.tropical,
      );
    });

    test('a custom brackish scale reads its own thresholds', () {
      const settings = AppSettings(
        visibilityScaleBrackishPreset: VisibilityScalePreset.custom,
        visibilityScaleBrackishExcellentM: 14,
        visibilityScaleBrackishGoodM: 7,
        visibilityScaleBrackishModerateM: 3,
      );
      expect(
        settings.visibilityScales.brackish,
        const VisibilityScale(
          excellentAtOrAboveM: 14,
          goodAtOrAboveM: 7,
          moderateAtOrAboveM: 3,
        ),
      );
    });

    test('copyWith can put a preset back to Same as salt', () {
      const settings = AppSettings(
        visibilityScaleFreshPreset: VisibilityScalePreset.coldWater,
        visibilityScaleBrackishPreset: VisibilityScalePreset.temperate,
      );
      final cleared = settings.copyWith(
        clearVisibilityScaleFreshPreset: true,
        clearVisibilityScaleBrackishPreset: true,
      );
      expect(cleared.visibilityScaleFreshPreset, isNull);
      expect(cleared.visibilityScaleBrackishPreset, isNull);
    });
  });

  group('persistence and the notifier', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({currentDiverIdKey: 'd1'});
      final prefs = await SharedPreferences.getInstance();
      final db = await setUpTestDatabase();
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
      await DiverSettingsRepository().createSettingsForDiver('d1');
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      await container.read(settingsProvider.notifier).settingsLoaded;
    });

    tearDown(() {
      container.dispose();
      DatabaseService.instance.resetForTesting();
    });

    test('a new diver row has no fresh or brackish preset', () async {
      final stored = await DiverSettingsRepository().getSettingsForDiver('d1');
      expect(stored!.visibilityScaleFreshPreset, isNull);
      expect(stored.visibilityScaleBrackishPreset, isNull);
    });

    test('every fresh and brackish field round-trips', () async {
      await DiverSettingsRepository().updateSettingsForDiver(
        'd1',
        const AppSettings(
          visibilityScaleFreshPreset: VisibilityScalePreset.coldWater,
          visibilityScaleFreshExcellentM: 11,
          visibilityScaleFreshGoodM: 6.5,
          visibilityScaleFreshModerateM: 2,
          visibilityScaleBrackishExcellentM: 16,
          visibilityScaleBrackishGoodM: 8,
          visibilityScaleBrackishModerateM: 3,
        ),
      );
      final stored = await DiverSettingsRepository().getSettingsForDiver('d1');
      expect(
        stored!.visibilityScaleFreshPreset,
        VisibilityScalePreset.coldWater,
      );
      expect(stored.visibilityScaleFreshExcellentM, 11);
      expect(stored.visibilityScaleFreshGoodM, 6.5);
      expect(stored.visibilityScaleFreshModerateM, 2);
      expect(stored.visibilityScaleBrackishPreset, isNull);
      expect(stored.visibilityScaleBrackishExcellentM, 16);
      expect(stored.visibilityScaleBrackishGoodM, 8);
      expect(stored.visibilityScaleBrackishModerateM, 3);
    });

    test('setting a fresh preset leaves salt alone', () async {
      await container
          .read(settingsProvider.notifier)
          .setVisibilityScale(
            waterType: WaterType.fresh,
            preset: VisibilityScalePreset.coldWater,
          );
      final settings = container.read(settingsProvider);
      expect(
        settings.visibilityScaleFreshPreset,
        VisibilityScalePreset.coldWater,
      );
      expect(settings.visibilityScalePreset, VisibilityScalePreset.tropical);
      final stored = await DiverSettingsRepository().getSettingsForDiver('d1');
      expect(
        stored!.visibilityScaleFreshPreset,
        VisibilityScalePreset.coldWater,
      );
    });

    test('Same as salt clears the fresh preset and keeps its custom '
        'thresholds', () async {
      final notifier = container.read(settingsProvider.notifier);
      await notifier.setVisibilityScale(
        waterType: WaterType.fresh,
        preset: VisibilityScalePreset.custom,
        excellentM: 10,
        goodM: 5,
        moderateM: 2,
      );
      await notifier.setVisibilityScale(
        waterType: WaterType.fresh,
        preset: null,
      );
      final stored = await DiverSettingsRepository().getSettingsForDiver('d1');
      expect(stored!.visibilityScaleFreshPreset, isNull);
      expect(stored.visibilityScaleFreshExcellentM, 10);
      expect(stored.visibilityScaleFreshGoodM, 5);
      expect(stored.visibilityScaleFreshModerateM, 2);
    });

    test('brackish custom thresholds land on the brackish columns', () async {
      await container
          .read(settingsProvider.notifier)
          .setVisibilityScale(
            waterType: WaterType.brackish,
            preset: VisibilityScalePreset.custom,
            excellentM: 15,
            goodM: 8,
            moderateM: 3,
          );
      final s = container.read(settingsProvider);
      expect(s.visibilityScaleBrackishPreset, VisibilityScalePreset.custom);
      expect(s.visibilityScaleBrackishExcellentM, 15);
      expect(s.visibilityScaleExcellentM, isNull);
      expect(s.visibilityScaleFreshExcellentM, isNull);
    });

    test('salt cannot be set to Same as salt', () async {
      expect(
        () => container
            .read(settingsProvider.notifier)
            .setVisibilityScale(preset: null),
        throwsArgumentError,
      );
    });
  });
}
