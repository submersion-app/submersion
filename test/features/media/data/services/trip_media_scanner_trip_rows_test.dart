import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';

/// The trip Scan with photos on the trip itself (issue #1746): a trip with
/// no dives still scans, and a stored trip photo that now falls in a dive's
/// window is offered as a move rather than as new.
class _Picker implements PhotoPickerService {
  _Picker(this.assets);

  final List<AssetInfo> assets;

  @override
  Future<List<AssetInfo>> getAssetsInDateRange(DateTime s, DateTime e) async =>
      assets;
  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      PhotoPermissionStatus.authorized;
  @override
  Future<PhotoPermissionStatus> checkPermission() async =>
      PhotoPermissionStatus.authorized;
  @override
  Future<PhotoPermissionStatus> currentPermission() => checkPermission();
  @override
  Future<Uint8List?> getThumbnail(String assetId, {int size = 200}) async =>
      null;
  @override
  Future<Uint8List?> getFileBytes(String assetId) async => null;
  @override
  Future<String?> getFilePath(String assetId) async => null;
  @override
  Future<MediaSourceMetadata?> getAssetMetadata(String assetId) async => null;
  @override
  bool get supportsGalleryBrowsing => true;
}

AssetInfo _asset(String id, DateTime at) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: at,
  width: 300,
  height: 200,
);

MediaItem _tripRow(String id, DateTime at) => MediaItem(
  id: id,
  tripId: 'T',
  platformAssetId: id,
  mediaType: MediaType.photo,
  takenAt: at,
  createdAt: at,
  updatedAt: at,
);

void main() {
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 4, 12, 10),
    entryTime: DateTime.utc(2026, 4, 12, 10),
    exitTime: DateTime.utc(2026, 4, 12, 11),
  );

  Future<ScanResult?> scan({
    required List<Dive> dives,
    required List<AssetInfo> assets,
    List<MediaItem> linked = const [],
  }) => TripMediaScanner.scanGalleryForTrip(
    dives: dives,
    tripStartDate: DateTime.utc(2026, 4, 11),
    tripEndDate: DateTime.utc(2026, 4, 14),
    linked: linked,
    linkedGalleryAssets: const LinkedGalleryAssets(),
    photoPickerService: _Picker(assets),
    assetMetadataResolver: (_) async => null,
  );

  test('a trip with no dives puts every photo in unmatched', () async {
    final result = await scan(
      dives: const [],
      assets: [
        _asset('a', DateTime(2026, 4, 12, 19)),
        _asset('b', DateTime(2026, 4, 13, 8)),
      ],
    );

    expect(result!.matchedByDive, isEmpty);
    expect(result.unmatched.map((a) => a.id), unorderedEquals(['a', 'b']));
    expect(result.tripHasDives, isFalse);
  });

  test("a stored trip row inside a dive's window is movable, not new", () {
    return scan(
      dives: [dive],
      assets: [_asset('in-dive', DateTime(2026, 4, 12, 10, 20))],
      linked: [_tripRow('in-dive', DateTime.utc(2026, 4, 12, 10, 20))],
    ).then((result) {
      expect(result!.totalNewPhotos, 0);
      expect(result.movable[dive]!.single.id, 'in-dive');
      expect(result.tripHasDives, isTrue);
    });
  });

  test('a stored trip row outside every window is filtered as linked', () {
    return scan(
      dives: [dive],
      assets: [_asset('dinner', DateTime(2026, 4, 12, 19))],
      linked: [_tripRow('dinner', DateTime.utc(2026, 4, 12, 19))],
    ).then((result) {
      expect(result!.totalNewPhotos, 0);
      expect(result.movable, isEmpty);
      expect(result.alreadyLinkedCount, 1);
    });
  });
}
