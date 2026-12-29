import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/domain/entities/media_dive_window.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/export/exported_diver_reading.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';
import 'package:submersion/features/media/presentation/providers/perdix_resolver_provider.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';

final _log = LoggerService.forClass(OverlaySources);

/// Reads what [item] can draw in an export (issue #5143), as the viewer
/// reads it: the dive computer face and the mini profile when the item is
/// on a dive and matched to a moment of its profile, and the species the
/// item's identifications and SAVED tags name (a sitting's held tags are
/// not exported).
typedef OverlaySourcesReader =
    Future<OverlaySources> Function(
      WidgetRef ref,
      MediaItem item,
      AppLocalizations l10n,
    );

/// The dive [item] is drawn over: the one its enrichment is for, which is
/// the dive it is shown on (issue #5272: a photo can be on several), else
/// its first dive.
String? overlayDiveOf(MediaItem item) {
  final enriched = item.enrichment?.diveId;
  return enriched != null && enriched.isNotEmpty ? enriched : item.diveId;
}

/// [enrichedDives], shared across one gathering (a sheet's reads, an
/// export), keeps a dive's media from being worked out once per item.
Future<OverlaySources> readOverlaySources(
  WidgetRef ref,
  MediaItem item,
  AppLocalizations l10n, {
  bool withFace = true,
  Set<String>? enrichedDives,
}) async {
  final units = ref.read(unitFormatterProvider).settings;
  final diveId = overlayDiveOf(item);
  // A library row comes without its enrichment; the viewer reads the
  // stored one, or works it out for the dive, and so does the export.
  final enrichment = await resolveEnrichment(
    own: item.enrichment,
    diveId: diveId,
    stored: () =>
        ref.read(mediaColorAdjustmentRepositoryProvider).enrichmentFor(item.id),
    enrich: () =>
        ref.read(diveMediaEnricherProvider).enrichMissingForDive(diveId!),
    enrichedDives: enrichedDives,
  );

  // The face and the profile.
  var profile = <DiveProfilePoint>[];
  var positioned = false;
  PerdixFaceData Function(int)? faceAt;
  if (diveId != null) {
    final dive = await _readOnce(ref, diveProvider(diveId).future);
    profile = [...?dive?.profile]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    positioned =
        enrichment != null &&
        enrichment.isWithinDiveWindow(
          MediaDiveWindow.profileLengthSeconds(profile),
        );
    // The resolver starts the dive's full analysis: only for an export,
    // never just to say whether the layer is there.
    if (withFace && positioned && profile.isNotEmpty) {
      final resolver = await _readOnce(
        ref,
        perdixResolverProvider(diveId).future,
      );
      if (resolver != null && resolver.isAvailable) faceAt = resolver.resolve;
    }
  }
  final diveReason = diveLayerReason(
    hasDive: diveId != null,
    positioned: positioned,
    hasProfile: profile.isNotEmpty,
  );

  // The species names.
  var species = const <MediaIdentification>[];
  var unconfirmed = const <String>{};
  var names = const <String, String>{};
  var packNames = PackNames.empty;
  int? scannedMs, videoMs;
  var analysed = false;
  if (marineLifeLabelsShown) {
    final found = item.isVideo
        ? await _readOnce(ref, videoTracksProvider(item.id).future)
        : await _readOnce(ref, photoDetectionsProvider(item.id).future);
    if (found != null && found.isNotEmpty) {
      final chips =
          await _readOnce(ref, mediaTagChipsProvider(item.id).future) ??
          const [];
      final allSpecies =
          await _readOnce(ref, allSpeciesProvider.future) ?? const [];
      packNames =
          await _readOnce(ref, packNamesProvider.future) ?? PackNames.empty;
      final byId = {for (final s in allSpecies) s.id: s};
      species = decisionsAsShown(found, [
        for (final chip in chips)
          TaggedSpecies(
            speciesId: chip.speciesId,
            scientificName: byId[chip.speciesId]?.scientificName,
          ),
      ], now: DateTime.now().toUtc());
      unconfirmed = {
        for (final chip in chips)
          if (chip.unconfirmed) chip.speciesId,
      };
      names = {
        for (final chip in chips)
          chip.speciesId: byId[chip.speciesId] == null
              ? chip.storedName
              : localizedSpeciesName(
                  l10n,
                  chip.speciesId,
                  byId[chip.speciesId]!.commonName,
                ),
      };
    }
    try {
      final run = await ref
          .read(mediaIdentificationRepositoryProvider)
          .runFor(item.id);
      // An item analysed with nothing found is not one never analysed.
      analysed = speciesWereLookedFor(
        found: found?.length ?? 0,
        hasRun: run != null,
      );
      if (item.isVideo) {
        final scanned = run?.scannedMs;
        final total = run?.videoDurationMs;
        if (scanned != null && total != null && scanned < total) {
          scannedMs = scanned;
          videoMs = total;
        }
      }
    } on Object catch (e, stackTrace) {
      analysed = species.isNotEmpty;
      _log.warning(
        'Reading an item\'s analysis failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  // The divers named in it (issue #5887): saved tags only, as species.
  final divers = await readExportedDivers(
    video: item.isVideo,
    shown: marineLifeLabelsShown && diverDetectionEnabled,
    peopleDetectorPath: () async => (await _readOnce(
      ref,
      installedSpeciesPackProvider.future,
    ))?.peopleDetectorPath,
    chips: () => _readOnce(ref, mediaPeopleChipsProvider(item.id).future),
    tracks: () => _readOnce(ref, videoDiverTracksProvider(item.id).future),
    marks: () => _readOnce(ref, diverMarksProvider(item.id).future),
    me: l10n.media_people_me,
  );

  return OverlaySources(
    units: units,
    faceAt: diveReason == null ? faceAt : null,
    profile: diveReason == null ? profile : null,
    baseElapsedSeconds: enrichment?.elapsedSeconds ?? 0,
    species: species,
    unconfirmedSpeciesIds: unconfirmed,
    speciesNames: names,
    packNames: packNames,
    diveReason: diveReason,
    speciesReason: marineLifeLabelsShown
        ? speciesLayerReason(
            analysed: analysed,
            hasNames: hasExportableNames(species, video: item.isVideo),
          )
        : LayerUnavailable.notAnalysed,
    diverTracks: divers.tracks,
    diverMarks: divers.marks,
    diverReason: diverLayerReason(
      namedDivers: divers.tracks.length + divers.marks.length,
    ),
    scannedMs: scannedMs,
    videoMs: videoMs,
  );
}

/// [own] when the item carries its enrichment; else the [stored] one; else,
/// for an item on a dive ([diveId]), the one [enrich] works out for the
/// dive's media, as the viewer's backfill does. Null when none can be had.
Future<MediaEnrichment?> resolveEnrichment({
  required MediaEnrichment? own,
  required String? diveId,
  required Future<MediaEnrichment?> Function() stored,
  required Future<void> Function() enrich,
  Set<String>? enrichedDives,
}) async {
  if (own != null) return own;
  try {
    final found = await stored();
    if (found != null || diveId == null) return found;
    // Once a dive: what it could not work out for one item, it will not for
    // the next.
    if (enrichedDives != null && !enrichedDives.add(diveId)) return null;
    await enrich();
    return await stored();
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Reading an item\'s place in its dive failed',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Whether an item was looked at for animals: some were [found], or an
/// analysis run is stored for it (one that found none).
bool speciesWereLookedFor({required int found, required bool hasRun}) =>
    found > 0 || hasRun;

/// Whether any of [shown] has a name an export carries: a tag, or the
/// app's confident name.
bool hasExportableNames(
  List<MediaIdentification> shown, {
  required bool video,
}) => shown.any((found) {
  if (found.isTrack != video) return false;
  final kind = labelKind(found, playing: video, mode: LabelMode.names);
  return kind == TrackLabelKind.accepted || kind == TrackLabelKind.confident;
});

/// Reads an auto-disposing provider's value once, holding a listener so it
/// is not disposed mid-await. Null when it fails: the layer is then left
/// out, as the viewer would not draw it either.
Future<T?> _readOnce<T>(
  WidgetRef ref,
  ProviderListenable<Future<T>> provider,
) async {
  ProviderSubscription<Future<T>>? sub;
  try {
    // Inside the try: a ref whose widget has gone throws here.
    sub = ref.listenManual(provider, (_, _) {});
    return await sub.read();
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Reading an export overlay\'s data failed',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  } finally {
    sub?.close();
  }
}
