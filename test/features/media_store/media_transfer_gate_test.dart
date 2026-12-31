import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/media_store/media_store_policies.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_gate.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

/// What may run over cellular data (design spec section 9, issue #5815).
void main() {
  late MediaStorePolicies policies;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    policies = MediaStorePolicies();
    await policies.setPhotosOnCellular(false);
    await policies.setVideosOnCellular(false);
  });

  MediaItem item({
    MediaType type = MediaType.photo,
    bool thumb = false,
    MediaSourceType source = MediaSourceType.platformGallery,
  }) => MediaItem(
    id: 'm',
    mediaType: type,
    sourceType: source,
    remoteThumbUploadedAt: thumb ? DateTime(2026) : null,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<WorkerGate> admit(
    String direction, {
    NetworkKind network = NetworkKind.cellular,
    MediaItem? media,
    bool caughtUp = true,
    Future<void> Function()? askForAccounts,
  }) =>
      MediaTransferGate(
        network: () async => network,
        mediaById: (_) async => media,
        policies: policies,
        caughtUp: () => caughtUp,
        askForAccounts: askForAccounts,
      ).admit(
        MediaTransferQueueEntry(
          id: 1,
          mediaId: 'm',
          direction: direction,
          objectKind: 'original',
          state: 'pending',
          attempts: 0,
          priority: 0,
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  test('offline stops everything, and wifi admits everything', () async {
    for (final direction in ['upload', 'delete', kRemovalDirection]) {
      expect(
        await admit(direction, network: NetworkKind.offline, media: item()),
        WorkerGate.stopDraining,
      );
      expect(
        await admit(direction, network: NetworkKind.unmetered, media: item()),
        WorkerGate.proceed,
      );
    }
  });

  test('an upload on cellular follows the setting for its kind', () async {
    final video = item(type: MediaType.video);
    expect(await admit('upload', media: item()), WorkerGate.deferEntry);
    expect(await admit('upload', media: video), WorkerGate.deferEntry);
    await policies.setPhotosOnCellular(true);
    expect(await admit('upload', media: item()), WorkerGate.proceed);
    expect(await admit('upload', media: video), WorkerGate.deferEntry);
    await policies.setVideosOnCellular(true);
    expect(await admit('upload', media: video), WorkerGate.proceed);
  });

  test('a thumbnail goes out over cellular only when photos may', () async {
    Future<bool> may(NetworkKind network) => MediaTransferGate(
      network: () async => network,
      mediaById: (_) async => null,
      policies: policies,
      caughtUp: () => true,
    ).maySendThumbnail();
    expect(await may(NetworkKind.unmetered), isTrue);
    expect(await may(NetworkKind.cellular), isFalse);
    expect(await may(NetworkKind.offline), isFalse);
    await policies.setPhotosOnCellular(true);
    expect(await may(NetworkKind.cellular), isTrue);
    expect(await may(NetworkKind.offline), isFalse);
  });

  // Until then the pipeline cannot tell whether this device can send it.
  test('an upload from a service waits for its accounts', () async {
    final photo = item(source: MediaSourceType.serviceConnector);
    var asked = 0;
    Future<WorkerGate> on(
      String direction,
      MediaItem? media, {
      NetworkKind network = NetworkKind.unmetered,
    }) => admit(
      direction,
      network: network,
      media: media,
      askForAccounts: () async => asked++,
    );
    expect(await on('upload', photo), WorkerGate.deferEntry);
    expect(asked, 1);
    expect(
      await on('upload', photo, network: NetworkKind.offline),
      WorkerGate.stopDraining,
    );
    // Nothing else waits with it.
    expect(await on('upload', item()), WorkerGate.proceed);
    expect(await on('upload', null), WorkerGate.proceed);
    expect(await on('delete', photo), WorkerGate.proceed);
    expect(asked, 1);
    // Loaded, it goes.
    expect(
      await admit('upload', network: NetworkKind.unmetered, media: photo),
      WorkerGate.proceed,
    );
  });

  test('a delete always runs on cellular', () async {
    expect(await admit('delete'), WorkerGate.proceed);
  });

  // Another device may have an item with the same bytes that this one has
  // not heard of yet.
  test('a removal waits until this device has caught up', () async {
    for (final network in [NetworkKind.unmetered, NetworkKind.cellular]) {
      expect(
        await admit(
          kRemovalDirection,
          network: network,
          media: item(thumb: true),
          caughtUp: false,
        ),
        WorkerGate.awaitSync,
      );
    }
    for (final direction in ['upload', 'delete']) {
      expect(
        await admit(
          direction,
          network: NetworkKind.unmetered,
          media: item(),
          caughtUp: false,
        ),
        WorkerGate.proceed,
      );
    }
  });

  test('a removal runs on cellular unless a thumbnail must go up', () async {
    expect(
      await admit(kRemovalDirection, media: item(thumb: true)),
      WorkerGate.proceed,
    );
    final video = item(type: MediaType.video);
    expect(await admit(kRemovalDirection, media: video), WorkerGate.deferEntry);
    await policies.setPhotosOnCellular(true);
    expect(await admit(kRemovalDirection, media: video), WorkerGate.proceed);
  });
}
