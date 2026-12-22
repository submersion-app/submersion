import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import 'media_import_service_test.mocks.dart';

/// The center's photos already linked, as the import dedupe reads them.
class _FakeCenters implements DiveCenterMediaRepository {
  _FakeCenters(this.linked);

  final List<MediaItem> linked;

  @override
  Future<List<MediaItem>> getGalleryLinksForDiveCenter(String centerId) async =>
      linked;

  @override
  Future<Set<String>> getLinkedLocalPathsForDiveCenter(String centerId) async =>
      {'/shop.jpg'};

  @override
  Future<List<MediaItem>> getMediaForDiveCenter(String centerId) async => [
    MediaItem(
      id: 'm-shop',
      diveCenterId: centerId,
      localPath: '/shop.jpg',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2024),
      createdAt: DateTime.utc(2024),
      updatedAt: DateTime.utc(2024),
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AssetInfo _asset(String id, {String? filePath}) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: DateTime(2024, 1, 15, 10, 30),
  width: 1920,
  height: 1080,
  filePath: filePath,
);

MediaItem _centerRow(String platformAssetId) => MediaItem(
  id: 'media-$platformAssetId',
  diveCenterId: 'c1',
  platformAssetId: platformAssetId,
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2024, 1, 15, 10, 30),
  createdAt: DateTime.utc(2024, 1, 15),
  updatedAt: DateTime.utc(2024, 1, 15),
);

/// What a dive center's sitting would write for a pick of photos (issue
/// #1744): links to the originals, held until Save.
void main() {
  late MockMediaRepository media;

  MediaImportService service(List<MediaItem> linked) => MediaImportService(
    mediaRepository: media,
    enrichmentService: MockEnrichmentService(),
    diveCenterMedia: _FakeCenters(linked),
  );

  setUp(() => media = MockMediaRepository());

  test('prepareForDiveCenter stamps the center and copies nothing', () async {
    final prepared = await service([_centerRow('a1')]).prepareForDiveCenter(
      selectedAssets: [_asset('a1'), _asset('a2')],
      diveCenterId: 'c1',
    );

    expect(prepared, hasLength(1), reason: 'a1 is on the center already');
    final item = prepared.single.item;
    expect(item.platformAssetId, 'a2');
    expect(item.diveCenterId, 'c1');
    expect(item.diveId, isNull);
    expect(item.siteId, isNull);
    expect(item.sourceType, MediaSourceType.platformGallery);
    expect(item.localPath, isNull, reason: 'a gallery link, not a copy');
    expect(item.id, isNotEmpty);
    expect(prepared.single.enrichment, isNull);
    verifyNever(media.createMedia(any));
  });

  test('a desktop file already on the center is skipped, and can be '
      'picked again once the sitting unlinked it', () async {
    final file = _asset('f1', filePath: '/shop.jpg');

    final kept = await service(
      const [],
    ).prepareForDiveCenter(selectedAssets: [file], diveCenterId: 'c1');
    final again = await service(const []).prepareForDiveCenter(
      selectedAssets: [file],
      diveCenterId: 'c1',
      ignoringMediaIds: {'m-shop'},
    );

    expect(kept, isEmpty);
    expect(again, hasLength(1));
    expect(again.single.item.diveCenterId, 'c1');
  });
}
