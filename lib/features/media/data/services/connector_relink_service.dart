import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/connector_link_repository.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repair_log_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';

/// Relinks photos already on their dives to the connector assets a scan
/// found for them (issue #6293): the row stays, with everything the diver
/// put on it, and only its source changes.
class ConnectorRelinkService {
  ConnectorRelinkService({
    required MediaRepository mediaRepository,
    required void Function(String mediaId) enqueueUpload,
    ConnectorLinkRepository? links,
    MediaRepairLogRepository? log,
    LocalAssetCacheRepository? assetCache,
  }) : _mediaRepository = mediaRepository,
       _enqueueUpload = enqueueUpload,
       _links = links ?? ConnectorLinkRepository(),
       _repairLog = log,
       _assetCache = assetCache;

  final MediaRepository _mediaRepository;
  final void Function(String mediaId) _enqueueUpload;
  final ConnectorLinkRepository _links;
  final MediaRepairLogRepository? _repairLog;

  /// Holds which library asset a row was found as on this device: about the
  /// old source, so dropped for each row moved.
  final LocalAssetCacheRepository? _assetCache;

  static const _log = LoggerService('ConnectorRelinkService');
  static const _uuid = Uuid();

  /// Relinks [accepted] to [account]'s assets and returns how many moved: a
  /// row changed or an asset linked since the scan is left as it is. Files
  /// one History entry, the diver's.
  Future<int> apply(
    List<ConnectorRelink> accepted, {
    required ConnectedAccount account,
  }) async {
    if (accepted.isEmpty) return 0;
    final moved = await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.mediaRepair,
      body: () => _links.relink([
        for (final relink in accepted)
          (
            item: relink.item,
            accountId: account.id,
            remoteAssetId: relink.asset.id,
            fileName: relink.asset.fileName,
          ),
      ]),
    );
    final done = [
      for (final relink in accepted)
        if (moved.contains(relink.item.id)) relink,
    ];
    await _afterCommit(done);
    _log.info('Relinked ${done.length} of ${accepted.length} photos');
    return done.length;
  }

  /// What follows the write. The relink stands whatever happens here, so a
  /// failure is logged: reported as a failed relink it would invite a retry
  /// of what is done.
  Future<void> _afterCommit(List<ConnectorRelink> done) async {
    try {
      await _assetCache?.clearEntries([for (final r in done) r.item.id]);
      for (final relink in done) {
        // Suggested for other dives by an earlier scan: it has its place.
        await _mediaRepository.deleteSuggestionsForRemoteAsset(relink.asset.id);
      }
      final batchId = _uuid.v4();
      final now = DateTime.now();
      await _repairLog?.record([
        for (final relink in done)
          RepairLogEntry(
            id: _uuid.v4(),
            mediaId: relink.item.id,
            batchId: batchId,
            occurredAt: now,
            action: RepairLogAction.relink,
            oldValue:
                relink.item.platformAssetId ??
                relink.item.localPath ??
                relink.item.remoteAssetId ??
                relink.item.filePath,
            newValue: relink.asset.fileName ?? relink.asset.id,
            source: RepairLogSource.manual,
          ),
      ]);
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Relinked, but the clean-up after it failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
    for (final relink in done) {
      // As for a photo a scan attaches: the store keeps its thumbnail.
      if (relink.item.remoteThumbUploadedAt == null) {
        _enqueueUpload(relink.item.id);
      }
    }
  }
}
