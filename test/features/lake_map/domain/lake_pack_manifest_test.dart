import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _sha = 'e8c9e5bfa643fe27706372bd595419b04ba1fe1d070ae06f25fa5b5d19e1ab19';

Map<String, Object?> _water({
  String id = 'ch-walensee',
  List<Object?> bbox = const [9.10, 47.10, 9.37, 47.14],
  Object? sourceId = 'swissbathy3d',
}) => {
  'id': id,
  'name': 'Walensee',
  'country': 'CH',
  'sourceId': sourceId,
  'shoreSourceId': 'swissalti3d',
  'bbox': bbox,
  'waterLevelM': 418.7,
  'sourceDatetime': '2022-01-01T00:00:00Z',
  'minZoom': 10,
  'maxZoom': 17,
  'asset': {
    'url': 'https://example.org/v0/$id-r1.pmtiles',
    'size': 89694462,
    'sha256': _sha,
  },
};

Map<String, Object?> _manifest({
  Object? schemaVersion = 0,
  List<Object?>? waters,
  Object? outlines,
}) => {
  'schemaVersion': schemaVersion,
  'release': 'v0',
  'generated': '2026-12-13',
  'prototype': true,
  'outlines': ?outlines,
  'sources': [
    {
      'id': 'swissbathy3d',
      'name': 'swissBATHY3D',
      'attribution': '© swisstopo',
      'license': 'OGD',
      'url': 'https://www.swisstopo.admin.ch/en/height-model-swissbathy3d',
    },
    {
      'id': 'swissalti3d',
      'name': 'swissALTI3D',
      'attribution': '© swisstopo',
      'license': 'OGD',
      'url': 'https://www.swisstopo.admin.ch/en/height-model-swissalti3d',
    },
  ],
  'waters': waters ?? [_water()],
};

LakePackManifest _parse(Map<String, Object?> json) =>
    LakePackManifest.parse(jsonEncode(json));

Matcher _fails(LakePackManifestFailure reason) => throwsA(
  isA<LakePackManifestException>().having((e) => e.reason, 'reason', reason),
);

