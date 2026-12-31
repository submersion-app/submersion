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
    this.albumRetryDelay = const Duration(seconds: 2),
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

  /// The pause before a request for albums that found the server out of
  /// reach is made once more, for a connection that only changed networks.
  final Duration albumRetryDelay;

  /// How many albums in a row may fail before a scan takes it for the
  /// server's failure, not each album's own: without an answer from a server
  /// that answers otherwise, or with an error of a server that fails on more
  /// than its albums.
  static const int maxFailedInARow = 3;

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
  ///
  /// One whose reads ended early ([ConnectorScanSummary.stoppedBy]) links
  /// what it had read, then fails without the stamp: the next start checks
  /// again, instead of leaving the unread albums until the check is due.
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
    if (summary.stoppedBy case final failure?) throw failure;
    await state.setLastPollAt(until);
    return summary;
  }

  /// See [ConnectorScanCore.prepareForDive]. [albumIds] and
  /// [includePartners] as for [scanDives], [summary] as for
  /// [prepareForDives].
  Future<List<PreparedMedia>> prepareForDive({
    required ConnectedAccount account,
    required Dive dive,
    List<String> albumIds = const [],
    bool includePartners = true,
    Iterable<domain.MediaItem> held = const [],
    Set<String> unlinked = const {},
    ConnectorScanSummary? summary,
  }) => prepareForDives(
    account: account,
    dives: [dive],
    albumIds: albumIds,
    includePartners: includePartners,
    held: held,
    unlinked: unlinked,
    summary: summary,
  );

  /// See [ConnectorScanCore.prepareForDives]: one read of the server for
  /// all of [dives] (a trip's), matched against them together. Photos on
  /// the dives already from another source are left out (issue #6293): see
  /// [ConnectorRelinkFinder.split], also for [held] and [unlinked].
  /// [summary], when given, counts what was read, and which albums were not.
  Future<List<PreparedMedia>> prepareForDives({
    required ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
    Iterable<domain.MediaItem> held = const [],
    Set<String> unlinked = const {},
    ConnectorScanSummary? summary,
  }) async {
    // A dive listed twice would make every photo of it fit "two" dives.
    final unique = {for (final dive in dives) dive.id: dive}.values.toList();
    final (:matched, :stillThere) = await _matched(
      account,
      [for (final dive in unique) ConnectorScanCore.boundsFor(dive)],
      summary ?? ConnectorScanSummary(),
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
    final assets = await _fetch(api, spans, albumIds, includePartners, summary);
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
      stillThere: _assetCheck(
        api,
        seen: {for (final asset in assets) asset.id},
        // Lost while its albums were read: every photo would cost a wait.
        answering: summary.stoppedBy == null,
      ),
    );
  }

  /// Asks the server for an asset the scan has not [seen], once each. One
  /// that fails to answer is taken to have them all, and is not asked again.
  /// Nor is one that is not [answering] to begin with.
  ConnectorAssetCheck _assetCheck(
    ImmichApiClient api, {
    required Set<String> seen,
    required bool answering,
  }) {
    final answers = <String, bool>{for (final id in seen) id: true};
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
  ///
  /// [summary] is told of the albums that should have been read and were
  /// not.
  Future<Iterable<ImmichAsset>> _fetch(
    ImmichApiClient api,
    List<ConnectorScanSpan> spans,
    List<String> albumIds,
    bool includePartners,
    ConnectorScanSummary summary,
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
        ? await _sharedAlbumIds(api, summary)
        : albumIds;
    await _readAlbums(
      albums,
      read: (albumId, onPart) async {
        // Whether the range was read whole, not up to the page limit.
        Future<bool> readWhole(DateTime after, DateTime before) async {
          var whole = true;
          await _onceMore(
            () => api.albumAssets(
              albumId,
              after: after,
              before: before,
              onTruncated: () => whole = false,
              onPage: (page) {
                addAll(page);
                onPart();
              },
            ),
          );
          return whole;
        }

        if (await readWhole(after, before)) return;
        // Too busy to read whole over the range within the page limit:
        // read again over the timeline's own bounded searches, which
        // lose nothing past the limit.
        for (final span in searches) {
          await readWhole(span.start, span.end);
        }
      },
      serverFailure: () => _serverFailure(api),
      summary: summary,
      chosen: !readTimeline,
    );
    return byId.values;
  }

  /// Reads each of [albumIds] with [read], which reports each part it gets.
  /// An album gone from the server (deleted, or no longer shared) is
  /// skipped, and one the server fails on is counted in [summary], what it
  /// gave before that kept. A refused key or a lost server ends the reads
  /// there: each album after it would only fail the same way (issue #6299).
  ///
  /// One album's search can take longer than a request waits, or break on
  /// that album alone, and must not hide every album after it. So a failure
  /// is the server's only when [serverFailure], which asks it for something
  /// else, bears that out:
  /// - no answer: when the server gives none there either, or after
  ///   [maxFailedInARow] albums whatever it says, as each is a long wait;
  /// - an error of the server's: when it fails there too, after
  ///   [maxFailedInARow] albums. Fewer may be those albums' own, on a server
  ///   whose other endpoint is broken.
  ///
  /// [chosen] albums are all such a scan reads: with none of them readable
  /// it found nothing for a reason the diver must hear, not "0 linked".
  Future<void> _readAlbums(
    List<String> albumIds, {
    required Future<void> Function(String albumId, void Function() onPart) read,
    required Future<ImmichApiException?> Function() serverFailure,
    required ConnectorScanSummary summary,
    required bool chosen,
  }) async {
    final failures = <ImmichApiException>[];
    var albumsRead = 0;
    var partlyRead = 0;
    var gone = 0;
    // Albums in a row the server gave no answer for, and failed on at all.
    var unanswered = 0;
    var failed = 0;

    Future<bool> serverLost(ImmichApiException e) async {
      if (e.kind == ImmichErrorKind.keyRejected) return true;
      if (unanswered >= maxFailedInARow) return true;
      final manyFailed = failed >= maxFailedInARow;
      if (!_outOfReach(e) && !manyFailed) return false;
      final failure = await serverFailure();
      return failure != null && (manyFailed || _outOfReach(failure));
    }

    for (final albumId in albumIds) {
      var gotPart = false;
      try {
        await read(albumId, () => gotPart = true);
        albumsRead++;
        unanswered = failed = 0;
      } on ImmichApiException catch (e) {
        failures.add(e);
        if (gotPart) {
          partlyRead++;
          // The search did answer.
          unanswered = failed = 0;
        } else if (e.kind == ImmichErrorKind.tooOld) {
          gone++;
        }
        unanswered = _outOfReach(e) ? unanswered + 1 : 0;
        failed = _serverFailed(e) ? failed + 1 : 0;
        if (await serverLost(e)) {
          summary.stoppedBy = e;
          break;
        }
      }
    }
    if (failures.isEmpty) return;
    final unread = albumIds.length - albumsRead - gone;
    summary.albumsNotRead += unread;
    // One line for them all: a library can share a thousand albums.
    _log.warning(
      'Immich albums: $albumsRead of ${albumIds.length} read, $gone gone, '
      '$unread not read '
      '(${{for (final e in failures) _failureName(e)}.join(', ')})'
      '${summary.stoppedBy == null ? '' : ', stopped early'}',
    );
    if (!chosen || albumsRead > 0) return;
    // A refused key or a failing server says so itself: an album it failed
    // on is no bad choice.
    final failure =
        summary.stoppedBy ??
        failures.where(_serverFailed).firstOrNull ??
        const ImmichAlbumsUnreadableException();
    // What one of them gave before it failed is still worth linking.
    if (partlyRead == 0) throw failure;
    summary.stoppedBy = failure;
  }

  /// The ids of the shared albums the user sees, read after the timeline,
  /// whose matches count without them. A list the key may not read (403: it
  /// lacks `album.read`) or the server does not have reads as none. One it
  /// fails to give, or refuses the key itself for (401: revoked since the
  /// timeline was read), does too, and [summary] says so.
  Future<List<String>> _sharedAlbumIds(
    ImmichApiClient api,
    ConnectorScanSummary summary,
  ) async {
    try {
      return [for (final album in await _onceMore(api.albums)) album.id];
    } on ImmichApiException catch (e) {
      _log.warning('Immich shared albums not read: ${_failureName(e)}');
      if (e.statusCode != 403 && e.kind != ImmichErrorKind.tooOld) {
        summary
          ..albumListNotRead = true
          ..stoppedBy = e;
      }
      return const [];
    }
  }

  /// [request], made once more after [albumRetryDelay] when it finds the
  /// server out of reach.
  Future<T> _onceMore<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ImmichApiException catch (e) {
      if (!_outOfReach(e)) rethrow;
    }
    await Future<void>.delayed(albumRetryDelay);
    return request();
  }

  /// How the server fails on a request that has nothing to do with albums,
  /// or null when it works. A refusal is a working answer (a key without
  /// `user.read`).
  Future<ImmichApiException?> _serverFailure(ImmichApiClient api) async {
    try {
      await api.me();
      return null;
    } on ImmichApiException catch (e) {
      return _serverFailed(e) ? e : null;
    }
  }

  /// Whether [e] says the server is not there: no answer, or a proxy in
  /// front of it answering that it has none (502 to 504).
  static bool _outOfReach(ImmichApiException e) =>
      e.kind == ImmichErrorKind.unreachable ||
      const {502, 503, 504}.contains(e.statusCode);

  /// Whether [e] may be the server's failure, not the request's: out of
  /// reach, or an error of its own (5xx).
  static bool _serverFailed(ImmichApiException e) =>
      _outOfReach(e) || (e.statusCode ?? 0) >= 500;

  static String _failureName(ImmichApiException e) => switch (e.statusCode) {
    final code? => '${e.kind.name} $code',
    null => e.kind.name,
  };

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
