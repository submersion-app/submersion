import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';

AssetInfo _asset(String id, DateTime createdAt) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: createdAt,
  width: 1920,
  height: 1080,
);

class _Picker implements PhotoPickerService {
  _Picker(this.assets, {this.supportsGalleryBrowsing = true});

  final List<AssetInfo> assets;

  @override
  final bool supportsGalleryBrowsing;

  @override
  Future<PhotoPermissionStatus> currentPermission() => checkPermission();

  @override
  Future<PhotoPermissionStatus> checkPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<List<AssetInfo>> getAssetsInDateRange(
    DateTime start,
    DateTime end,
  ) async => assets;

  @override
  Future<Uint8List?> getThumbnail(String assetId, {int size = 200}) async =>
      null;

  @override
  Future<Uint8List?> getFileBytes(String assetId) async => null;

  @override
  Future<String?> getFilePath(String assetId) async => null;

  @override
  Future<MediaSourceMetadata?> getAssetMetadata(String assetId) async => null;
}

Dive _dive(String id, DateTime entry, DateTime exit) =>
    Dive(id: id, dateTime: entry, entryTime: entry, exitTime: exit);

void main() {
  // Two dives half an hour apart: dive A's 60-minute post-buffer reaches
  // 15:30, well into dive B.
  final diveA = _dive(
    'A',
    DateTime.utc(2025, 12, 24, 13, 49),
    DateTime.utc(2025, 12, 24, 14, 30),
  );
  final diveB = _dive(
    'B',
    DateTime.utc(2025, 12, 24, 15),
    DateTime.utc(2025, 12, 24, 15, 42),
  );
  final gallery = [
    _asset('during-a', DateTime(2025, 12, 24, 14)),
    _asset('after-a', DateTime(2025, 12, 24, 14, 40)),
    _asset('before-b', DateTime(2025, 12, 24, 14, 52)),
    _asset('during-b', DateTime(2025, 12, 24, 15, 10)),
    _asset('late-b', DateTime(2025, 12, 24, 15, 29)),
  ];

  group('scanGalleryForDive with neighbouring dives (#5355)', () {
    test('leaves out the photos that belong to the next dive', () async {
      final result = await TripMediaScanner.scanGalleryForDive(
        dive: diveA,
        neighbours: [diveB],
        linked: const [],
        linkedGalleryAssets: const LinkedGalleryAssets(),
        photoPickerService: _Picker(gallery),
      );

      expect(result!.map((a) => a.id).toSet(), {'during-a', 'after-a'});
    });

    test('leaves out the photos that belong to the previous dive', () async {
      final result = await TripMediaScanner.scanGalleryForDive(
        dive: diveB,
        neighbours: [diveA],
        linked: const [],
        linkedGalleryAssets: const LinkedGalleryAssets(),
        photoPickerService: _Picker(gallery),
      );

      expect(result!.map((a) => a.id).toSet(), {
        'before-b',
        'during-b',
        'late-b',
      });
    });

    test('ignores the scanned dive itself among the neighbours', () async {
      final result = await TripMediaScanner.scanGalleryForDive(
        dive: diveA,
        neighbours: [diveA, diveB],
        linked: const [],
        linkedGalleryAssets: const LinkedGalleryAssets(),
        photoPickerService: _Picker(gallery),
      );

      expect(result!.map((a) => a.id).toSet(), {'during-a', 'after-a'});
    });

    test('keeps every pick from a file dialog, which is the diver choosing '
        'the files for this dive', () async {
      final result = await TripMediaScanner.scanGalleryForDive(
        dive: diveA,
        neighbours: [diveB],
        linked: const [],
        linkedGalleryAssets: const LinkedGalleryAssets(),
        photoPickerService: _Picker(gallery, supportsGalleryBrowsing: false),
      );

      expect(result, hasLength(gallery.length));
    });
  });

  group('neighboursOf', () {
    test('keeps the dives whose match window overlaps the dive\'s', () {
      final farAway = _dive(
        'far',
        DateTime.utc(2025, 12, 25, 9),
        DateTime.utc(2025, 12, 25, 10),
      );

      final found = TripMediaScanner.neighboursOf(diveA, [
        diveA,
        diveB,
        farAway,
      ]);

      expect(found.map((d) => d.id), ['B']);
    });

    test('leaves out a planned dive, where no photo is taken', () {
      final plan = Dive(
        id: 'plan',
        dateTime: DateTime.utc(2025, 12, 24, 13, 45),
        entryTime: DateTime.utc(2025, 12, 24, 13, 45),
        exitTime: DateTime.utc(2025, 12, 24, 14, 30),
        isPlanned: true,
      );

      expect(
        TripMediaScanner.neighboursOf(diveA, [plan, diveB]).map((d) => d.id),
        ['B'],
      );
    });

    test('leaves out another diver\'s dive at the same time', () {
      final mine = Dive(
        id: 'mine',
        diverId: 'me',
        dateTime: diveA.dateTime,
        entryTime: diveA.entryTime,
        exitTime: diveA.exitTime,
      );
      final buddys = Dive(
        id: 'buddy',
        diverId: 'buddy',
        dateTime: diveA.dateTime,
        entryTime: diveA.entryTime,
        exitTime: diveA.exitTime,
      );
      final myNext = Dive(
        id: 'my-next',
        diverId: 'me',
        dateTime: diveB.dateTime,
        entryTime: diveB.entryTime,
        exitTime: diveB.exitTime,
      );

      expect(
        TripMediaScanner.neighboursOf(mine, [buddys, myNext]).map((d) => d.id),
        ['my-next'],
      );
    });
  });
}
