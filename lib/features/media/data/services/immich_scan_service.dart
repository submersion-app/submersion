import 'dart:async';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_relink_finder.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// No key on this device, or no usable server URL.
class ImmichNotSignedInException implements Exception {
  const ImmichNotSignedInException();
}

/// None of the albums chosen to scan could be read (deleted, no longer
/// shared, or refused), so a scan limited to them read nothing at all.
class ImmichAlbumsUnreadableException implements Exception {
  const ImmichAlbumsUnreadableException();

  @override
  String toString() => 'ImmichAlbumsUnreadableException()';
}

/// Matches Immich assets (own timeline plus albums shared with the user)
/// to dives by capture time, through [ConnectorScanCore].
class ImmichScanService {
  ImmichScanService({
    required Future<ImmichApiClient?> Function(ConnectedAccount account)
    clientFor,
    required MediaRepository mediaRepository,
    required DiveRepository diveRepository,
    required void Function(String mediaId) enqueueUpload,
    EnrichmentService enrichmentService = const EnrichmentService(),
    DivePhotoMatcher matcher = const DivePhotoMatcher(),
    ConnectorRelinkFinder? relinkFinder,
    DateTime Function()? now,
  }) : _clientFor = clientFor,
       _relinkFinder = relinkFinder ?? ConnectorRelinkFinder(),
       _diveRepository = diveRepository,
       _now = now ?? DateTime.now,
       _core = ConnectorScanCore(
         mediaRepository: mediaRepository,
         diveRepository: diveRepository,
         enqueueUpload: enqueueUpload,
         enrichmentService: enrichmentService,
         matcher: matcher,
         now: now,
       );

  /// Immich searches on the UTC instant; capture times here are wall clock
  /// stored as UTC. Offsets run from -12 h to +14 h, so 14 h each side
  /// catches every asset; [ImmichAsset.takenAt] then filters exactly.
  static const Duration utcOffsetMargin = Duration(hours: 14);

  final Future<ImmichApiClient?> Function(ConnectedAccount account) _clientFor;
  final DiveRepository _diveRepository;
  final DateTime Function() _now;
  final ConnectorRelinkFinder _relinkFinder;
  final ConnectorScanCore _core;
  final _log = LoggerService.forClass(ImmichScanService);

  /// Running scan per account id. Scans of one account run in sequence, or
  /// two would both attach the same asset.
  final _running = <String, Future<void>>{};

  /// How far back a poll looks for dives.
  static const Duration pollLookback = Duration(days: 90);

  /// Attaches or suggests assets taken during [dives]. Waits for a running
  /// scan of the same account. [albumIds], when not empty, are the only
  /// albums read (no timeline). Without [includePartners], the timeline
  /// gives only the user's own assets, not those of partners who share
  /// their library (shared albums are read whoever added to them).
  Future<ConnectorScanSummary> scanDives({
    required ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
  }) async {
    final previous = _running[account.id];
    final done = Completer<void>();
    final current = done.future;
    _running[account.id] = current;
    try {
      if (previous != null) await previous;
      return await _scan(account, dives, albumIds, includePartners);
    } finally {
      done.complete();
      if (identical(_running[account.id], current)) {
        _running.remove(account.id);
      }
    }
  }

  Future<ConnectorScanSummary> _scan(
    ConnectedAccount account,
    List<Dive> dives,
    List<String> albumIds,
    bool includePartners,
  ) async {
    final summary = ConnectorScanSummary();
    final (:matched, :stillThere) = await _matched(
      account,
      [for (final dive in dives) ConnectorScanCore.boundsFor(dive)],
      summary,
      albumIds: albumIds,
      includePartners: includePartners,
    );
    // Before the suggested ones are dropped: a photo suggested for two dives
    // may be on one of them already.
    final split = await _relinkFinder.split(
      matched,
      accountId: account.id,
      stillThere: stillThere,
    );
    summary
      ..relinks = split.relinks
      ..skippedExisting += split.copies;
    await _core.apply(
      await _core.withoutSuggested(split.fresh, summary: summary),
      account: account,
      summary: summary,
    );
    _log.info(
      'Immich scan: ${summary.examined} examined, '
      '${summary.attached} attached, ${summary.suggested} suggested, '
      '${summary.skippedExisting} already linked, '
      '${summary.relinks.length} on their dives from another source',
    );
    return summary;
  }

