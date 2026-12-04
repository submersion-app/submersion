import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/media_location.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/services/background_holds.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/run_media_resolvers.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

const _log = LoggerService('CarryOnScans');

/// What the diver is using now that scans carried on in the background wait
/// for (issue #5334). One for the app: an Identify session's own service
/// reads the same one, so the app's service sees the session's hold.
final backgroundHoldsProvider = Provider<BackgroundHolds>((ref) {
  final holds = BackgroundHolds();
  ref.onDispose(holds.dispose);
  return holds;
});

/// The video [item] through [open], only when [onDevice] says a copy of it
/// is on this device: a scan carried on in the background never starts a
/// download (issue #5334).
Future<VideoFileReader?> storedVideoReaderOf(
  MediaItem item, {
  required Future<bool> Function(MediaItem item) onDevice,
  required Future<VideoFileReader?> Function(MediaItem item) open,
}) async => await onDevice(item) ? open(item) : null;

/// [storedVideoReaderOf] for the app: a local file, a Photos original held
/// here, or a copy already cached, opened as a Find species run opens it.
Future<VideoFileReader?> storedVideoFileOf(Ref ref, MediaItem item) =>
    storedVideoReaderOf(
      item,
      onDevice: (item) => isOnDevice(
        item,
        libraryOriginalHere: ref.read(libraryOriginalHereProvider),
        cachedHere: ref.read(mediaCachedHereProvider),
      ),
      open: (item) => runVideoFileOf(ref, item),
    );

/// Whether the app is in the foreground now: resumed, or not told yet (at
/// start, before the first lifecycle change).
bool appInForeground() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

/// Where [item] was taken, as the viewer works it out: its own position,
/// else its dive's site or entry point, else the site it is attached to.
/// Each dive is read once per [dives], which one sweep shares. Never
/// throws: what cannot be read counts as unknown.
Future<GeoPoint?> carryOnLocationOf(
  Ref ref,
  MediaItem item, {
  Map<String, Future<Dive?>>? dives,
}) async {
  try {
    final diveId = item.diveId;
    final dive = diveId == null
        ? null
        : await (dives ?? {}).putIfAbsent(
            diveId,
            () => ref.read(diveRepositoryProvider).getDiveById(diveId),
          );
    final ownSiteId = diveId == null ? item.siteId : null;
    final ownSite = ownSiteId == null
        ? null
        : await ref.read(siteRepositoryProvider).getSiteById(ownSiteId);
    return mediaLocation(
      item,
      siteLocation: dive?.site?.location,
      entryLocation: dive?.entryLocation,
      ownSiteLocation: ownSite?.location,
    );
  } on Object catch (e) {
    _log.debug('Could not read where ${item.id} was taken', error: e);
    return mediaLocation(item);
  }
}

/// Carries on the video scans this device left unfinished (issue #5334):
/// how many it queued.
final unfinishedScanResumerProvider = Provider<Future<int> Function()>(
  (ref) => () {
    final dives = <String, Future<Dive?>>{};
    return resumeUnfinishedScans(
      databaseGeneration: () => DatabaseService.instance.generation,
      available: () async =>
          marineLifeIdEnabled &&
          visionVideoRuns(defaultTargetPlatform) &&
          await ref.read(installedSpeciesPackProvider.future) != null,
      deviceId: syncDeviceIdOrNull,
      cutoff: () =>
          carryOnCutoff(ref.read(sharedPreferencesProvider), DateTime.now),
      unfinished: ref
          .read(mediaIdentificationRepositoryProvider)
          .unfinishedVideoMediaIds,
      mediaByIds: ref.read(mediaRepositoryProvider).getMediaByIds,
      locationOf: (item) => carryOnLocationOf(ref, item, dives: dives),
      // Read only once there is something to carry on.
      carryOn: (items) =>
          ref.read(mediaIdentificationServiceProvider).carryOn(items),
    );
  },
);

/// Carries on, at app start and in each logbook opened after, the scans
/// left unfinished (issue #5334). Never throws.
Future<void> resumeUnfinishedScansAtLaunch(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  try {
    final queued = await container.read(unfinishedScanResumerProvider)();
    if (queued > 0) _log.info('Carrying on $queued unfinished video scans');
  } on Object catch (e) {
    _log.debug('Could not carry on unfinished scans', error: e);
  }
}
