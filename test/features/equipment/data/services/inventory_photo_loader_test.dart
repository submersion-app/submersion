import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_loader.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_photos.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/image_resize_job.dart';

/// A resolver whose answers the test sets, recording what it was asked.
class _FakeResolver implements MediaSourceResolver {
  _FakeResolver(this.sourceType);

  @override
  final MediaSourceType sourceType;

  MediaSourceData Function(MediaItem item)? onResolve;
  MediaSourceData Function(MediaItem item)? onThumbnail;
  final resolved = <String>[];
  final thumbnailTargets = <Size>[];

  @override
  bool canResolveOnThisDevice(MediaItem item) => true;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    resolved.add(item.id);
    return onResolve!(item);
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async {
    thumbnailTargets.add(target);
    return onThumbnail!(item);
  }

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

MediaItem _photo(
  String id, {
  String equipmentId = 'reg',
  MediaSourceType source = MediaSourceType.localFile,
}) => MediaItem(
  id: id,
  equipmentId: equipmentId,
  mediaType: MediaType.photo,
  sourceType: source,
  filePath: p.join('photos', '$id.heic'),
  originalFilename: '$id.heic',
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// A staged file whose delete fails, as a file held open elsewhere can.
class _UndeletableFile implements File {
  _UndeletableFile(this._real);

  final File _real;

  @override
  String get path => _real.path;

  @override
  Future<bool> exists() async => true;

  @override
  Future<Uint8List> readAsBytes() => _real.readAsBytes();

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async =>
      throw FileSystemException('busy', path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

EquipmentItem _item(String id, {String? cover}) => EquipmentItem(
  id: id,
  name: id,
  type: EquipmentType.regulator,
  coverMediaId: cover,
);

void main() {
  late Directory staging;
  late _FakeResolver gallery;
  late _FakeResolver local;
  late List<ImageResizeRequest> resizes;
  late ImageResizeOutcome Function(ImageResizeRequest request) outcome;
  late Map<String, List<MediaItem>> photosByItem;
  late Future<MediaSourceData?> Function(MediaItem item) remote;
  late Set<String> brokenItems;
  late bool undeletable;
  late List<String> remoteCalls;
  late _FakeResolver network;
  late Future<Uint8List?> Function(Uri url) fetch;

  setUp(() async {
    staging = await Directory.systemTemp.createTemp('inventory_photos_test');
    addTearDown(() => staging.delete(recursive: true));
    gallery = _FakeResolver(MediaSourceType.platformGallery)
      ..onThumbnail = (_) => BytesData(bytes: Uint8List.fromList([9, 9]));
    local = _FakeResolver(MediaSourceType.localFile)
      ..onResolve = (item) => FileData(file: File(item.filePath!));
    resizes = [];
    outcome = (_) => ImageResizeOutcome.written;
    photosByItem = {};
    remoteCalls = [];
    brokenItems = {};
    undeletable = false;
    network = _FakeResolver(MediaSourceType.networkUrl)
      ..onResolve = (item) => NetworkData(
        url: Uri.parse('https://example.com/${item.id}.jpg'),
        headers: const {'Authorization': 'Bearer t'},
      );
    fetch = (url) async => Uint8List.fromList([7, 7]);
    remote = (item) async {
      remoteCalls.add(item.id);
      return null;
    };
  });

  var counter = 0;
  InventoryPhotoLoader loader() => InventoryPhotoLoader(
    identificationPhotos: (id) async => brokenItems.contains(id)
        ? throw StateError('database closed')
        : photosByItem[id] ?? const [],
    coverFor: (id, coverId) async =>
        photosByItem[id]?.where((m) => m.id == coverId).firstOrNull,
    registry: MediaSourceResolverRegistry({
      MediaSourceType.platformGallery: gallery,
      MediaSourceType.localFile: local,
      MediaSourceType.networkUrl: network,
    }),
    remote: (item) => remote(item),
    fetch: (url) => fetch(url),
    stagingFile: () async {
      final file = File(p.join(staging.path, 'out${counter++}.jpg'));
      return undeletable ? _UndeletableFile(file) : file;
    },
    resize: (request) async {
      resizes.add(request);
      final result = outcome(request);
      if (result == ImageResizeOutcome.written) {
        await File(
          request.destinationPath,
        ).writeAsBytes([1, 2, 3, request.maxDimension % 256]);
      }
      return ImageResizeResult(result, sizeBytes: 4);
    },
  );

  test('gallery photo reads a sized thumbnail', () async {
    photosByItem['reg'] = [
      _photo('g1', source: MediaSourceType.platformGallery),
    ];
    final photos = await loader().load([_item('reg')]);

    expect(gallery.thumbnailTargets, [const Size(1000, 1000)]);
    expect(gallery.resolved, isEmpty);
    expect(resizes.single.sourceBytes, [9, 9]);
    expect(resizes.single.maxDimension, 1000);
    expect(resizes.single.jpegQuality, 80);
    // The gallery's rendition is a JPEG whatever the original's name.
    expect(resizes.single.declaredName, 'rendition.jpg');
    expect(photos['reg']!.photos.single.jpeg, [1, 2, 3, 1000 % 256]);
  });

  test('a gallery photo read from the store keeps its own name', () async {
    gallery.onThumbnail = (_) =>
        const UnavailableData(kind: UnavailableKind.fromOtherDevice);
    remote = (item) async => BytesData(bytes: Uint8List.fromList([5]));
    photosByItem['reg'] = [
      _photo('g1', source: MediaSourceType.platformGallery),
    ];
    await loader().load([_item('reg')]);

    // The store holds the original, which may be a HEIC or a TIFF: the
    // fallback decoder picks its format by this name.
    expect(resizes.single.sourceBytes, [5]);
    expect(resizes.single.declaredName, 'g1.heic');
  });

  test('local file reads the original', () async {
    photosByItem['reg'] = [_photo('f1')];
    await loader().load([_item('reg')]);

    expect(local.resolved, ['f1']);
    expect(resizes.single.sourcePath, p.join('photos', 'f1.heic'));
    expect(resizes.single.declaredName, 'f1.heic');
  });

  test('falls back to the store', () async {
    local.onResolve = (_) =>
        const UnavailableData(kind: UnavailableKind.notFound);
    remote = (item) async {
      remoteCalls.add(item.id);
      return FileData(file: File(p.join('store', '${item.id}.jpg')));
    };
    photosByItem['reg'] = [_photo('f1')];
    final photos = await loader().load([_item('reg')]);

    expect(remoteCalls, ['f1']);
    expect(resizes.single.sourcePath, p.join('store', 'f1.jpg'));
    expect(photos['reg']!.photos.single.isAvailable, isTrue);
  });

  test('a store with nothing leaves the photo unavailable', () async {
    local.onResolve = (_) =>
        const UnavailableData(kind: UnavailableKind.notFound);
    photosByItem['reg'] = [_photo('f1')];
    final photos = await loader().load([_item('reg')]);

    expect(resizes, isEmpty);
    expect(photos['reg']!.photos.single.isAvailable, isFalse);
  });

  test('edge follows the count', () async {
    for (var i = 0; i < 50; i++) {
      photosByItem['item$i'] = [for (var j = 0; j < 4; j++) _photo('p$i-$j')];
    }
    await loader().load([for (var i = 0; i < 50; i++) _item('item$i')]);

    expect(resizes, hasLength(200));
    expect(resizes.map((r) => r.maxDimension).toSet(), {
      inventoryPhotoEdge(200),
    });
  });

  test('undecodable source', () async {
    outcome = (_) => ImageResizeOutcome.undecodable;
    photosByItem['reg'] = [_photo('f1')];
    final photos = await loader().load([_item('reg')]);

    expect(photos['reg']!.photos.single.isAvailable, isFalse);
    expect(staging.listSync(), isEmpty);
  });

  test('resolver throws', () async {
    local.onResolve = (item) =>
        item.id == 'bad' ? throw StateError('boom') : FileData(file: File(''));
    photosByItem['reg'] = [_photo('bad'), _photo('good')];
    final photos = await loader().load([_item('reg')]);

    expect(
      [for (final photo in photos['reg']!.photos) photo.isAvailable],
      [false, true],
    );
    expect(staging.listSync(), isEmpty);
  });

  test('a source type with no resolver is unavailable', () async {
    photosByItem['reg'] = [_photo('s1', source: MediaSourceType.signature)];
    final photos = await loader().load([_item('reg')]);

    expect(photos['reg']!.photos.single.isAvailable, isFalse);
  });

  test('a URL photo is downloaded', () async {
    final asked = <Uri>[];
    fetch = (url) async {
      asked.add(url);
      return Uint8List.fromList([7, 7]);
    };
    photosByItem['reg'] = [_photo('n1', source: MediaSourceType.networkUrl)];
    final photos = await loader().load([_item('reg')]);

    expect(asked.single, Uri.parse('https://example.com/n1.jpg'));
    expect(resizes.single.sourceBytes, [7, 7]);
    expect(remoteCalls, isEmpty);
    expect(photos['reg']!.photos.single.isAvailable, isTrue);
  });

  test('a URL that cannot be fetched falls back to the store', () async {
    fetch = (url) async => null;
    photosByItem['reg'] = [_photo('n1', source: MediaSourceType.networkUrl)];
    final photos = await loader().load([_item('reg')]);

    expect(remoteCalls, ['n1']);
    expect(photos['reg']!.photos.single.isAvailable, isFalse);
  });

  test('progress', () async {
    photosByItem['a'] = [_photo('a1'), _photo('a2')];
    photosByItem['b'] = [_photo('b1')];
    final seen = <(int, int)>[];
    await loader().load([
      _item('a'),
      _item('b'),
    ], onProgress: (done, total) => seen.add((done, total)));

    expect(seen, [(1, 3), (2, 3), (3, 3)]);
  });

  test('items without photos are absent from the map', () async {
    photosByItem['a'] = [_photo('a1')];
    final photos = await loader().load([_item('a'), _item('none')]);

    expect(photos.keys, ['a']);
  });

  test('cover order and leftOut carry through', () async {
    photosByItem['a'] = [for (var i = 6; i > 0; i--) _photo('a$i')];
    final photos = await loader().load([_item('a', cover: 'a1')]);

    expect(local.resolved, ['a1', 'a6', 'a5', 'a4']);
    expect(photos['a']!.firstIsCover, isTrue);
    expect(photos['a']!.leftOut, 2);
  });

  test('an item whose photos cannot be read is left out', () async {
    brokenItems = {'a'};
    photosByItem['a'] = [_photo('a1')];
    photosByItem['b'] = [_photo('b1')];
    final photos = await loader().load([_item('a'), _item('b')]);

    expect(photos.keys, ['b']);
  });

  test('a resize that throws leaves the photo unavailable', () async {
    outcome = (_) => throw StateError('isolate died');
    photosByItem['reg'] = [_photo('f1')];
    final photos = await loader().load([_item('reg')]);

    expect(photos['reg']!.photos.single.isAvailable, isFalse);
  });

  test('a staged file that cannot be deleted keeps the photo', () async {
    undeletable = true;
    photosByItem['reg'] = [_photo('f1')];
    final photos = await loader().load([_item('reg')]);

    expect(photos['reg']!.photos.single.isAvailable, isTrue);
  });
}