  /// Scans the dives of the last [pollLookback] with [state]'s albums and
  /// stamps the poll time. The same pipeline as a manual scan, so a run
  /// that fails part way leaves nothing a later run would not reconcile.
  Future<ConnectorScanSummary> poll({
    required ConnectedAccount account,
    required ConnectorScanState state,
  }) async {
    final until = _now();
    final (:start, :end) = ConnectorScanCore.pollRange(until, pollLookback);
    final dives = await _diveRepository.getDivesInRange(start, end);
    final albumIds = await state.albumIds();
    final includePartners = await state.includePartners();
    // A background job: its links are the app's, not the diver's.
    final summary = await ChangeLogScope.automatic(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.connectorPoll,
      body: () => scanDives(
        account: account,
        dives: dives,
        albumIds: albumIds,
        includePartners: includePartners,
      ),
    );
    await state.setLastPollAt(until);
    return summary;
  }

  /// See [ConnectorScanCore.prepareForDive]. [albumIds] and
  /// [includePartners] as for [scanDives].
  Future<List<PreparedMedia>> prepareForDive({
    required ConnectedAccount account,
    required Dive dive,
    List<String> albumIds = const [],
    bool includePartners = true,
    Iterable<domain.MediaItem> held = const [],
    Set<String> unlinked = const {},
  }) => prepareForDives(
    account: account,
    dives: [dive],
    albumIds: albumIds,
    includePartners: includePartners,
    held: held,
    unlinked: unlinked,
  );

  /// See [ConnectorScanCore.prepareForDives]: one read of the server for
  /// all of [dives] (a trip's), matched against them together. Photos on
  /// the dives already from another source are left out (issue #6293): see
  /// [ConnectorRelinkFinder.split], also for [held] and [unlinked].
  Future<List<PreparedMedia>> prepareForDives({
    required ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
    Iterable<domain.MediaItem> held = const [],
    Set<String> unlinked = const {},
  }) async {
    // A dive listed twice would make every photo of it fit "two" dives.
    final unique = {for (final dive in dives) dive.id: dive}.values.toList();
    final (:matched, :stillThere) = await _matched(
      account,
      [for (final dive in unique) ConnectorScanCore.boundsFor(dive)],
      ConnectorScanSummary(),
      albumIds: albumIds,
      includePartners: includePartners,
    );
    final split = await _relinkFinder.split(
      matched,
      accountId: account.id,
      stillThere: stillThere,
      held: held,
      unlinked: unlinked,
    );
    return _core.prepareForDives(split.fresh, dives: unique, account: account);
  }

