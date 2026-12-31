import 'package:submersion/core/services/media_store/media_store_policies.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

/// Whether a queue entry may run now (design spec section 9): offline halts
/// the drain, on cellular whatever the policy does not allow waits, and a
/// removal waits until this device has caught up with its peers.
class MediaTransferGate {
  const MediaTransferGate({
    required Future<NetworkKind> Function() network,
    required Future<MediaItem?> Function(String mediaId) mediaById,
    required MediaStorePolicies policies,
    required bool Function() caughtUp,
  }) : _network = network,
       _mediaById = mediaById,
       _policies = policies,
       _caughtUp = caughtUp;

  final Future<NetworkKind> Function() _network;
  final Future<MediaItem?> Function(String mediaId) _mediaById;
  final MediaStorePolicies _policies;

  /// Whether this device knows every item its peers have
  /// (`OrphanDeletePolicy.deletesAllowed`).
  final bool Function() _caughtUp;

  Future<WorkerGate> admit(MediaTransferQueueEntry entry) async =>
      switch (await _network()) {
        NetworkKind.offline => WorkerGate.stopDraining,
        // Another device may have added an item with the same bytes, or
        // turned the switch off (issue #5815).
        _ when entry.direction == kRemovalDirection && !_caughtUp() =>
          WorkerGate.awaitSync,
        NetworkKind.cellular when !await _allowedOnCellular(entry) =>
          WorkerGate.deferEntry,
        _ => WorkerGate.proceed,
      };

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
