import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/visibility_scale_picker.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The line naming the visibility scale a dive reads on and where it comes
/// from (issue #5543): "Tropical scale (from trip)", "Tropical scale (from
/// Red Sea)" for a side trip, or the diver's own, "Cold water scale".
///
/// [ownPreset] is the diver's preset for the dive's water type, from
/// [diverVisibilityPreset].
String visibilityScaleLine(
  AppLocalizations l10n, {
  required TripScaleResolution? fromTrip,
  required VisibilityScalePreset ownPreset,
}) {
  if (fromTrip != null) {
    final name = visibilityPresetLabel(l10n, fromTrip.preset);
    return switch (fromTrip.source) {
      VisibilityScaleSource.parentTrip =>
        l10n.diveLog_visibility_scaleFromParentTrip(name, fromTrip.tripName),
      _ => l10n.diveLog_visibility_scaleFromTrip(name),
    };
  }
  return l10n.diveLog_visibility_scaleOwn(
    visibilityPresetLabel(l10n, ownPreset),
  );
}

/// The diver's applied preset per water type, as one value a widget can
/// select from the settings: a fresh or brackish scale that is "Same as
/// salt" names the salt preset.
typedef DiverVisibilityPresets = ({
  VisibilityScalePreset salt,
  VisibilityScalePreset fresh,
  VisibilityScalePreset brackish,
});

DiverVisibilityPresets diverVisibilityPresets(AppSettings s) => (
  salt: s.visibilityScalePreset,
  fresh: appliedVisibilityPreset(s, WaterType.fresh) ?? s.visibilityScalePreset,
  brackish:
      appliedVisibilityPreset(s, WaterType.brackish) ?? s.visibilityScalePreset,
);

/// The preset of [presets] for [waterType]; unknown is salt.
VisibilityScalePreset diverVisibilityPreset(
  DiverVisibilityPresets presets,
  WaterType? waterType,
) => switch (waterType) {
  null || WaterType.salt => presets.salt,
  WaterType.fresh => presets.fresh,
  WaterType.brackish => presets.brackish,
};