  /// The row accepting [suggestion] would write, with the details Immich
  /// has for the asset (a suggestion keeps none, not even whether it is a
  /// video). Null when the server no longer has it.
  Future<PreparedMedia?> prepareSuggestion({
    required ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) async {
    final remoteAssetId = suggestion.remoteAssetId;
    if (remoteAssetId == null) return null;
    final api = await _clientFor(account);
    if (api == null) throw const ImmichNotSignedInException();
    final asset = await api.asset(remoteAssetId);
    if (asset == null) return null;
    return _core.prepareSuggestion(
      suggestion,
      account: account,
      asset: _toConnectorAsset(asset),
    );
  }

  /// Assets suggested already are matched too: the callers sort them out.
  /// Comes with the check of the photos the account's rows link to.
  Future<({List<MatchedAsset> matched, ConnectorAssetCheck stillThere})>
  _matched(
    ConnectedAccount account,
    List<DiveBounds> bounds,
    ConnectorScanSummary summary, {
    List<String> albumIds = const [],
    bool includePartners = true,
  }) async {
    if (bounds.isEmpty) {
      return (matched: const <MatchedAsset>[], stillThere: (_) async => true);
    }
    final api = await _clientFor(account);
    if (api == null) throw const ImmichNotSignedInException();
    final spans = ConnectorScanCore.mergeWindows(bounds);
    final assets = await _fetch(api, spans, albumIds, includePartners);
    final matched = await _core.match(
      [
        for (final asset in assets)
          if (inSpans(asset.takenAt, spans)) _toConnectorAsset(asset),
      ],
      bounds: bounds,
      summary: summary,
      skipSuggested: false,
    );
    return (
      matched: matched,
      stillThere: _assetCheck(api, {for (final asset in assets) asset.id}),
    );
  }

  /// Asks the server for an asset the scan has not [seen], once each. One
  /// that fails to answer is taken to have them all, and is not asked again.
  ConnectorAssetCheck _assetCheck(ImmichApiClient api, Set<String> seen) {
    final answers = <String, bool>{for (final id in seen) id: true};
    var answering = true;
    return (id) async {
      if (answers[id] case final known?) return known;
      if (!answering) return true;
      try {
        return answers[id] = await api.asset(id) != null;
      } on ImmichApiException catch (e) {
        answering = false;
        _log.warning('Immich photos not checked: ${e.kind.name}');
        return true;
      }
    };
  }

  /// The timeline near [spans] plus the assets of every shared album in the
  /// scanned range: albums others share, and the user's own shared albums,
  /// where buddies' additions are on no timeline the search reads. With
  /// [albumIds], only those albums in the scanned range.
  ///
  /// Immich's timeline search also returns the assets of partners who share
  /// their library with the user, when the user shows them in the timeline.
  /// Without [includePartners] those are left out, by owner.
  Future<Iterable<ImmichAsset>> _fetch(
    ImmichApiClient api,
    List<ConnectorScanSpan> spans,
    List<String> albumIds,
    bool includePartners,
  ) async {
    final byId = <String, ImmichAsset>{};
    void addAll(List<ImmichAsset> assets) {
      for (final asset in assets) {
        byId.putIfAbsent(asset.id, () => asset);
      }
    }

    final readTimeline = albumIds.isEmpty;
    final ownerId = readTimeline && !includePartners
        ? (await api.me()).id
        : null;
    final searches = widenedSearchSpans(spans);
    for (final span in readTimeline ? searches : const []) {
      final found = await api.searchByTakenRange(span.start, span.end);
      addAll([
        for (final asset in found)
          if (ownerId == null || (asset.ownerId ?? ownerId) == ownerId) asset,
      ]);
    }
    // One read per album over the whole scanned range: tight for one dive,
    // and no more than the album itself for a scan of every dive, unless
    // that is more than the page limit lets one read take.
    final after = spans.first.start.subtract(utcOffsetMargin);
    final before = spans.last.end.add(utcOffsetMargin);
    final albums = albumIds.isEmpty
        ? await _sharedAlbumIds(api, timelineRead: readTimeline)
        : albumIds;
    ImmichApiException? albumFailure;
    var albumsRead = 0;
    for (final albumId in albums) {
      // An album deleted or unshared meanwhile skips only that album.
      try {
        var truncated = false;
        final found = await api.albumAssets(
          albumId,
          after: after,
          before: before,
          onTruncated: () => truncated = true,
        );
        if (!truncated) {
          addAll(found);
        } else {
          // Too busy to read whole over the range within the page limit:
          // read again over the timeline's own bounded searches, which
          // lose nothing past the limit.
          for (final span in searches) {
            addAll(
              await api.albumAssets(
                albumId,
                after: span.start,
                before: span.end,
              ),
            );
          }
        }
        albumsRead++;
      } on ImmichApiException catch (e) {
        albumFailure ??= e;
        _log.warning('Immich album skipped: ${e.kind.name}');
      }
    }
    // Chosen albums are all such a scan reads: with none of them readable
    // it found nothing for a reason the diver must hear, not "0 linked".
    // A refused key or a server out of reach says so itself.
    if (!readTimeline && albumsRead == 0 && albumFailure != null) {
      throw switch (albumFailure.kind) {
        ImmichErrorKind.keyRejected ||
        ImmichErrorKind.unreachable => albumFailure,
        _ => const ImmichAlbumsUnreadableException(),
      };
    }
    return byId.values;
  }

  /// The ids of the shared albums the user sees. Once the timeline was
  /// read, a list the server refuses (a key without `album.read`) or fails
  /// to give reads as none: the timeline's matches still count.
  Future<List<String>> _sharedAlbumIds(
    ImmichApiClient api, {
    required bool timelineRead,
  }) async {
    try {
      return [for (final album in await api.albums()) album.id];
    } on ImmichApiException catch (e) {
      if (!timelineRead) rethrow;
      _log.warning('Immich shared albums not read: ${e.kind.name}');
      return const [];
    }
  }

  /// Whether [t] lies in one of [spans], which are sorted and disjoint
  /// ([ConnectorScanCore.mergeWindows]): a binary search, as a scan of a
  /// whole logbook checks every asset against thousands of spans.
  static bool inSpans(DateTime t, List<ConnectorScanSpan> spans) {
    var low = 0;
    var high = spans.length - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final span = spans[middle];
      if (t.isBefore(span.start)) {
        high = middle - 1;
      } else if (t.isAfter(span.end)) {
        low = middle + 1;
      } else {
        return true;
      }
    }
    return false;
  }

