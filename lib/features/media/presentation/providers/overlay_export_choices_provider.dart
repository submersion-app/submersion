import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/settings/presentation/providers/serial_preference_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Export with overlays sheet's choices, remembered on this device
/// (issue #5143).
class OverlayExportChoicesNotifier extends StateNotifier<OverlayExportChoices>
    with SerialPreferenceWrites {
  OverlayExportChoicesNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(_read(prefs));

  /// The defaults, with nothing behind them; `rootProviderOverrides` gives
  /// it the stored choices.
  OverlayExportChoicesNotifier.unstored()
    : _prefs = null,
      super(const OverlayExportChoices());

  final SharedPreferences? _prefs;

  static OverlayExportChoices _read(SharedPreferences prefs) {
    const defaults = OverlayExportChoices();
    Offset? at(String x, String y) {
      final dx = prefs.getDouble(x);
      final dy = prefs.getDouble(y);
      return dx == null || dy == null ? null : Offset(dx, dy);
    }

    return OverlayExportChoices(
      face: prefs.getBool(SettingsKeys.overlayExportFace) ?? defaults.face,
      profile:
          prefs.getBool(SettingsKeys.overlayExportProfile) ?? defaults.profile,
      species:
          prefs.getBool(SettingsKeys.overlayExportSpecies) ?? defaults.species,
      divers:
          prefs.getBool(SettingsKeys.overlayExportDivers) ?? defaults.divers,
      size: OverlaySize.fromId(prefs.getString(SettingsKeys.overlayExportSize)),
      resolution: ExportResolution.fromId(
        prefs.getString(SettingsKeys.overlayExportResolution),
      ),
      // The export's own position; the first time, where the diver parked
      // the face in the viewer.
      faceFraction:
          at(
            SettingsKeys.overlayExportFaceX,
            SettingsKeys.overlayExportFaceY,
          ) ??
          at(SettingsKeys.perdixOverlayX, SettingsKeys.perdixOverlayY) ??
          defaults.faceFraction,
      profileFraction:
          at(
            SettingsKeys.overlayExportProfileX,
            SettingsKeys.overlayExportProfileY,
          ) ??
          defaults.profileFraction,
    );
  }

  /// Sets [choices]; [persist] false only shows them, for a drag that
  /// stores its place once it ends.
  Future<void> set(OverlayExportChoices choices, {bool persist = true}) {
    if (choices == state && !persist) return Future<void>.value();
    state = choices;
    final prefs = _prefs;
    if (prefs == null || !persist) return Future<void>.value();
    return writeInTurn(() async {
      final writes = await Future.wait([
        prefs.setBool(SettingsKeys.overlayExportFace, choices.face),
        prefs.setBool(SettingsKeys.overlayExportProfile, choices.profile),
        prefs.setBool(SettingsKeys.overlayExportSpecies, choices.species),
        prefs.setBool(SettingsKeys.overlayExportDivers, choices.divers),
        prefs.setString(SettingsKeys.overlayExportSize, choices.size.id),
        prefs.setString(
          SettingsKeys.overlayExportResolution,
          choices.resolution.id,
        ),
        prefs.setDouble(
          SettingsKeys.overlayExportFaceX,
          choices.faceFraction.dx,
        ),
        prefs.setDouble(
          SettingsKeys.overlayExportFaceY,
          choices.faceFraction.dy,
        ),
        prefs.setDouble(
          SettingsKeys.overlayExportProfileX,
          choices.profileFraction.dx,
        ),
        prefs.setDouble(
          SettingsKeys.overlayExportProfileY,
          choices.profileFraction.dy,
        ),
      ]);
      return writes.every((ok) => ok);
    });
  }
}

final overlayExportChoicesProvider =
    StateNotifierProvider<OverlayExportChoicesNotifier, OverlayExportChoices>(
      (ref) => OverlayExportChoicesNotifier.unstored(),
    );
