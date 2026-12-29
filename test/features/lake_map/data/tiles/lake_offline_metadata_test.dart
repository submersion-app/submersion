import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/data/tiles/lake_offline_metadata.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _sha = 'e8c9e5bfa643fe27706372bd595419b04ba1fe1d070ae06f25fa5b5d19e1ab19';

LakeSource _source(String id) => LakeSource(
  id: id,
  name: id,
  attribution: '© $id',
  license: 'OGD',
  url: Uri.parse('https://example.org/$id'),
);

void main() {
  final water = LakeWater(
    id: 'ch-walensee',
    name: 'Walensee',
    country: 'CH',
    sourceId: 'swissbathy3d',
    shoreSourceId: 'swissalti3d',
    bbox: const LakeBbox(west: 9.1, south: 47.1, east: 9.37, north: 47.14),
    waterLevelM: 418.7,
    sourceDatetime: '2022-01-01T00:00:00Z',
    minZoom: 10,
    maxZoom: 17,
    asset: LakePackAsset(
      url: Uri.parse('https://example.org/v0/ch-walensee-r1.pmtiles'),
      size: 89694462,
      sha256: _sha,
    ),
  );
  final manifest = LakePackManifest(
    schemaVersion: 0,
    release: 'v0',
    prototype: true,
    sources: [
      _source('swissbathy3d'),
      _source('swissalti3d'),
      _source('unrelated'),
    ],
    waters: [water],
  );

  test('reads back as the same water through the manifest checks', () {
    final back = LakePackManifest.parse(
      encodeLakeOfflineMetadata(manifest, water),
    );
    expect(back.waters, [water]);
    expect(back.release, 'v0');
    expect(back.prototype, isTrue);
  });

  test('keeps every country of a border lake', () {
    final border = water.copyWith(otherCountries: ['DE', 'AT']);
    final back = LakePackManifest.parse(
      encodeLakeOfflineMetadata(manifest, border),
    );
    expect(back.waters.single.countries, ['CH', 'DE', 'AT']);
    expect(back.waters, [border]);
  });

  test('keeps only the sources the water credits', () {
    final back = LakePackManifest.parse(
      encodeLakeOfflineMetadata(manifest, water),
    );
    expect(back.sources.map((s) => s.id), ['swissbathy3d', 'swissalti3d']);
    expect(back.sourceById('swissalti3d')!.attribution, '© swissalti3d');
  });

  test('keeps the licence link a source names', () {
    final licenceUrl = Uri.parse('https://example.org/licence');
    final named = manifest.copyWith(
      sources: [
        _source('swissbathy3d').copyWith(licenseUrl: licenceUrl),
        _source('swissalti3d'),
      ],
    );
    final back = LakePackManifest.parse(
      encodeLakeOfflineMetadata(named, water),
    );
    expect(back.sourceById('swissbathy3d')!.licenseUrl, licenceUrl);
    expect(back.sourceById('swissalti3d')!.licenseUrl, isNull);
  });
}
