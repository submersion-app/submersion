import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The dive computer face's resolver for [dive], from the data the media
/// viewer reads (one function for the viewer and the export, issue #5143,
/// so an exported readout is the one on screen).
///
/// Same source-aware profile/analysis pairing as the fullscreen profile
/// page: analysis curves are read by index, so the profile passed to the
/// resolver must be the one the analysis was computed over (multi-computer
/// dives). Sources that never overlap in time are consecutive halves of one
/// dive a Combine stitched together, not alternative recordings of it: the
/// face reads the whole dive, not the active half (#1451). The gas and
/// cylinder come from the drawn source's own switches, as on the chart's
/// gas strip: another computer's record of a switch must not move this
/// one's gas (#4300).
PerdixFaceResolver buildPerdixResolver({
  required Dive? dive,
  required String? activeSourceId,
  required ProfileAnalysis? analysis,
  required Map<String, SourceProfile> sourceProfiles,
  required List<DiveDataSource> dataSources,
  required List<GasSwitchWithTank> gasSwitches,
  required Map<String, List<TankPressurePoint>>? tankPressures,
  AppLocalizations? l10n,
}) {
  String gasName(GasMix gas) =>
      l10n == null ? gas.name : gas.localizedName(l10n);
  final primarySource =
      dataSources.where((s) => s.isPrimary).firstOrNull ??
      dataSources.firstOrNull;
  final activeSource = activeSourceId == null
      ? primarySource
      : dataSources.where((s) => s.id == activeSourceId).firstOrNull ??
            primarySource;
  final activeProfile = activeSource == null
      ? null
      : sourceProfiles[activeSource.id];
  final isMultiSource = usesPerSourceRendering(
    dataSources,
    sourceProfiles.values,
  );
  final drawsActiveSource = isMultiSource && activeProfile != null;
  final profile = drawsActiveSource
      ? activeProfile.points
      : dive?.profile ?? const [];
  return dive == null
      ? PerdixFaceResolver(
          profile: profile,
          analysis: analysis,
          tankPressures: tankPressures,
          gasName: gasName,
        )
      : PerdixFaceResolver.forSource(
          dive,
          profile: profile,
          analysis: analysis,
          gasSwitches: gasSwitches,
          tankPressures: tankPressures,
          computerId: drawsActiveSource ? activeProfile.computerId : null,
          gasName: gasName,
        );
}

/// [buildPerdixResolver] for the dive [diveId], once its data has loaded:
/// for an export made outside the viewer (a library selection).
final perdixResolverProvider = FutureProvider.autoDispose
    .family<PerdixFaceResolver, String>((ref, diveId) async {
      final activeSourceId = ref.watch(activeDiveSourceProvider(diveId));
      final dive = await ref.watch(diveProvider(diveId).future);
      final analysis = await ref.watch(
        sourceProfileAnalysisProvider((
          diveId: diveId,
          sourceId: activeSourceId,
        )).future,
      );
      return buildPerdixResolver(
        dive: dive,
        activeSourceId: activeSourceId,
        analysis: analysis,
        sourceProfiles: await ref.watch(sourceProfilesProvider(diveId).future),
        dataSources: await ref.watch(diveDataSourcesProvider(diveId).future),
        gasSwitches: await ref.watch(gasSwitchesProvider(diveId).future),
        tankPressures: await ref.watch(
          activeSourceTankPressuresProvider(diveId).future,
        ),
        l10n: l10nForLocaleTag(ref.watch(localeProvider)),
      );
    });
