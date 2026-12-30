import 'package:submersion/core/services/media_store/media_store_policies.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

/// Whether a queue entry may run over the network there is now (design spec
/// section 9): offline halts the drain, and on cellular whatever the policy
/// does not allow waits.
class MediaTransferGate {
  const MediaTransferGate({
    required Future<NetworkKind> Function() network,
    required Future<MediaItem?> Function(String mediaId) mediaById,
    required MediaStorePolicies policies,
  }) : _network = network,
       _mediaById = mediaById,
       _policies = policies;

  final Future<NetworkKind> Function() _network;
  final Future<MediaItem?> Function(String mediaId) _mediaById;
  final MediaStorePolicies _policies;

  Future<WorkerGate> admit(MediaTransferQueueEntry entry) async =>
      switch (await _network()) {
        NetworkKind.offline => WorkerGate.stopDraining,
        NetworkKind.cellular when !await _allowedOnCellular(entry) =>
          WorkerGate.deferEntry,
        _ => WorkerGate.proceed,
      };

  Future<bool> _allowedOnCellular(MediaTransferQueueEntry entry) async {
    // Deletes are tiny API calls with no payload: exempt from the cellular
    // media policies, gated only by being online (orphan-prevention spec
    // 5.6).
    if (entry.direction == 'delete') return true;
    final item = await _mediaById(entry.mediaId);
    if (entry.direction == kRemovalDirection) {
      // A delete too, unless it has a thumbnail to send first.
      return item?.remoteThumbUploadedAt != null ||
          await _policies.photosOnCellular();
    }
    return item?.mediaType == MediaType.video
        ? _policies.videosOnCellular()
        : _policies.photosOnCellular();
  }
}
