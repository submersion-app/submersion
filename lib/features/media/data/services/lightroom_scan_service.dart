import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/core/services/lightroom/lightroom_models.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// Counters describing one Lightroom scan run.
typedef LightroomScanSummary = ConnectorScanSummary;

/// Matches Lightroom catalog assets to dives by capture time. Fetching is
/// Lightroom's; matching, dedup and the rows a match becomes are the
/// [ConnectorScanCore]'s.
class LightroomScanService {
  LightroomScanService({
    required LightroomApiClient api,
    required MediaRepository mediaRepository,
    required DiveRepository diveRepository,
    required void Function(String mediaId) enqueueUpload,
    EnrichmentService enrichmentService = const EnrichmentService(),
    DivePhotoMatcher matcher = const DivePhotoMatcher(),
    DateTime Function()? now,
  }) : _api = api,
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

  /// How far back [poll] looks for dives whose windows may have gained
  /// new Lightroom uploads. Old photos uploaded later than this are
  /// caught by a manual scan.
  static const Duration pollLookback = Duration(days: 90);

  final LightroomApiClient _api;
  final DiveRepository _diveRepository;
  final DateTime Function() _now;
  final ConnectorScanCore _core;
  final _log = LoggerService.forClass(LightroomScanService);

  /// See [ConnectorScanCore.mergeWindows].
  static List<ConnectorScanSpan> mergeWindows(List<DiveBounds> bounds) =>
      ConnectorScanCore.mergeWindows(bounds);

  /// Scans the catalog for assets matching [dives] and attaches or
  /// suggests them. Assets already linked or suggested (on any device;
  /// media rows sync) are skipped.
  Future<LightroomScanSummary> scanDives({
    required ConnectedAccount account,
    required List<Dive> dives,
    required LightroomConnectorState state,
  }) async {
    final summary = LightroomScanSummary();
    final matched = await _matched(
      account: account,
      bounds: [for (final dive in dives) ConnectorScanCore.boundsFor(dive)],
      state: state,
      summary: summary,
    );
    await _core.apply(matched, account: account, summary: summary);
    _log.info(
      'Lightroom scan: ${summary.examined} examined, '
      '${summary.attached} attached, ${summary.suggested} suggested, '
      '${summary.skippedExisting} already linked',
    );
    return summary;
  }

  /// The rows a scan of [dive] would attach, built and placed but not
  /// written, for a sitting on the dive that holds them until its Save
  /// (issue #4527); Save also queues their uploads. A scan of one dive
  /// only ever matches it confidently, so it suggests nothing. [dive] is
  /// the sitting's, whose profile and media clock place the rows.
  Future<({List<PreparedMedia> rows, LightroomScanSummary summary})>
  prepareForDive({
    required ConnectedAccount account,
    required Dive dive,
    required LightroomConnectorState state,
  }) => prepareForDives(account: account, dives: [dive], state: state);

  /// As [prepareForDive] for all of [dives] (a trip's) at once, matched
  /// against them together: see [ConnectorScanCore.prepareForDives].
  Future<({List<PreparedMedia> rows, LightroomScanSummary summary})>
  prepareForDives({
    required ConnectedAccount account,
    required List<Dive> dives,
    required LightroomConnectorState state,
  }) async {
    final summary = LightroomScanSummary();
    // A dive listed twice would make every photo of it fit "two" dives.
    final unique = {for (final dive in dives) dive.id: dive}.values.toList();
    final matched = await _matched(
      account: account,
      bounds: [for (final dive in unique) ConnectorScanCore.boundsFor(dive)],
      state: state,
      summary: summary,
      skipSuggested: false,
    );
    final rows = await _core.prepareForDives(
      matched,
      dives: unique,
      account: account,
    );
    summary.attached = rows.length;
    return (rows: rows, summary: summary);
  }

  /// The catalog assets [bounds] may take, each with its match: fetched for
  /// their windows (or from the chosen albums), once each, skipping those
  /// with no capture time and those already linked or suggested (on any
  /// device; media rows sync). [summary] counts what was skipped.
  Future<List<(ConnectorAsset, TimestampMatch)>> _matched({
    required ConnectedAccount account,
    required List<DiveBounds> bounds,
    required LightroomConnectorState state,
    required LightroomScanSummary summary,
    bool skipSuggested = true,
  }) async {
    final catalogId = account.accountIdentifier;
    if (catalogId == null || bounds.isEmpty) return const [];
    final spans = mergeWindows(bounds);
    final albumIds = await state.albumIds();

    final assets = albumIds.isEmpty
        ? await _fetchCatalogAssets(catalogId, spans)
        : await _fetchAlbumAssets(catalogId, albumIds);
    return _core.match(
      assets.map(_toConnectorAsset),
      bounds: bounds,
      summary: summary,
      skipSuggested: skipSuggested,
    );
  }

