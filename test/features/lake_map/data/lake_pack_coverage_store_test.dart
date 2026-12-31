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

String _manifest({
  bool withOutlines = true,
  String host = 'https://example.org',
}) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  if (withOutlines)
    'outlines': {
      'url': '$host/v0/outlines.geojson',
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
        'url': '$host/v0/ch-see.pmtiles',
        'size': 1,
        'sha256': sha256.convert([1]).toString(),
      },
    },
  ],
});

LakePackRelease _release({
  bool withOutlines = true,
  String host = 'https://example.org',
}) {
  final source = _manifest(withOutlines: withOutlines, host: host);
  return LakePackRelease(
    manifest: LakePackManifest.parse(source, allowLoopbackHttp: true),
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

  test('the last answer is when it was saved, or confirmed since', () async {
    expect(await store.answeredAt(), isNull, reason: 'nothing kept');
    final before = DateTime.now().subtract(const Duration(seconds: 2));
    await store.save(_release());
    expect((await store.answeredAt())!.isAfter(before), isTrue);
    final later = DateTime(2030, 5, 4, 3, 2, 1);
    await store.confirm(later);
    expect(await store.answeredAt(), later);
    expect(await store.load(), isNotNull, reason: 'the copy is untouched');
    await store.clear();
    expect(await store.answeredAt(), isNull);
  });

  test('a release that names the kept outlines leaves the file', () async {
    final release = _release();
    await store.save(release);
    await store.save(
      LakePackRelease(
        manifest: release.manifest,
        outlines: release.outlines,
        manifestSource: release.manifestSource,
        outlinesSource: null,
      ),
    );
    expect((await store.load())!.outlines, hasLength(1));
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

  test('a loopback test pack reads back in a debug build', () async {
    // What a debug build fetched from the pipeline's local test server.
    await store.save(_release(host: 'http://127.0.0.1:8765'));
    final kept = await store.load();
    expect(
      kept?.manifest.waters.single.asset.url,
      Uri.parse('http://127.0.0.1:8765/v0/ch-see.pmtiles'),
    );
  });

  test('clear forgets the kept release', () async {
    await store.save(_release());
    await store.clear();
    expect(await store.load(), isNull);
  });
}
