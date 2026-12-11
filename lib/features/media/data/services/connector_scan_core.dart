import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// Counters describing one connector scan run, for the summary snackbar and
/// the settings status line.
class ConnectorScanSummary {
  int examined = 0;
  int attached = 0;
  int suggested = 0;
  int skippedExisting = 0;
  int skippedNoCaptureTime = 0;
}

/// A remote photo or video as a connector scan sees it, whatever service
/// it comes from.
class ConnectorAsset {
  const ConnectorAsset({
    required this.id,
    required this.isVideo,
    required this.takenAt,
    this.fileName,
    this.width,
    this.height,
    this.latitude,
    this.longitude,
    this.durationSeconds,
  });

  /// The service's asset id, stored as the row's `remoteAssetId`.
  final String id;
  final bool isVideo;

  /// Wall-clock capture time stored as UTC; null when the service has none.
  final DateTime? takenAt;
  final String? fileName;
  final int? width;
  final int? height;
  final double? latitude;
  final double? longitude;
  final int? durationSeconds;
}

/// A dive's profile and the clock its media is placed against.
typedef ConnectorDivePlacement = ({
  List<DiveProfilePoint> profile,
  DiveMediaClock clock,
});

/// A capture-time query span.
typedef ConnectorScanSpan = ({DateTime start, DateTime end});

/// The source-independent half of a connector scan: dive windows, matching,
/// duplicate skip, and the media rows and suggestions a match becomes.
///
/// Confident matches become `serviceConnector` media rows (enriched from
/// the dive profile, then enqueued into the media store transfer queue);
/// ambiguous matches become pending suggestions, one row per candidate
/// dive. Dedup happens BEFORE row creation against remote asset ids on
/// synced media rows, which is what makes re-scans and second-device
/// scans idempotent.
class ConnectorScanCore {
  ConnectorScanCore({
    required MediaRepository mediaRepository,
    required DiveRepository diveRepository,
    required void Function(String mediaId) enqueueUpload,
    EnrichmentService enrichmentService = const EnrichmentService(),
    DivePhotoMatcher matcher = const DivePhotoMatcher(),
    DateTime Function()? now,
  }) : _mediaRepository = mediaRepository,
       _diveRepository = diveRepository,
       _enqueueUpload = enqueueUpload,
       _enrichmentService = enrichmentService,
       _matcher = matcher,
       _now = now ?? DateTime.now;

  final MediaRepository _mediaRepository;
  final DiveRepository _diveRepository;
  final void Function(String mediaId) _enqueueUpload;
  final EnrichmentService _enrichmentService;
  final DivePhotoMatcher _matcher;
  final DateTime Function() _now;

