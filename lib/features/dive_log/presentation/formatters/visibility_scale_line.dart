import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/visibility_scale_picker.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The line naming the visibility scale a dive reads on and where it comes
/// from (issue #5543): "Tropical scale (from trip)", "Tropical scale (from
/// Red Sea)" for a side trip, or the diver's own, "Cold water scale".
String visibilityScaleLine(
  AppLocalizations l10n, {
  required TripScaleResolution? fromTrip,
  required AppSettings settings,
  required WaterType? waterType,
}) {
  if (fromTrip != null) {
    final name = visibilityPresetLabel(l10n, fromTrip.preset);
    return switch (fromTrip.source) {
      VisibilityScaleSource.parentTrip =>
        l10n.diveLog_visibility_scaleFromParentTrip(name, fromTrip.tripName),
      _ => l10n.diveLog_visibility_scaleFromTrip(name),
    };
  }
  // The diver's scale for this water: a fresh or brackish one that is
  // "Same as salt" (null) names the salt preset.
  final preset =
      appliedVisibilityPreset(settings, waterType ?? WaterType.salt) ??
      settings.visibilityScalePreset;
  return l10n.diveLog_visibility_scaleOwn(visibilityPresetLabel(l10n, preset));
}
