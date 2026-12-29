import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/off_isolate.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

import '../../../helpers/isolate_hops.dart';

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

    group('countries', () {
      LakeWater read(Object? countries) => _parse(
        _manifest(
          waters: [
            {..._water(), 'countries': countries},
          ],
        ),
      ).waters.single;

      test('are the one country when the release lists no more', () {
        final w = _parse(_manifest()).waters.single;
        expect(w.country, 'CH');
        expect(w.otherCountries, isEmpty);
        expect(w.countries, ['CH']);
      });

      test('are every country a border lake lies in, its own first', () {
        final w = read(['AT', 'CH', 'DE']);
        expect(w.country, 'CH');
        expect(w.countries, ['CH', 'AT', 'DE']);
      });

      test('always hold its own country, and each only once', () {
        expect(read(['DE', 'DE']).countries, ['CH', 'DE']);
        expect(read(<String>[]).countries, ['CH']);
        expect(read(null).countries, ['CH']);
      });

      test('that are no list of country codes are malformed', () {
        for (final countries in <Object>[
          'DE',
          ['de'],
          ['DEU'],
          [''],
          [null],
          [49],
        ]) {
          expect(
            () => read(countries),
            _fails(LakePackManifestFailure.malformed),
            reason: '$countries',
          );
        }
      });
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

  group('LakePackManifest.parseOffIsolate', () {
    // Large enough to pass the off-isolate threshold, like a real release.
    String bigSource() => jsonEncode(
      _manifest(
        waters: [for (var i = 0; i < 1500; i++) _water(id: 'ch-lake-$i')],
      ),
    );

    test('a large manifest is parsed on another isolate', () async {
      final source = bigSource();
      expect(source.length, greaterThan(kOffIsolateMinBytes));
      final hops = IsolateHops();
      final m = await LakePackManifest.parseOffIsolate(
        source,
        runner: hops.run,
      );
      expect(hops.count, 1);
      expect(hops.failures, isEmpty);
      expect(m, LakePackManifest.parse(source));
      expect(m.waterById('ch-lake-1499')!.id, 'ch-lake-1499');
    });

    test('a small manifest stays on this isolate', () async {
      final hops = IsolateHops();
      final m = await LakePackManifest.parseOffIsolate(
        jsonEncode(_manifest()),
        runner: hops.run,
      );
      expect(hops.count, 0);
      expect(m.waters.single.id, 'ch-walensee');
    });

    test('a failure reaches the caller unchanged from the isolate', () async {
      final json = _manifest(
        waters: [for (var i = 0; i < 1500; i++) _water(id: 'ch-lake-$i')],
      )..['schemaVersion'] = 1;
      final hops = IsolateHops();
      await expectLater(
        LakePackManifest.parseOffIsolate(jsonEncode(json), runner: hops.run),
        _fails(LakePackManifestFailure.unsupportedFormat),
      );
      expect(hops.count, 1);
    });

    test('a loopback test pack is taken only when allowed', () async {
      final water = _water();
      water['asset'] = {
        'url': 'http://127.0.0.1:8765/a.pmtiles',
        'size': 1,
        'sha256': _sha,
      };
      final source = jsonEncode(_manifest(waters: [water]));
      final m = await LakePackManifest.parseOffIsolate(
        source,
        allowLoopbackHttp: true,
      );
      expect(m.waters.single.asset.url.host, '127.0.0.1');
      await expectLater(
        LakePackManifest.parseOffIsolate(source),
        _fails(LakePackManifestFailure.malformed),
      );
    });

    test('not JSON is malformed, also through the isolate', () async {
      final source = '<html>${' ' * kOffIsolateMinBytes}';
      await expectLater(
        LakePackManifest.parseOffIsolate(source, runner: IsolateHops().run),
        _fails(LakePackManifestFailure.malformed),
      );
    });
  });

  group('waterById', () {
    test('finds every water of a large manifest', () {
      final m = _parse(
        _manifest(
          waters: [for (var i = 0; i < 3000; i++) _water(id: 'ch-lake-$i')],
        ),
      );
      for (final w in m.waters) {
        expect(identical(m.waterById(w.id), w), isTrue);
      }
      expect(m.waterById('ch-missing'), isNull);
    });

    test('with a duplicate id the first water wins, as before', () {
      final first = _parse(_manifest()).waters.single;
      final second = first.copyWith(name: 'Other');
      final m = _parse(_manifest()).copyWith(waters: [first, second]);
      expect(m.waterById(first.id)!.name, 'Walensee');
    });

    test('a copy with other waters looks up its own waters', () {
      final m = _parse(_manifest());
      final other = m.waters.single.copyWith(id: 'ch-other');
      final copy = m.copyWith(waters: [other]);
      expect(m.waterById('ch-other'), isNull);
      expect(copy.waterById('ch-other'), other);
      expect(copy.waterById('ch-walensee'), isNull);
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
