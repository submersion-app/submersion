part of 'download_providers.dart';

/// The settings a re-parse applies to a dive of [diverId], each read the way
/// a download reads it for the diver it imports for, so a re-parse from a
/// shared computer's page applies each dive owner's settings rather than the
/// active diver's.
Future<ReparseOwnerSettings> loadReparseOwnerSettings(
  Ref ref,
  String? diverId,
) async => ReparseOwnerSettings(
  trimTankPressureAtSurfacing:
      await loadTrimTankPressureAtSurfacingForDownloads(ref, diverId: diverId),
  omitUnusedOcGases: await loadOmitUnusedOcGasesForDownloads(
    ref,
    diverId: diverId,
  ),
  cleanupTankPresetLoader: () => loadDefaultTankPresetForDownloads(
    ref,
    diverId: diverId,
    ignoreImportOptIn: true,
  ),
  defaultTankPresetLoader: () =>
      loadDefaultTankPresetForDownloads(ref, diverId: diverId),
  transmitterMatcherLoader: () => loadTransmitterMatcher(ref, diverId: diverId),
);
