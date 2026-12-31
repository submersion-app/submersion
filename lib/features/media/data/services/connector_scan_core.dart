import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// Counters for one connector scan run.
class ConnectorScanSummary {
  int examined = 0;
  int attached = 0;
  int suggested = 0;
  int skippedExisting = 0;
  int skippedNoCaptureTime = 0;

  /// Assets whose photo is on its dive already from another source (issue
  /// #6293): neither attached nor suggested, for the diver to relink.
  List<ConnectorRelink> relinks = const [];

  /// Albums the scan should have read and did not: the service failed on
  /// them, part way through included, or was lost before their turn. An
  /// album that is gone (deleted, or no longer shared) is not one: nothing
  /// of it is missing.
  int albumsNotRead = 0;

  /// The service failed to list the albums to read, so how many went
  /// unread is not known.
  bool albumListNotRead = false;

  /// The failure that ended the reads early: the service out of reach, the
  /// sign-in refused, no list of albums to go on with, or none of the albums
  /// chosen read whole. Null when they ran to the end.
  Exception? stoppedBy;
}

/// A remote photo or video, whatever service it comes from.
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

  /// Stored as the row's `remoteAssetId`.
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

/// A photo already on a dive and the connector asset that looks like it.
class ConnectorRelink {
  const ConnectorRelink({
    required this.item,
    required this.asset,
    required this.diveId,
    required this.match,
    required this.several,
  });

  final domain.MediaItem item;
  final ConnectorAsset asset;

  /// The dive both were found on.
  final String diveId;
  final CaptureMatch match;

  /// Whether [item] or [asset] is in another pair too, so that only the
  /// diver can say which one is right.
  final bool several;

  /// Whether the pair may be relinked without the diver looking at it.
  bool get certain => match == CaptureMatch.same && !several;
}

/// A dive's profile and the clock its media is placed against.
typedef ConnectorDivePlacement = ({
  List<DiveProfilePoint> profile,
  DiveMediaClock clock,
});

/// A capture-time query span.
typedef ConnectorScanSpan = ({DateTime start, DateTime end});

/// A dive's match window, and where its dive stood in the list given.
typedef _DiveWindow = ({
  int index,
  DateTime start,
  DateTime end,
  DiveBounds bounds,
});

/// Dive bounds indexed by the start of each one's match window (entry -
/// preBuffer to exit + postBuffer), so an asset is matched against the few
/// dives whose window can hold it. Matched against every dive, a scan of a
/// whole logbook tests each asset against thousands of dives on the UI
/// isolate, and freezes it.
class _DivesNear {
  _DivesNear(List<DiveBounds> bounds)
    : _byStart = [
        for (var i = 0; i < bounds.length; i++)
          (
            index: i,
            start: bounds[i].entryTime.subtract(DivePhotoMatcher.preBuffer),
            end: bounds[i].exitTime.add(DivePhotoMatcher.postBuffer),
            bounds: bounds[i],
          ),
      ]..sort((a, b) => a.start.compareTo(b.start)) {
    for (final window in _byStart) {
      final length = window.end.difference(window.start);
      if (length > _longest) _longest = length;
    }
  }

  final List<_DiveWindow> _byStart;

  /// The longest window: one holding a time starts no earlier than this
  /// before it.
  Duration _longest = Duration.zero;

  /// The dives whose window holds [t] (both ends in, as the matcher's), in
  /// the order they were given, so the matcher breaks ties as it would
  /// over every dive.
  List<DiveBounds> around(DateTime t) {
    final from = t.subtract(_longest);
    // The first window starting no earlier than [from].
    var low = 0;
    var high = _byStart.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_byStart[middle].start.isBefore(from)) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final holding = <_DiveWindow>[];
    for (var i = low; i < _byStart.length; i++) {
      final window = _byStart[i];
      // Sorted by start: none after this one starts by [t].
      if (window.start.isAfter(t)) break;
      if (!window.end.isBefore(t)) holding.add(window);
    }
    if (holding.length > 1) {
      holding.sort((a, b) => a.index.compareTo(b.index));
    }
    return [for (final window in holding) window.bounds];
  }
}

