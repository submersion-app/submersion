import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_photos.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

MediaItem _photo(String id, {MediaType type = MediaType.photo}) => MediaItem(
  id: id,
  equipmentId: 'reg',
  mediaType: type,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

List<String> _ids(List<MediaItem> items) => [for (final m in items) m.id];

void main() {
  group('pickInventoryPhotos', () {
    test('cover first, then newest', () {
      final p1 = _photo('p1');
      final pick = pickInventoryPhotos([_photo('p3'), _photo('p2'), p1], p1);
      expect(_ids(pick.picked), ['p1', 'p3', 'p2']);
      expect(pick.firstIsCover, isTrue);
      expect(pick.leftOut, 0);
    });

    test('caps at four', () {
      final pick = pickInventoryPhotos([
        for (var i = 6; i > 0; i--) _photo('p$i'),
      ], null);
      expect(_ids(pick.picked), ['p6', 'p5', 'p4', 'p3']);
      expect(pick.firstIsCover, isFalse);
      expect(pick.leftOut, 2);
    });

    test('a cover past the cap still comes first', () {
      final oldest = _photo('p1');
      final pick = pickInventoryPhotos([
        for (var i = 6; i > 1; i--) _photo('p$i'),
        oldest,
      ], oldest);
      expect(_ids(pick.picked), ['p1', 'p6', 'p5', 'p4']);
      expect(pick.leftOut, 2);
    });

    test('stale cover', () {
      final pick = pickInventoryPhotos([
        _photo('p2'),
        _photo('p1'),
      ], _photo('gone'));
      expect(_ids(pick.picked), ['p2', 'p1']);
      expect(pick.firstIsCover, isFalse);
    });

    test('drops videos', () {
      final pick = pickInventoryPhotos([
        _photo('v1', type: MediaType.video),
        for (var i = 4; i > 0; i--) _photo('p$i'),
      ], null);
      expect(_ids(pick.picked), ['p4', 'p3', 'p2', 'p1']);
      expect(pick.leftOut, 0);
    });

    test('a video cover is not a cover', () {
      final video = _photo('v1', type: MediaType.video);
      final pick = pickInventoryPhotos([video, _photo('p1')], video);
      expect(_ids(pick.picked), ['p1']);
      expect(pick.firstIsCover, isFalse);
    });
  });

  group('inventoryPhotoEdge', () {
    test('full size up to the budget count', () {
      expect(inventoryPhotoEdge(0), 1000);
      expect(inventoryPhotoEdge(1), 1000);
      expect(inventoryPhotoEdge(133), 1000);
    });

    test('shrinks with the square root of the count', () {
      expect(inventoryPhotoEdge(266), (1000 * sqrt(0.5)).round());
    });

    test('never below the floor', () {
      expect(inventoryPhotoEdge(10000), 600);
    });
  });

  group('InventoryItemPhotos', () {
    test('cover is the first photo only when it is the cover', () {
      const a = InventoryPhoto.unavailable();
      const b = InventoryPhoto.unavailable();
      expect(
        const InventoryItemPhotos(
          photos: [a, b],
          firstIsCover: true,
          leftOut: 0,
        ).cover,
        same(a),
      );
      expect(
        const InventoryItemPhotos(
          photos: [a, b],
          firstIsCover: false,
          leftOut: 0,
        ).cover,
        isNull,
      );
      expect(a.isAvailable, isFalse);
    });
  });
}
