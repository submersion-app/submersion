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

/// No key on this device, or no usable server URL.
class ImmichNotSignedInException implements Exception {
  const ImmichNotSignedInException();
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

  /// Immich searches on the UTC instant; capture times here are wall clock
  /// stored as UTC. Offsets run from -12 h to +14 h, so 14 h each side
  /// catches every asset; [ImmichAsset.takenAt] then filters exactly.
  static const Duration utcOffsetMargin = Duration(hours: 14);

  final Future<ImmichApiClient?> Function(ConnectedAccount account) _clientFor;
  final ConnectorScanCore _core;
  final _log = LoggerService.forClass(ImmichScanService);

  /// Running scan per account id. Scans of one account run in sequence, or
  /// two would both attach the same asset.
  final _running = <String, Future<void>>{};

  /// Attaches or suggests assets taken during [dives]. Waits for a running
  /// scan of the same account.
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

  /// See [ConnectorScanCore.prepareForDive].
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

  /// Own assets near [spans] plus all assets of albums others share.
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
    // The search covers only the user's own assets; read others' albums.
    final me = await api.me();
    for (final album in await api.albums()) {
      if (album.ownerId == me.id) continue;
      // An album deleted or unshared meanwhile skips only that album.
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