/// The source-independent half of a connector scan: dive windows,
/// matching, dedup, and the rows and suggestions a match becomes.
///
/// Dedup runs before row creation against remote asset ids on synced
/// media rows, so re-scans and second-device scans are idempotent.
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

  /// Merged query spans (entry - preBuffer to exit + postBuffer), so a day
  /// of repetitive dives is one API query, not one per dive.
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

  /// The dive times a poll at [now] reads, the [lookback] before it. Dive
  /// times are wall clock stored as UTC, so the range is too: a true
  /// instant would end it hours early east of UTC, before the dives of the
  /// day so far.
  static ({DateTime start, DateTime end}) pollRange(
    DateTime now,
    Duration lookback,
  ) {
    final end = asWallClockUtc(now.toLocal());
    return (start: end.subtract(lookback), end: end);
  }

  /// Dive bounds with the gallery scanner's fallbacks: entry falls back to
  /// dateTime; exit to entry + runtime, or one hour. The bounds are on the
  /// camera's clock, the one [placementFor] places by (issue #4539).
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

  /// Matches each asset once against [bounds]. Skips assets without a
  /// capture time and those already linked on any device, and, with
  /// [skipSuggested], those already suggested: a scan of many dives would
  /// suggest them again, but a scan of one dive must still find them, or a
  /// photo once suggested could never be added by scanning its dive.
  Future<List<(ConnectorAsset, TimestampMatch)>> match(
    Iterable<ConnectorAsset> assets, {
    required List<DiveBounds> bounds,
    required ConnectorScanSummary summary,
    bool skipSuggested = true,
  }) async {
    final existing = await _mediaRepository.getConnectorRemoteAssetIds();
    final suggested = skipSuggested
        ? await _mediaRepository.getPendingSuggestionRemoteAssetIds()
        : const <String>{};
    final near = _DivesNear(bounds);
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
        _matcher.matchTimestamp(takenAt: takenAt, dives: near.around(takenAt)),
      ));
    }
    return matched;
  }

  /// [matched] without the assets suggested already, which count as skipped:
  /// for a scan that must see them first ([match] with skipSuggested off).
  Future<List<(ConnectorAsset, TimestampMatch)>> withoutSuggested(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required ConnectorScanSummary summary,
  }) async {
    final suggested = await _mediaRepository
        .getPendingSuggestionRemoteAssetIds();
    final rest = [
      for (final (asset, match) in matched)
        if (!suggested.contains(asset.id)) (asset, match),
    ];
    summary.skippedExisting += matched.length - rest.length;
    return rest;
  }

  /// Attaches the confident matches of [matched] and suggests the ambiguous
  /// ones, counting both in [summary].
  Future<void> apply(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required ConnectedAccount account,
    required ConnectorScanSummary summary,
  }) async {
    // Read each dive once per scan, not once per photo.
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

  /// The rows [matched] would attach to [dive], placed but not written: the
  /// sitting holds them until Save (issue #4527). A one-dive scan never
  /// suggests.
  Future<List<PreparedMedia>> prepareForDive(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required Dive dive,
    required ConnectedAccount account,
  }) => prepareForDives(matched, dives: [dive], account: account);

  /// As [prepareForDive], for [matched] against all of [dives] at once (a
  /// trip's): each confident match is placed on the dive it matched. An
  /// asset that fits more than one dive is left out, as a one-dive scan
  /// suggests nothing. Matching the dives together is what puts a photo
  /// taken early in a dive on that dive, not on the one before it, whose
  /// window runs an hour past its exit.
  Future<List<PreparedMedia>> prepareForDives(
    List<(ConnectorAsset, TimestampMatch)> matched, {
    required List<Dive> dives,
    required ConnectedAccount account,
  }) async {
    final byId = {for (final dive in dives) dive.id: dive};
    final placements = <String, Future<ConnectorDivePlacement?>>{};
    final rows = <PreparedMedia>[];
    for (final (asset, match) in matched) {
      if (match.kind != TimestampMatchKind.confident) continue;
      final dive = byId[match.diveId];
      if (dive == null) continue;
      final placement = await placements.putIfAbsent(
        dive.id,
        () => _placementIn(dive),
      );
      rows.add(
        prepare(asset, diveId: dive.id, account: account, at: placement),
      );
    }
    return rows;
  }

  /// Null when [dive] has no profile, here or stored. A list of dives (a
  /// trip's) is read without their profiles, so an empty one is looked up;
  /// the clock stays [dive]'s, as the sitting has it.
  Future<ConnectorDivePlacement?> _placementIn(Dive dive) async {
    if (dive.profile.isNotEmpty) return _placed(dive, dive.profile);
    final stored = await _diveRepository.getDiveById(dive.id);
    return stored == null ? null : _placed(dive, stored.profile);
  }

  /// [dive] placed by [profile]; null when the profile is empty.
  Future<ConnectorDivePlacement?> _placed(
    Dive dive,
    List<DiveProfilePoint> profile,
  ) async => profile.isEmpty
      ? null
      : (
          profile: profile,
          clock: DiveMediaClock.forDive(
            dive,
            primarySourceEntry: await _diveRepository.getPrimarySourceEntry(
              dive.id,
            ),
          ),
        );

  /// The row accepting [suggestion] would write, placed on its dive but
  /// not written: the dive's sitting holds it until Save (issue #4527).
  /// A suggestion keeps no filename, GPS, duration or media type, so a
  /// connector that can read the asset passes it as [asset]; without it
  /// the row is a photo with only a capture time.
  Future<PreparedMedia?> prepareSuggestion(
    domain.PendingPhotoSuggestion suggestion, {
    required ConnectedAccount account,
    ConnectorAsset? asset,
  }) async {
    final remoteAssetId = suggestion.remoteAssetId;
    if (remoteAssetId == null) return null;
    return prepare(
      asset ??
          ConnectorAsset(
            id: remoteAssetId,
            isVideo: false,
            takenAt: suggestion.takenAt,
          ),
      diveId: suggestion.diveId,
      account: account,
      at: await placementFor(suggestion.diveId),
    );
  }

  /// Attaches the asset to the suggestion's dive and removes every
  /// candidate row for it. Suggestions store no filename, GPS or duration.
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
      placements: {},
    );
    await _mediaRepository.deleteSuggestionsForRemoteAsset(remoteAssetId);
  }

  /// Null when the dive is gone or has no profile.
  Future<ConnectorDivePlacement?> placementFor(String diveId) async {
    final dive = await _diveRepository.getDiveById(diveId);
    return dive == null ? null : _placed(dive, dive.profile);
  }

  /// [placements] caches [placementFor] per dive for one scan.
  Future<void> attach(
    ConnectorAsset asset, {
    required String diveId,
    required ConnectedAccount account,
    required Map<String, Future<ConnectorDivePlacement?>> placements,
  }) async {
    final placement = await placements.putIfAbsent(
      diveId,
      () => placementFor(diveId),
    );
    final row = prepare(asset, diveId: diveId, account: account, at: placement);
    final saved = await _mediaRepository.createMedia(row.item);
    final enrichment = row.enrichment;
    if (enrichment != null) {
      await _mediaRepository.saveEnrichment(enrichment);
    }
    _enqueueUpload(saved.id);
  }

  /// The row [asset] becomes on [diveId], placed when [at] is given.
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