void main() {
  group('LakePackManifest.parse', () {
    test('reads a release manifest', () {
      final m = _parse(
        _manifest(
          outlines: {
            'url': 'https://example.org/v0/outlines-r1.geojson',
            'size': 693183,
            'sha256': _sha,
          },
        ),
      );
      expect(m.schemaVersion, 0);
      expect(m.release, 'v0');
      expect(m.prototype, isTrue);
      expect(m.sources, hasLength(2));
      expect(m.outlines!.size, 693183);
      final w = m.waters.single;
      expect(w.id, 'ch-walensee');
      expect(w.name, 'Walensee');
      expect(w.waterLevelM, 418.7);
      expect(w.bbox.west, 9.10);
      expect(w.bbox.north, 47.14);
      expect(w.minZoom, 10);
      expect(w.maxZoom, 17);
      expect(w.asset.sha256, _sha);
      expect(m.sourceById(w.sourceId)!.attribution, '© swisstopo');
      expect(m.sourceById(w.shoreSourceId!)!.name, 'swissALTI3D');
    });

    group('the link to a source\'s licence text', () {
      // Sets licenseUrl on source [i]: the literal lists and maps are typed by
      // their values, so the whole list is replaced by one that holds any.
      void setLicenseUrl(Map<String, Object?> json, int i, Object? value) {
        final sources = json['sources'] as List<Object?>;
        json['sources'] = <Object?>[
          for (var k = 0; k < sources.length; k++)
            if (k == i)
              <String, Object?>{
                ...(sources[k] as Map<String, Object?>),
                'licenseUrl': value,
              }
            else
              sources[k],
        ];
      }

      test('is read when the pack names one', () {
        final json = _manifest();
        setLicenseUrl(json, 0, 'https://creativecommons.org/licenses/by/4.0/');
        final m = _parse(json);
        expect(
          m.sources.first.licenseUrl,
          Uri.parse('https://creativecommons.org/licenses/by/4.0/'),
        );
        expect(m.sources.last.licenseUrl, isNull);
      });

      test('is dropped when it is no https link, the pack stays usable', () {
        for (final bad in <Object?>[
          'http://example.org/licence',
          'not a link',
          '',
          42,
        ]) {
          final json = _manifest();
          setLicenseUrl(json, 0, bad);
          expect(_parse(json).sources.first.licenseUrl, isNull, reason: '$bad');
        }
      });
    });

    test('outlines are optional', () {
      expect(_parse(_manifest()).outlines, isNull);
    });

    test('names in UTF-8 survive', () {
      final json = _manifest(
        waters: [
          {..._water(id: 'ch-zuerichsee'), 'name': 'Zürichsee'},
        ],
      );
      expect(_parse(json).waters.single.name, 'Zürichsee');
    });

    test('a newer schema is unsupported, not malformed', () {
      expect(
        () => _parse(_manifest(schemaVersion: 1)),
        _fails(LakePackManifestFailure.unsupportedFormat),
      );
    });

    test('not JSON is malformed', () {
      expect(
        () => LakePackManifest.parse('<html>'),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects a bbox out of range or inverted', () {
      for (final bbox in [
        [9.37, 47.10, 9.10, 47.14], // west > east
        [9.10, 47.14, 9.37, 47.10], // south > north
        [9.10, 91.0, 9.37, 92.0], // latitude out of range
        [9.10, 47.10, 9.37], // too short
      ]) {
        expect(
          () => _parse(_manifest(waters: [_water(bbox: bbox)])),
          _fails(LakePackManifestFailure.malformed),
          reason: '$bbox',
        );
      }
    });

    test('takes a loopback test server over http only when allowed', () {
      Map<String, Object?> at(String url) {
        final water = _water();
        water['asset'] = {'url': url, 'size': 1, 'sha256': _sha};
        return _manifest(
          waters: [water],
          outlines: {'url': url, 'size': 1, 'sha256': _sha},
        );
      }

      for (final url in [
        'http://127.0.0.1:8765/a.pmtiles',
        'http://localhost:8765/a.pmtiles',
      ]) {
        final manifest = LakePackManifest.parse(
          jsonEncode(at(url)),
          allowLoopbackHttp: true,
        );
        expect(manifest.waters.single.asset.url, Uri.parse(url));
        expect(manifest.outlines!.url, Uri.parse(url));
        expect(
          () => _parse(at(url)),
          _fails(LakePackManifestFailure.malformed),
          reason: 'release builds stay on https: $url',
        );
      }
      expect(
        () => LakePackManifest.parse(
          jsonEncode(at('http://example.org/a.pmtiles')),
          allowLoopbackHttp: true,
        ),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects an asset that is not https or has a bad checksum', () {
      final plain = _water();
      plain['asset'] = {
        'url': 'http://example.org/a.pmtiles',
        'size': 1,
        'sha256': _sha,
      };
      expect(
        () => _parse(_manifest(waters: [plain])),
        _fails(LakePackManifestFailure.malformed),
      );
      final badSha = _water();
      badSha['asset'] = {
        'url': 'https://example.org/a.pmtiles',
        'size': 1,
        'sha256': 'abc',
      };
      expect(
        () => _parse(_manifest(waters: [badSha])),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects a water naming an unknown source', () {
      expect(
        () => _parse(_manifest(waters: [_water(sourceId: 'nope')])),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects duplicate water ids', () {
      expect(
        () => _parse(_manifest(waters: [_water(), _water()])),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects duplicate source ids', () {
      final json = _manifest();
      final sources = json['sources']! as List<Object?>;
      json['sources'] = [...sources, sources.first];
      expect(() => _parse(json), _fails(LakePackManifestFailure.malformed));
    });

    test('rejects a source id that would break a grid id', () {
      // Grid ids are lakepack:<source>:<water>:<revision>, split on ':'.
      final json = _manifest(waters: [_water(sourceId: 'bev:lakes')]);
      final sources = json['sources']! as List<Object?>;
      json['sources'] = [
        ...sources,
        {...sources.first! as Map<String, Object?>, 'id': 'bev:lakes'},
      ];
      expect(() => _parse(json), _fails(LakePackManifestFailure.malformed));
    });

    test('rejects a malformed id', () {
      expect(
        () => _parse(_manifest(waters: [_water(id: '../etc')])),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('rejects a zoom range that is inverted', () {
      final w = _water()
        ..['minZoom'] = 17
        ..['maxZoom'] = 10;
      expect(
        () => _parse(_manifest(waters: [w])),
        _fails(LakePackManifestFailure.malformed),
      );
    });
  });

  group('LakeBbox', () {
    test('contains with a margin in degrees', () {
      const box = LakeBbox(west: 9.1, south: 47.1, east: 9.4, north: 47.2);
      expect(box.contains(47.15, 9.2), isTrue);
      expect(box.contains(47.25, 9.2), isFalse);
      expect(box.contains(47.201, 9.2, marginDegrees: 0.01), isTrue);
    });
  });
}
