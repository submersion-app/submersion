import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_extents.dart';

LakeWater _water(String id, LakeBbox bbox) => LakeWater(
  id: id,
  name: id,
  country: 'CH',
  sourceId: 'swissbathy3d',
  bbox: bbox,
  waterLevelM: 400,
  minZoom: 10,
  maxZoom: 17,
  asset: LakePackAsset(
    url: Uri.parse('https://example.org/$id.pmtiles'),
    size: 1,
    sha256: 'a' * 64,
  ),
);

void main() {
  const walensee = LakeBbox(
    west: 9.09914,
    south: 47.11047,
    east: 9.30196,
    north: 47.13974,
  );

  group('mayCover', () {
    const extents = LakePackExtents([walensee]);

    test('a point on the water', () {
      expect(extents.mayCover(const GeoPoint(47.125, 9.2)), isTrue);
    });

    test('a site logged on the shore just outside the extent', () {
      // About 300 m north of the extent, well within the margin.
      expect(extents.mayCover(const GeoPoint(47.1425, 9.2)), isTrue);
    });

    test('a cell centre about 1.5 km off the extent', () {
      expect(extents.mayCover(const GeoPoint(47.153, 9.2)), isTrue);
    });

    test('a point far from every water', () {
      expect(extents.mayCover(const GeoPoint(12.16, -68.29)), isFalse);
      expect(extents.mayCover(const GeoPoint(47.3, 9.2)), isFalse);
    });

    test('no extents cover nothing', () {
      expect(
        const LakePackExtents([]).mayCover(const GeoPoint(47.125, 9.2)),
        isFalse,
      );
    });
  });

  test('a manifest gives one extent per water', () {
    const woerthersee = LakeBbox(
      west: 14.04331,
      south: 46.60566,
      east: 14.25475,
      north: 46.63734,
    );
    final manifest = LakePackManifest(
      schemaVersion: 0,
      release: 'v0',
      prototype: true,
      sources: const [],
      waters: [
        _water('ch-walensee', walensee),
        _water('at-woerthersee', woerthersee),
      ],
    );
    expect(LakePackExtents.of(manifest).boxes, [walensee, woerthersee]);
  });

  group('encode and decode', () {
    test('round trip', () {
      const extents = LakePackExtents([walensee]);
      expect(LakePackExtents.decode(extents.encode())?.boxes, [walensee]);
    });

    test('nothing stored, or something unreadable, gives null', () {
      expect(LakePackExtents.decode(null), isNull);
      expect(LakePackExtents.decode('not json'), isNull);
      expect(LakePackExtents.decode('{"a": 1}'), isNull);
      expect(LakePackExtents.decode('[[1, 2, 3]]'), isNull);
      expect(LakePackExtents.decode('[["a", 2, 3, 4]]'), isNull);
    });
  });

  test('before any manifest, release v0 covers its region and no ocean', () {
    const v0 = LakePackExtents.releaseV0;
    expect(v0.mayCover(const GeoPoint(47.125, 9.2)), isTrue); // Walensee
    expect(v0.mayCover(const GeoPoint(46.62, 14.15)), isTrue); // Woerthersee
    expect(v0.mayCover(const GeoPoint(48.2, 16.4)), isTrue); // Danube, Vienna
    // The release also holds lakes in Germany and Finland, far north of
    // the Alps: declined before any manifest was read, they kept another
    // source's grid.
    expect(v0.mayCover(const GeoPoint(52.437, 14.455)), isTrue); // Aalkasten
    expect(v0.mayCover(const GeoPoint(53.105, 11.51)), isTrue); // Rudower See
    expect(v0.mayCover(const GeoPoint(69.59, 28.9)), isTrue); // Kirakkajarvi
    expect(v0.mayCover(const GeoPoint(62.57, 31.19)), isTrue); // Valkiajarvi
    expect(v0.mayCover(const GeoPoint(59.33, 18.07)), isFalse); // Stockholm
    expect(v0.mayCover(const GeoPoint(12.16, -68.29)), isFalse); // Bonaire
    expect(v0.mayCover(const GeoPoint(27.9, 34.3)), isFalse); // Red Sea
  });
}
