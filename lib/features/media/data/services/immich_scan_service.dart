import 'dart:async';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// No Immich client for an account: this device has no key for it, or the
/// row has no usable server URL.
class ImmichNotSignedInException implements Exception {
  const ImmichNotSignedInException();
}

/// Matches the assets on an Immich server to dives by capture time: the
/// user's own timeline plus every album shared with the user. Matching,
/// dedup and the rows a match becomes are the [ConnectorScanCore]'s.
class ImmichScanService {
  ImmichScanService({
    required Future<ImmichApiClient?> Function(ConnectedAccount account)
    clientFor,
    required MediaRepository mediaRepository,
    required DiveRepository diveRepository,
    required void Function(String mediaId) enqueueUpload,
    EnrichmentService enrichmentService = const EnrichmentService(),
    DivePhotoMatcher matcher = const DivePhotoMatcher(),
    DateTime Function()? now,
  }) : _clientFor = clientFor,
       _core = ConnectorScanCore(
         mediaRepository: mediaRepository,
         diveRepository: diveRepository,
         enqueueUpload: enqueueUpload,
         enrichmentService: enrichmentService,
         matcher: matcher,
         now: now,
       );

  /// Immich searches on the real UTC instant, but capture times here are
  /// wall clock stored as UTC. UTC offsets run from -12 h to +14 h, so a
  /// query widened by 14 h each side holds every asset whose wall clock
  /// falls in the window; [ImmichAsset.takenAt] then filters exactly.
  static const Duration utcOffsetMargin = Duration(hours: 14);

  final Future<ImmichApiClient?> Function(ConnectedAccount account) _clientFor;
  final ConnectorScanCore _core;
  final _log = LoggerService.forClass(ImmichScanService);

  /// The scan running per account id. Scans of one account run one after
  /// the other: each reads the assets already linked before it writes, so
  /// two at once would both attach the same asset.
  final _running = <String, Future<void>>{};

  /// Scans the server for assets taken during [dives] and attaches or
  /// suggests them. Assets already linked or suggested are skipped. A scan
  /// of an account that is already scanning waits for that one to end.
  Future<ConnectorScanSummary> scanDives({
    required ConnectedAccount account,
    required List<Dive> dives,
  }) async {
    final previous = _running[account.id];
    final done = Completer<void>();
    final current = done.future;
    _running[account.id] = current;
    try {
      if (previous != null) await previous;
      return await _scan(account, dives);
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
  ) async {
    final summary = ConnectorScanSummary();
    final matched = await _matched(account, [
      for (final dive in dives) ConnectorScanCore.boundsFor(dive),
    ], summary);
    await _core.apply(matched, account: account, summary: summary);
    _log.info(
      'Immich scan: ${summary.examined} examined, '
      '${summary.attached} attached, ${summary.suggested} suggested, '
      '${summary.skippedExisting} already linked',
    );
    return summary;
  }

  /// The rows a scan of [dive] would attach, built and placed but not
  /// written, for a sitting on the dive that holds them until its Save
  /// (issue #4527). See [ConnectorScanCore.prepareForDive].
  Future<List<PreparedMedia>> prepareForDive({
    required ConnectedAccount account,
    required Dive dive,
  }) async {
    final matched = await _matched(account, [
      ConnectorScanCore.boundsFor(dive),
    ], ConnectorScanSummary());
    return _core.prepareForDive(matched, dive: dive, account: account);
  }

  Future<List<(ConnectorAsset, TimestampMatch)>> _matched(
    ConnectedAccount account,
    List<DiveBounds> bounds,
    ConnectorScanSummary summary,
  ) async {
    if (bounds.isEmpty) return const [];
    final api = await _clientFor(account);
    if (api == null) throw const ImmichNotSignedInException();
    final spans = ConnectorScanCore.mergeWindows(bounds);
    final assets = await _fetch(api, spans);
    bool inSpan(ImmichAsset a) => spans.any(
      (s) => !a.takenAt.isBefore(s.start) && !a.takenAt.isAfter(s.end),
    );
    return _core.match(
      [
        for (final asset in assets)
          if (inSpan(asset)) _toConnectorAsset(asset),
      ],
      bounds: bounds,
      summary: summary,
    );
  }

  /// The user's own assets near [spans], plus every asset of the albums
  /// others shared with the user, each once.
  Future<Iterable<ImmichAsset>> _fetch(
    ImmichApiClient api,
    List<ConnectorScanSpan> spans,
  ) async {
    final byId = <String, ImmichAsset>{};
    void addAll(List<ImmichAsset> assets) {
      for (final asset in assets) {
        byId.putIfAbsent(asset.id, () => asset);
      }
    }

    for (final span in spans) {
      addAll(
        await api.searchByTakenRange(
          span.start.subtract(utcOffsetMargin),
          span.end.add(utcOffsetMargin),
        ),
      );
    }
    // The search covers the user's own assets, those in the user's own
    // albums included. Albums of others need reading one by one.
    final me = await api.me();
    for (final album in await api.albums()) {
      if (album.ownerId == me.id) continue;
      // One album deleted or unshared since the list was read skips that
      // album, not the scan.
      try {
        addAll(await api.albumAssets(album.id));
      } on ImmichApiException catch (e) {
        _log.warning('Immich album skipped: ${e.kind.name}');
      }
    }
    return byId.values;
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
