import 'package:submersion/core/services/media_store/media_store_policies.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

/// Whether a queue entry may run now (design spec section 9): offline halts
/// the drain, on cellular whatever the policy does not allow waits, a removal
/// waits until this device has caught up with its peers, and an upload from a
/// connected service until its accounts have loaded.
class MediaTransferGate {
  const MediaTransferGate({
    required Future<NetworkKind> Function() network,
    required Future<MediaItem?> Function(String mediaId) mediaById,
    required MediaStorePolicies policies,
    required bool Function() caughtUp,
    Future<void> Function()? askForAccounts,
  }) : _network = network,
       _mediaById = mediaById,
       _policies = policies,
       _caughtUp = caughtUp,
       _askForAccounts = askForAccounts;

  final Future<NetworkKind> Function() _network;
  final Future<MediaItem?> Function(String mediaId) _mediaById;
  final MediaStorePolicies _policies;

  /// Whether this device knows every item its peers have
  /// (`OrphanDeletePolicy.deletesAllowed`).
  final bool Function() _caughtUp;

  /// Asks for the connected services' accounts again; null once they have
  /// loaded.
  final Future<void> Function()? _askForAccounts;

  Future<WorkerGate> admit(MediaTransferQueueEntry entry) async {
    final network = await _network();
    if (network == NetworkKind.offline) return WorkerGate.stopDraining;
    // Another device may have added an item with the same bytes, or turned
    // the switch off (issue #5815).
    if (entry.direction == kRemovalDirection && !_caughtUp()) {
      return WorkerGate.awaitSync;
    }
    // Whether this device can send it is not known yet, and the pipeline
    // would take that for a no and finish the row (issue #6292).
    if (_askForAccounts case final ask? when await _isFromService(entry)) {
      await ask();
      return WorkerGate.deferEntry;
    }
    return network == NetworkKind.cellular && !await _allowedOnCellular(entry)
        ? WorkerGate.deferEntry
        : WorkerGate.proceed;
  }

  Future<bool> _isFromService(MediaTransferQueueEntry entry) async =>
      entry.direction != 'delete' &&
      (await _mediaById(entry.mediaId))?.sourceType ==
          MediaSourceType.serviceConnector;

  /// Whether a thumbnail may be sent now: what a removal asks when it finds
  /// one it has to make missing from the store.
  Future<bool> maySendThumbnail() async => switch (await _network()) {
    NetworkKind.offline => false,
    NetworkKind.cellular => await _policies.photosOnCellular(),
    NetworkKind.unmetered => true,
  };

  Future<bool> _allowedOnCellular(MediaTransferQueueEntry entry) async {
    // Deletes are tiny API calls with no payload: exempt from the cellular
    // media policies, gated only by being online (orphan-prevention spec
    // 5.6).
    if (entry.direction == 'delete') return true;
    final item = await _mediaById(entry.mediaId);
    if (entry.direction == kRemovalDirection) {
      // A delete too, unless it has a thumbnail to send first. One on record
      // but gone from the store is for the removal to find.
      return item?.remoteThumbUploadedAt != null ||
          await _policies.photosOnCellular();
    }
    return item?.mediaType == MediaType.video
        ? _policies.videosOnCellular()
        : _policies.photosOnCellular();
  }
}
