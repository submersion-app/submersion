import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/providers/overlay_export_choices_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Export with overlays sheet remembers its choices (issue #5143).
void main() {
  Future<SharedPreferences> prefsWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  test(
    'starts with every layer on, medium, original, face top-right',
    () async {
      final notifier = OverlayExportChoicesNotifier(await prefsWith({}));
      expect(notifier.state, const OverlayExportChoices());
      expect(notifier.state.face && notifier.state.profile, isTrue);
      expect(notifier.state.species, isTrue);
      expect(notifier.state.size, OverlaySize.medium);
      expect(notifier.state.resolution, ExportResolution.original);
      expect(notifier.state.faceFraction, const Offset(1, 0));
      expect(notifier.state.profileFraction, const Offset(1, 1));
    },
  );

  test('every choice is stored and read back', () async {
    final prefs = await prefsWith({});
    const choices = OverlayExportChoices(
      face: false,
      profile: true,
      species: false,
      size: OverlaySize.large,
      resolution: ExportResolution.p720,
      faceFraction: Offset(0.2, 0.3),
      profileFraction: Offset(0.4, 0.5),
    );
    await OverlayExportChoicesNotifier(prefs).set(choices);
    expect(OverlayExportChoicesNotifier(prefs).state, choices);
  });

  test('diver names start off and are remembered once turned on', () async {
    // Issue #5887: a buddy's name goes into an export only when chosen.
    final prefs = await prefsWith({});
    final notifier = OverlayExportChoicesNotifier(prefs);
    expect(notifier.state.divers, isFalse);
    await notifier.set(notifier.state.copyWith(divers: true));
    expect(prefs.getBool(SettingsKeys.overlayExportDivers), isTrue);
    expect(OverlayExportChoicesNotifier(prefs).state.divers, isTrue);
  });

  test('the face starts where the viewer parked it, the first time', () async {
    final notifier = OverlayExportChoicesNotifier(
      await prefsWith({
        SettingsKeys.perdixOverlayX: 0.1,
        SettingsKeys.perdixOverlayY: 0.9,
      }),
    );
    expect(notifier.state.faceFraction, const Offset(0.1, 0.9));
  });

  test('its own face position wins over the viewer\'s', () async {
    final notifier = OverlayExportChoicesNotifier(
      await prefsWith({
        SettingsKeys.perdixOverlayX: 0.1,
        SettingsKeys.perdixOverlayY: 0.9,
        SettingsKeys.overlayExportFaceX: 0.6,
        SettingsKeys.overlayExportFaceY: 0.7,
      }),
    );
    expect(notifier.state.faceFraction, const Offset(0.6, 0.7));
  });

  test('moving the export face never moves the viewer face', () async {
    final prefs = await prefsWith({
      SettingsKeys.perdixOverlayX: 0.1,
      SettingsKeys.perdixOverlayY: 0.9,
    });
    final notifier = OverlayExportChoicesNotifier(prefs);
    await notifier.set(
      notifier.state.copyWith(faceFraction: const Offset(0.5, 0.5)),
    );
    expect(prefs.getDouble(SettingsKeys.perdixOverlayX), 0.1);
    expect(prefs.getDouble(SettingsKeys.perdixOverlayY), 0.9);
  });

  test('a choice only shown is not stored until it is set', () async {
    final prefs = await prefsWith({});
    final notifier = OverlayExportChoicesNotifier(prefs);
    await notifier.set(
      notifier.state.copyWith(faceFraction: const Offset(0.3, 0.4)),
      persist: false,
    );
    expect(notifier.state.faceFraction, const Offset(0.3, 0.4));
    expect(prefs.getDouble(SettingsKeys.overlayExportFaceX), isNull);
    await notifier.set(notifier.state);
    expect(prefs.getDouble(SettingsKeys.overlayExportFaceX), 0.3);
  });
}