  /// Merged capture-time query spans from dive windows (entry - preBuffer
  /// to exit + postBuffer), so a day of repetitive dives is one API query
  /// instead of one per dive.
  static List<ConnectorScanSpan> mergeWindows(List<DiveBounds> bounds) {
    if (bounds.isEmpty) return const [];
    final windows =
        bounds
            .map(
              (b) => (
                start: b.entryTime.subtract(DivePhotoMatcher.preBuffer),
                end: b.exitTime.add(DivePhotoMatcher.postBuffer),
              ),
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final merged = [windows.first];
    for (final w in windows.skip(1)) {
      final last = merged.last;
      if (!w.start.isAfter(last.end)) {
        if (w.end.isAfter(last.end)) {
          merged[merged.length - 1] = (start: last.start, end: w.end);
        }
      } else {
        merged.add(w);
      }
    }
    return merged;
  }

  /// Dive time bounds with the gallery scanner's fallbacks: entry falls
  /// back to the dive's dateTime; exit to entry + runtime, or one hour.
  ///
  /// The window is the dive's as its camera reads it, so an asset is
  /// matched, and fetched, on the clock [placementFor] then places it by
  /// (issue #4539).
  static DiveBounds boundsFor(Dive dive) {
    final entry = dive.entryTime ?? dive.dateTime;
    final exit =
        dive.exitTime ??
        (dive.effectiveRuntime != null
            ? entry.add(dive.effectiveRuntime!)
            : entry.add(const Duration(minutes: 60)));
    return DiveBounds(
      diveId: dive.id,
      entryTime: DiveMediaClock.onCameraClock(dive, entry),
      exitTime: DiveMediaClock.onCameraClock(dive, exit),
    );
  }

  /// [assets] each with its match against [bounds], once each, skipping
  /// those with no capture time and those already linked or suggested (on
  /// any device; media rows sync). [summary] counts what was skipped.
  Future<List<(ConnectorAsset, TimestampMatch)>> match(
    Iterable<ConnectorAsset> assets, {
    required List<DiveBounds> bounds,
    required ConnectorScanSummary summary,
  }) async {
    final existing = await _mediaRepository.getConnectorRemoteAssetIds();
    final suggested = await _mediaRepository
        .getPendingSuggestionRemoteAssetIds();
    final seenThisScan = <String>{};
    final matched = <(ConnectorAsset, TimestampMatch)>[];
    for (final asset in assets) {
      if (!seenThisScan.add(asset.id)) continue;
      summary.examined++;
      final takenAt = asset.takenAt;
      if (takenAt == null) {
        summary.skippedNoCaptureTime++;
        continue;
      }
      if (existing.contains(asset.id) || suggested.contains(asset.id)) {
        summary.skippedExisting++;
        continue;
      }
      matched.add((
        asset,
        _matcher.matchTimestamp(takenAt: takenAt, dives: bounds),
      ));
    }
    return matched;
  }

  /// Attaches the confident matches of [matched] and suggests the ambiguous
  /// ones, counting both in [summary].
  Future<void> apply(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required ConnectedAccount account,
    required ConnectorScanSummary summary,
  }) async {
    // A card of photos lands on a handful of dives. Each dive is read once
    // for the scan, not once per photo placed on it.
    final placements = <String, Future<ConnectorDivePlacement?>>{};
    for (final (asset, match) in matched) {
      switch (match.kind) {
        case TimestampMatchKind.none:
          break;
        case TimestampMatchKind.confident:
          await attach(
            asset,
            diveId: match.diveId!,
            account: account,
            placements: placements,
          );
          summary.attached++;
        case TimestampMatchKind.ambiguous:
          for (final diveId in match.candidateDiveIds) {
            await _mediaRepository.createPendingSuggestion(
              domain.PendingPhotoSuggestion(
                id: '',
                diveId: diveId,
                platformAssetId: asset.id,
                takenAt: asset.takenAt!,
                createdAt: _now(),
                connectorAccountId: account.id,
                remoteAssetId: asset.id,
              ),
            );
          }
          summary.suggested++;
      }
    }
  }