  static ConnectorAsset _toConnectorAsset(LightroomAsset asset) =>
      ConnectorAsset(
        id: asset.id,
        isVideo: asset.isVideo,
        takenAt: asset.captureDate,
        fileName: asset.fileName,
        latitude: asset.latitude,
        longitude: asset.longitude,
        durationSeconds: asset.videoDurationSeconds,
      );

  /// Scans dives from the last [pollLookback] and stamps the poll time.
  /// Runs the same pipeline as a manual scan, so a failure mid-way leaves
  /// no partial state that a re-run would not reconcile (dedup).
  Future<LightroomScanSummary> poll({
    required ConnectedAccount account,
    required LightroomConnectorState state,
  }) async {
    final until = _now();
    final (:start, :end) = ConnectorScanCore.pollRange(until, pollLookback);
    final dives = await _diveRepository.getDivesInRange(start, end);
    final summary = await scanDives(
      account: account,
      dives: dives,
      state: state,
    );
    await state.setLastPollAt(until);
    return summary;
  }

  /// See [ConnectorScanCore.prepareSuggestion].
  Future<PreparedMedia?> prepareSuggestion({
    required ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) => _core.prepareSuggestion(suggestion, account: account);

  /// See [ConnectorScanCore.confirmSuggestion].
  Future<void> confirmSuggestion({
    required ConnectedAccount account,
    required domain.PendingPhotoSuggestion suggestion,
  }) => _core.confirmSuggestion(account: account, suggestion: suggestion);

  Future<List<LightroomAsset>> _fetchCatalogAssets(
    String catalogId,
    List<({DateTime start, DateTime end})> spans,
  ) async {
    final assets = <LightroomAsset>[];
    for (final span in spans) {
      // captured_after/captured_before are mutually exclusive on the assets
      // endpoint, so query the lower bound only and page `next`. Adobe lists
      // assets coarsely oldest-first (ascending by day, unordered within a
      // day), so querying captured_after=window start puts the window's assets
      // on the first pages; page until an entire page falls past the window end
      // (see the per-page stop below) rather than trusting a strict order.
      _log.info(
        '[LR-SCAN] span ${span.start.toIso8601String()} .. '
        '${span.end.toIso8601String()} '
        '(query captured_after=${span.start.toIso8601String()})',
      );
      String? next;
      var reachedEnd = false;
      var pageNum = 0;
      do {
        final page = await _api.listAssets(
          catalogId,
          capturedAfter: span.start,
          nextUrl: next,
        );
        pageNum++;
        // Per-page detail (including capture timestamps) is verbose and would
        // flood logs on large catalogs -- keep it at debug; the span and
        // summary lines below stay at info.
        _log.debug(
          '[LR-SCAN] page $pageNum: got=${page.assets.length} '
          'firstDates=[${page.assets.take(4).map((a) => a.captureDate?.toIso8601String() ?? 'null').join(' | ')}] '
          'lastDate=${page.assets.isEmpty ? 'n/a' : page.assets.last.captureDate?.toIso8601String()} '
          'hasNext=${page.nextUrl != null}',
        );
        var sawWithinWindow = false;
        for (final asset in page.assets) {
          final captureDate = asset.captureDate;
          if (captureDate == null) {
            // The catalog path is capture-date filtered so nulls should not
            // surface, but keep any that slip through for summary accounting.
            // They cannot fall in a window and must not drive the stop below.
            assets.add(asset);
            continue;
          }
          if (captureDate.isAfter(span.end)) {
            // Past the window end. The endpoint orders assets only coarsely
            // (ascending by day, unordered within a day), so a later asset on
            // this same page can still sit inside the window -- skip this one
            // but keep scanning the rest of the page rather than stopping.
            continue;
          }
          // captured_after already bounds the low end, so this is in-window.
          assets.add(asset);
          sawWithinWindow = true;
        }
        // Stop only once an entire page falls beyond the window end: pages run
        // coarsely oldest-first, so once none of a page's assets reach back
        // into the window, no later page will either. Stopping on the first
        // past-end asset (the previous behaviour) dropped in-window assets that
        // trailed an out-of-window one within the same page.
        reachedEnd = page.assets.isNotEmpty && !sawWithinWindow;
        next = reachedEnd ? null : page.nextUrl;
      } while (next != null);
      if (reachedEnd) {
        _log.info('[LR-SCAN] early-stop fired (asset newer than window end)');
      }
    }
    _log.info('[LR-SCAN] total collected within windows=${assets.length}');
    return assets;
  }

  Future<List<LightroomAsset>> _fetchAlbumAssets(
    String catalogId,
    List<String> albumIds,
  ) async {
    final assets = <LightroomAsset>[];
    for (final albumId in albumIds) {
      String? next;
      do {
        final page = await _api.listAlbumAssets(
          catalogId,
          albumId,
          nextUrl: next,
        );
        assets.addAll(page.assets);
        next = page.nextUrl;
      } while (next != null);
    }
    return assets;
  }
}
