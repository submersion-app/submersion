import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_coverage_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

final _outlines = utf8.encode(
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'id': 'ch-see',
        'properties': {'name': 'See'},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [9.0, 47.0],
              [9.1, 47.0],
              [9.1, 47.1],
              [9.0, 47.0],
            ],
          ],
        },
      },
    ],
  }),
);

String _manifest({bool withOutlines = true}) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  if (withOutlines)
    'outlines': {
      'url': 'https://example.org/v0/outlines.geojson',
      'size': _outlines.length,
      'sha256': sha256.convert(_outlines).toString(),
    },
  'sources': [
    {
      'id': 'src',
      'name': 'Source',
      'attribution': '© Source',
      'license': 'OGD',
      'url': 'https://example.org',
    },
  ],
  'waters': [
    {
      'id': 'ch-see',
      'name': 'Sée',
      'country': 'CH',
      'sourceId': 'src',
      'bbox': [9.0, 47.0, 9.1, 47.1],
      'waterLevelM': 400.0,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/v0/ch-see.pmtiles',
        'size': 1,
        'sha256': sha256.convert([1]).toString(),
      },
    },
  ],
});

LakePackRelease _release({bool withOutlines = true}) {
  final source = _manifest(withOutlines: withOutlines);
  return LakePackRelease(
    manifest: LakePackManifest.parse(source),
    outlines: withOutlines
        ? LakeOutline.parseCollection(utf8.decode(_outlines))
        : const [],
    manifestSource: source,
    outlinesSource: withOutlines ? _outlines : const [],
  );
}

void main() {
  late Directory temp;
  late LakePackCoverageStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_coverage_');
    store = LakePackCoverageStore(Directory(p.join(temp.path, 'lake_pack')));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('nothing kept is null', () async {
    expect(await store.load(), isNull);
  });

  test('a kept release reads back, names in UTF-8', () async {
    await store.save(_release());
    final kept = await store.load();
    expect(kept!.manifest.waters.single.name, 'Sée');
    expect(kept.outlines.single.waterId, 'ch-see');
  });

  test('a release without outlines reads back', () async {
    await store.save(_release(withOutlines: false));
    final kept = await store.load();
    expect(kept!.outlines, isEmpty);
  });

  test('outlines that do not match the kept manifest are no release', () async {
    await store.save(_release());
    await File(
      p.join(store.root.path, 'outlines.geojson'),
    ).writeAsBytes(utf8.encode('{}'));
    expect(await store.load(), isNull);
  });

  test('a manifest that no longer parses is no release', () async {
    await store.save(_release());
    await File(
      p.join(store.root.path, 'manifest.json'),
    ).writeAsString('<html>');
    expect(await store.load(), isNull);
  });

  test('clear forgets the kept release', () async {
    await store.save(_release());
    await store.clear();
    expect(await store.load(), isNull);
  });
}