  /// The rows [matched] would attach to [dive], built and placed but not
  /// written, for a sitting on the dive that holds them until its Save
  /// (issue #4527). A scan of one dive only ever matches it confidently, so
  /// it suggests nothing. [dive] is the sitting's, whose profile and media
  /// clock place the rows.
  Future<List<PreparedMedia>> prepareForDive(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required Dive dive,
    required ConnectedAccount account,
  }) async {
    // Read only when there is something to place.
    final placement = matched.isEmpty ? null : await _placementIn(dive);
    return [
      for (final (asset, match) in matched)
        if (match.kind == TimestampMatchKind.confident)
          prepare(asset, diveId: dive.id, account: account, at: placement),
    ];
  }

  /// The row an accepted [suggestion] becomes on [dive], built and placed
  /// but not written, for a sitting on the dive that holds it until its
  /// Save (issue #4527). Null for a suggestion that names no asset. Save
  /// writes the row; the suggestion then no longer lists, since its asset
  /// is linked.
  Future<PreparedMedia?> prepareSuggestion(
    domain.PendingPhotoSuggestion suggestion, {
    required Dive dive,
    required ConnectedAccount account,
  }) async {
    final remoteAssetId = suggestion.remoteAssetId;
    if (remoteAssetId == null) return null;
    return prepare(
      ConnectorAsset(
        id: remoteAssetId,
        isVideo: false,
        takenAt: suggestion.takenAt,
      ),
      diveId: dive.id,
      account: account,
      at: await _placementIn(dive),
    );
  }

  /// Where media sits in [dive], the sitting's: its profile and media
  /// clock. Null when it has no profile to place anything on.
  Future<ConnectorDivePlacement?> _placementIn(Dive dive) async =>
      dive.profile.isEmpty
      ? null
      : (
          profile: dive.profile,
          clock: DiveMediaClock.forDive(
            dive,
            primarySourceEntry: await _diveRepository.getPrimarySourceEntry(
              dive.id,
            ),
          ),
        );

  /// Confirms an ambiguous suggestion: creates the media row for the
  /// suggestion's dive and removes every candidate row for the asset.
  /// Filename/GPS/duration are not stored on suggestions; the row carries
  /// the identity fields, and the store pipeline supplies display bytes.
  Future<void> confirmSuggestion({
    required ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) async {
    final remoteAssetId = suggestion.remoteAssetId;
    if (remoteAssetId == null) return;
    await attach(
      ConnectorAsset(
        id: remoteAssetId,
        isVideo: false,
        takenAt: suggestion.takenAt,
      ),
      diveId: suggestion.diveId,
      account: account,
    );
    await _mediaRepository.deleteSuggestionsForRemoteAsset(remoteAssetId);
  }

  /// What placing media on a dive needs: its profile and its media clock.
  /// Null when the dive is gone or has no profile to place anything on.
  Future<ConnectorDivePlacement?> placementFor(String diveId) async {
    final dive = await _diveRepository.getDiveById(diveId);
    if (dive == null || dive.profile.isEmpty) return null;
    return (
      profile: dive.profile,
      clock: DiveMediaClock.forDive(
        dive,
        primarySourceEntry: await _diveRepository.getPrimarySourceEntry(diveId),
      ),
    );
  }

  /// Creates the media row for [asset] on [diveId] and places it.
  ///
  /// [placements] is a scan's per-dive cache of [placementFor]; without one
  /// (a single confirmed suggestion) the dive is read for this asset alone.
  Future<void> attach(
    ConnectorAsset asset, {
    required String diveId,
    required ConnectedAccount account,
    Map<String, Future<ConnectorDivePlacement?>>? placements,
  }) async {
    final placement = await (placements == null
        ? placementFor(diveId)
        : placements.putIfAbsent(diveId, () => placementFor(diveId)));
    final row = prepare(asset, diveId: diveId, account: account, at: placement);
    final saved = await _mediaRepository.createMedia(row.item);
    final enrichment = row.enrichment;
    if (enrichment != null) {
      await _mediaRepository.saveEnrichment(enrichment);
    }
    _enqueueUpload(saved.id);
  }

  /// The media row [asset] becomes on [diveId], under a fresh id of its
  /// own, with its place in the dive when [at] gives one.
  PreparedMedia prepare(
    ConnectorAsset asset, {
    required String diveId,
    required ConnectedAccount account,
    required ConnectorDivePlacement? at,
  }) {
    final now = _now();
    final takenAt = asset.takenAt!;
    final item = domain.MediaItem(
      id: const Uuid().v4(),
      diveId: diveId,
      mediaType: asset.isVideo
          ? domain.MediaType.video
          : domain.MediaType.photo,
      takenAt: takenAt,
      originalFilename: asset.fileName,
      latitude: asset.latitude,
      longitude: asset.longitude,
      width: asset.width,
      height: asset.height,
      durationSeconds: asset.durationSeconds,
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: account.id,
      remoteAssetId: asset.id,
      createdAt: now,
      updatedAt: now,
    );
    if (at == null) return (item: item, enrichment: null);
    final result = _enrichmentService.calculateEnrichment(
      profile: at.profile,
      diveStartTime: at.clock.countsFrom,
      photoTime: takenAt,
    );
    if (result.depthMeters == null &&
        result.matchConfidence == domain.MatchConfidence.noProfile) {
      return (item: item, enrichment: null);
    }
    return (
      item: item,
      enrichment: domain.MediaEnrichment(
        id: '',
        mediaId: item.id,
        diveId: diveId,
        depthMeters: result.depthMeters,
        temperatureCelsius: result.temperatureCelsius,
        elapsedSeconds: result.elapsedSeconds,
        matchConfidence: result.matchConfidence,
        timestampOffsetSeconds: result.timestampOffsetSeconds,
        createdAt: now,
      ),
    );
  }
}