  /// The longest a merged search span grows. Dives a day apart overlap once
  /// widened, so a diver who dives daily would otherwise chain years into
  /// one search, which the client reads only so many pages of.
  static const Duration maxSearchSpan = Duration(days: 7);

  /// [spans] each widened by [utcOffsetMargin], then merged: dives on
  /// consecutive days overlap once widened, and one search reads them all
  /// instead of each reading its neighbour's hours again. A span that would
  /// pass [maxSearchSpan] starts a new one where the last ended, so no hour
  /// is read twice; one longer than that on its own (dives back to back for
  /// weeks, merged into one window) is read in parts of at most that.
  static List<ConnectorScanSpan> widenedSearchSpans(
    List<ConnectorScanSpan> spans,
  ) => [for (final span in _widened(spans)) ..._inParts(span)];

  /// [span] cut into consecutive parts of at most [maxSearchSpan].
  static Iterable<ConnectorScanSpan> _inParts(ConnectorScanSpan span) sync* {
    var start = span.start;
    while (span.end.difference(start) > maxSearchSpan) {
      final end = start.add(maxSearchSpan);
      yield (start: start, end: end);
      start = end;
    }
    yield (start: start, end: span.end);
  }

  static List<ConnectorScanSpan> _widened(List<ConnectorScanSpan> spans) {
    final merged = <ConnectorScanSpan>[];
    for (final span in spans) {
      final start = span.start.subtract(utcOffsetMargin);
      final end = span.end.add(utcOffsetMargin);
      final last = merged.isEmpty ? null : merged.last;
      if (last == null || start.isAfter(last.end)) {
        merged.add((start: start, end: end));
      } else if (!end.isAfter(last.end)) {
        // Read already.
      } else if (end.difference(last.start) <= maxSearchSpan) {
        merged[merged.length - 1] = (start: last.start, end: end);
      } else {
        merged.add((start: last.end, end: end));
      }
    }
    return merged;
  }

  static ConnectorAsset _toConnectorAsset(ImmichAsset asset) => ConnectorAsset(
    id: asset.id,
    isVideo: asset.isVideo,
    takenAt: asset.takenAt,
    fileName: asset.originalFileName.isEmpty ? null : asset.originalFileName,
    width: asset.width,
    height: asset.height,
    latitude: asset.latitude,
    longitude: asset.longitude,
    durationSeconds: asset.duration?.inSeconds,
  );
}
