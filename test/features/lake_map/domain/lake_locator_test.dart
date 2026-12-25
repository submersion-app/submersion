import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

const _sha = 'e8c9e5bfa643fe27706372bd595419b04ba1fe1d070ae06f25fa5b5d19e1ab19';

LakePackManifest _manifest(List<String> ids) => LakePackManifest.parse(
  jsonEncode({
    'schemaVersion': 0,
    'release': 'v0',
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
      for (final id in ids)
        {
          'id': id,
          'name': id,
          'country': 'CH',
          'sourceId': 'src',
          'bbox': [8.9, 46.9, 9.2, 47.2],
          'waterLevelM': 400.0,
          'minZoom': 10,
          'maxZoom': 17,
          'asset': {
            'url': 'https://example.org/$id.pmtiles',
            'size': 1,
            'sha256': _sha,
          },
        },
    ],
  }),
);

LakeOutline _square(String id, double west) => LakeOutline(
  waterId: id,
  name: id,
  polygons: [
    LakePolygon(
      outer: [
        GeoPoint(47.0, west),
        GeoPoint(47.0, west + 0.1),
        GeoPoint(47.1, west + 0.1),
        GeoPoint(47.1, west),
        GeoPoint(47.0, west),
      ],
    ),
  ],
);

void main() {
  final locator = LakeLocator(
    manifest: _manifest(['ch-a', 'ch-b']),
    outlines: [_square('ch-a', 9.0), _square('ch-b', 9.2)],
  );

  test('a point on the water finds its lake', () {
    expect(locator.waterAt(const GeoPoint(47.05, 9.05))?.id, 'ch-a');
    expect(locator.waterAt(const GeoPoint(47.05, 9.25))?.id, 'ch-b');
  });

  test('an entry point on the shore counts, a village inland does not', () {
    // 0.001 degree of latitude is about 111 m south of the shore.
    expect(locator.waterAt(const GeoPoint(46.999, 9.05))?.id, 'ch-a');
    expect(locator.waterAt(const GeoPoint(46.99, 9.05)), isNull);
  });

  test('outlines of waters the manifest does not list are ignored', () {
    final only = LakeLocator(
      manifest: _manifest(['ch-a']),
      outlines: [_square('ch-a', 9.0), _square('ch-b', 9.2)],
    );
    expect(only.waterAt(const GeoPoint(47.05, 9.25)), isNull);
    expect(only.outlines.map((o) => o.waterId), ['ch-a']);
  });

  test('with thousands of waters it keeps exactly the listed outlines', () {
    // Every second water is listed; outlines come for all of them and for
    // one the manifest does not know at all.
    final listed = [for (var i = 0; i < 4000; i += 2) 'ch-l$i'];
    final many = LakeLocator(
      manifest: _manifest(listed),
      outlines: [
        for (var i = 0; i < 4000; i++) _square('ch-l$i', 9.0),
        _square('ch-unknown', 9.2),
      ],
    );
    expect(many.outlines.map((o) => o.waterId), listed);
    expect(many.outlineOf('ch-l1'), isNull);
    expect(many.outlineOf('ch-l2')!.waterId, 'ch-l2');
    expect(many.outlineOf('ch-unknown'), isNull);
  });

  test('a water without an outline is never matched by its bbox alone', () {
    final noOutline = LakeLocator(manifest: _manifest(['ch-a']), outlines: []);
    expect(noOutline.waterAt(const GeoPoint(47.05, 9.05)), isNull);
  });

  test('a square a lake crosses away from its centre finds that lake', () {
    // 4 km east of ch-b's east shore (9.3), its 8 km square reaches back
    // over the lake; a 500 m square does not.
    const offShore = GeoPoint(47.05, 9.35);
    expect(locator.waterAt(offShore), isNull);
    expect(locator.waterNear(offShore, 4000)?.id, 'ch-b');
    expect(locator.waterNear(offShore, 250), isNull);
  });

  test('of two lakes in one square the larger overlap wins', () {
    // Between ch-a (9.0-9.1) and ch-b (9.2-9.3), nearer ch-b.
    expect(locator.waterNear(const GeoPoint(47.05, 9.17), 4000)?.id, 'ch-b');
  });

  test('a diagonal reach counts only where its water reaches the square', () {
    // A river reach running from the south-west to the north-east corner
    // of a 0.4 degree box, a few hundred metres wide.
    final reach = LakeOutline(
      waterId: 'at-reach',
      name: 'reach',
      polygons: [
        LakePolygon(
          outer: const [
            GeoPoint(47.0, 9.0),
            GeoPoint(47.4, 9.4),
            GeoPoint(47.404, 9.4),
            GeoPoint(47.004, 9.0),
            GeoPoint(47.0, 9.0),
          ],
        ),
      ],
    );
    final river = LakeLocator(
      manifest: _manifest(['at-reach', 'ch-a']),
      outlines: [reach, _square('ch-a', 9.5)],
    );
    // Inside the reach's extent, 0.2 degree (over 15 km) off the water.
    expect(river.waterNear(const GeoPoint(47.3, 9.1), 4000), isNull);
    // Across the water half way along, with no shore point in the square:
    // the edges cross it.
    expect(river.waterNear(const GeoPoint(47.2, 9.21), 1000)?.id, 'at-reach');
    // A lake that reaches the square wins over an extent that only
    // overlaps it: ch-a (9.5-9.6), east of the reach's south end.
    expect(river.waterNear(const GeoPoint(47.05, 9.45), 4000)?.id, 'ch-a');
  });

  test('of two lakes reaching a square, the one with more water wins', () {
    // A big lake whose extent covers the whole square, but whose water
    // crosses it only as a thin arm along its southern edge.
    final big = LakeOutline(
      waterId: 'ch-big',
      name: 'big',
      polygons: [
        LakePolygon(
          outer: const [
            GeoPoint(47.263, 9.0),
            GeoPoint(47.263, 9.6),
            GeoPoint(47.266, 9.6),
            GeoPoint(47.266, 9.0),
            GeoPoint(47.263, 9.0),
          ],
        ),
        LakePolygon(
          outer: const [
            GeoPoint(47.5, 9.0),
            GeoPoint(47.5, 9.6),
            GeoPoint(47.6, 9.6),
            GeoPoint(47.6, 9.0),
            GeoPoint(47.5, 9.0),
          ],
        ),
      ],
    );
    // A small lake filling a good part of the square.
    final small = LakeOutline(
      waterId: 'ch-small',
      name: 'small',
      polygons: [
        LakePolygon(
          outer: const [
            GeoPoint(47.29, 9.27),
            GeoPoint(47.29, 9.33),
            GeoPoint(47.33, 9.33),
            GeoPoint(47.33, 9.27),
            GeoPoint(47.29, 9.27),
          ],
        ),
      ],
    );
    final two = LakeLocator(
      manifest: _manifest(['ch-big', 'ch-small']),
      outlines: [big, small],
    );
    expect(two.waterNear(const GeoPoint(47.3, 9.3), 4000)?.id, 'ch-small');
  });

  test('a request reads the water its centre lies in before any other', () {
    // ch-big's water fills most of the square; ch-small sits at its centre.
    final big = _square('ch-big', 9.0);
    final small = LakeOutline(
      waterId: 'ch-small',
      name: 'small',
      polygons: [
        LakePolygon(
          outer: const [
            GeoPoint(47.149, 9.149),
            GeoPoint(47.149, 9.151),
            GeoPoint(47.151, 9.151),
            GeoPoint(47.151, 9.149),
            GeoPoint(47.149, 9.149),
          ],
        ),
      ],
    );
    final two = LakeLocator(
      manifest: _manifest(['ch-big', 'ch-small']),
      outlines: [big, small],
    );
    const center = GeoPoint(47.15, 9.15);
    expect(two.waterNear(center, 8000)?.id, 'ch-big');
    expect(two.waterFor(center, 8000)?.id, 'ch-small');
    // Off every water, the crossing one.
    expect(two.waterFor(const GeoPoint(47.05, 9.15), 8000)?.id, 'ch-big');
  });

  test('a shore clipping one corner of the square counts', () {
    // The 8 km square around (47.05, 9.35) reaches 47.086 N, 9.403 E at its
    // north-east corner. The shore from (47.075, 9.41) to (47.095, 9.395)
    // cuts that corner with both ends outside the square, over 5 km from
    // its centre.
    final corner = LakeLocator(
      manifest: _manifest(['ch-corner']),
      outlines: [
        LakeOutline(
          waterId: 'ch-corner',
          name: 'corner',
          polygons: [
            LakePolygon(
              outer: const [
                GeoPoint(47.075, 9.41),
                GeoPoint(47.095, 9.395),
                GeoPoint(47.12, 9.45),
                GeoPoint(47.075, 9.41),
              ],
            ),
          ],
        ),
      ],
    );
    expect(
      corner.waterNear(const GeoPoint(47.05, 9.35), 4000)?.id,
      'ch-corner',
    );
    // A square further south-west misses the shore.
    expect(corner.waterNear(const GeoPoint(47.04, 9.34), 4000), isNull);
  });

  test('a shore site east of a lake far north still matches', () {
    // At 63 N a degree of longitude is about 50 km; 140 m east of the shore
    // is 0.0028 degree, more than the latitude-based margin alone.
    final north = LakeLocator(
      manifest: _manifest(['fi-north']),
      outlines: [
        LakeOutline(
          waterId: 'fi-north',
          name: 'North',
          polygons: [
            LakePolygon(
              outer: const [
                GeoPoint(63.0, 25.0),
                GeoPoint(63.0, 25.1),
                GeoPoint(63.1, 25.1),
                GeoPoint(63.1, 25.0),
                GeoPoint(63.0, 25.0),
              ],
            ),
          ],
        ),
      ],
    );
    expect(north.waterAt(const GeoPoint(63.05, 25.1028))?.id, 'fi-north');
  });
}
