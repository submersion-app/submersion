import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/lv95_transform.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/data/sources/swiss_bathy_tile_cache_repository.dart';
import 'package:submersion/features/bathymetry/data/sources/swiss_lake_levels.dart';
import 'package:submersion/features/bathymetry/data/sources/swiss_stac_client.dart';
import 'package:submersion/features/bathymetry/data/sources/swissbathy3d_source.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_3d/domain/spatial/bathymetry_terrain_builder.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

Uint8List _zipOf(String entryName, String content) {
  final archive = Archive();
  final bytes = utf8.encode(content);
  archive.addFile(ArchiveFile(entryName, bytes.length, bytes));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Like [_zipOf], but with several `.asc` entries in one zip -- the shape
/// a live check found swissBATHY3D's own asset zips can actually have
/// (Bug 15): several internal sub-tile grids rather than a single
/// whole-lake or single-tile one.
Uint8List _zipOfMultiple(Map<String, String> entries) {
  final archive = Archive();
  for (final MapEntry(key: name, value: content) in entries.entries) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Echoes the request's own `bbox` query parameter back as the mocked STAC
/// feature's `bbox`, so these fixtures satisfy [SwissStacClient]'s overlap
/// check the same way a real, spatially-honest server response would.
List<double> _requestedBbox(http.Request req) =>
    req.url.queryParameters['bbox']!.split(',').map(double.parse).toList();

void main() {
  final gridBody = File(
    'test/fixtures/bathymetry/swissbathy3d_sample.asc',
  ).readAsStringSync();
  // The fixture's own tile center (xllcorner/yllcorner 2685000/1240000,
  // cellsize 100 in swissbathy3d_sample.asc -> tile 2685_1240), and still
  // inside Zürichsee's bounding box (see swiss_lake_levels.dart). Tile
  // position used not to matter here -- any point inside the lake's bbox
  // sufficed while fetch() returned the whole downloaded grid regardless of
  // where it was requested (the Bug 13 symptom); now that
  // extractRawEsriSubgrid enforces real LV95 overlap, this must resolve to
  // the fixture's actual tile or every fetch below would find no overlap.
  final zurichseeTileCenter = Lv95Transform.toWgs84(2685500, 1240500);
  final zurichseePoint = GeoPoint(
    zurichseeTileCenter.latitude,
    zurichseeTileCenter.longitude,
  );
  const alpsPoint = GeoPoint(46.55, 7.98); // not near any listed lake

  late LocalCacheDatabase db;

  setUp(() {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
  });

  tearDown(() => db.close());

  SwissBathy3dSource buildSource(
    Future<http.Response> Function(http.Request) handler,
  ) => SwissBathy3dSource(
    tileCache: SwissBathyTileCacheRepository(db),
    stacClient: SwissStacClient(client: MockClient(handler)),
  );

  group('SwissBathy3dSource.covers', () {
    test('true inside a known lake bounding box', () {
      final source = buildSource((_) async => http.Response('', 404));
      expect(source.covers(zurichseePoint), isTrue);
    });

    test('false outside every known lake', () {
      final source = buildSource((_) async => http.Response('', 404));
      expect(source.covers(alpsPoint), isFalse);
    });
  });

  group('SwissBathy3dSource.fetch', () {
    test('throws without any HTTP call outside known lakes', () async {
      var calls = 0;
      final source = buildSource((_) async {
        calls++;
        return http.Response('', 404);
      });
      expect(
        () => source.fetch(alpsPoint, spanMeters: 1000),
        throwsA(isA<BathymetryNoDataException>()),
      );
      expect(calls, 0);
    });

    test(
      'downloads, unzips, reprojects and caches the tile on first fetch',
      () async {
        var itemCalls = 0;
        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'assets': {
                      'grid': {'href': 'https://example.org/tile_grid.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          downloadCalls++;
          return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
        });

        // A span well under a tile width keeps this to the single tile
        // under zurichseePoint; multi-tile stitching has its own tests
        // below.
        final grid = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(grid.sourceId, 'swissbathy3d');
        expect(grid.rows, 4);
        expect(itemCalls, 1);
        expect(downloadCalls, 1);

        // Second fetch of a coordinate in the same tile must hit neither
        // the STAC API nor the download endpoint again (tile-level cache).
        final again = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(again.sourceId, 'swissbathy3d');
        expect(itemCalls, 1);
        expect(downloadCalls, 1);
      },
    );

    test(
      'caches a definitive "no tile" answer and never re-queries it',
      () async {
        var itemCalls = 0;
        final source = buildSource((req) async {
          itemCalls++;
          return http.Response(jsonEncode({'features': []}), 200);
        });

        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 100),
          throwsA(isA<BathymetryNoDataException>()),
        );
        expect(itemCalls, 1);

        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 100),
          throwsA(isA<BathymetryNoDataException>()),
        );
        // The negative answer was cached by tile key: no second STAC call.
        expect(itemCalls, 1);
      },
    );

    test(
      'a collection-not-found response surfaces as a fetch exception',
      () async {
        final source = buildSource((_) async => http.Response('nope', 404));
        expect(
          () => source.fetch(zurichseePoint, spanMeters: 1000),
          throwsA(isA<BathymetryFetchException>()),
        );
      },
    );

    // Regression: an asset "zip" download that is actually something else
    // entirely -- e.g. an HTML error page served with HTTP 200, or a
    // truncated/corrupted response -- makes the `archive` package's
    // ZipDecoder throw its own ArchiveException, not a FormatException.
    // _downloadAndParseRaw's callers only narrow on SwissStacException and
    // FormatException to report a clean BathymetryFetchException; anything
    // else used to escape raw and crash the fetch/stitch pipeline instead
    // of being treated as one tile's transient failure.
    test(
      'invalid zip bytes (e.g. an HTML error page served as the asset) '
      'surface as a BathymetryFetchException, not a raw decode error',
      () async {
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'assets': {
                      'grid': {'href': 'https://example.org/tile_grid.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            '<html><body>502 Bad Gateway</body></html>',
            200,
          );
        });
        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 100),
          throwsA(isA<BathymetryFetchException>()),
        );
        // ZipDecoder reads non-zip bytes as an EMPTY archive rather than
        // throwing, which used to fall through to "no candidate covers this
        // tile" and cache a permanent gap from one bad download. The tile
        // must stay uncached so the next visit retries it.
        expect(
          await SwissBathyTileCacheRepository(db).hasCachedAnswer('2685_1240'),
          isFalse,
        );
      },
    );

    test(
      'stitches all tiles the requested spanMeters bounding box touches',
      () async {
        // Straddles the LV95 easting=2685000 tile boundary while a wide
        // northing margin keeps it inside a single northing tile (1245), so
        // spanMeters=200 needs exactly two adjacent tiles east-west. Both
        // tiles are the same lake (Zürichsee), so since #1764's fix they
        // share one items lookup and one asset href -- modeled here as one
        // zip with each tile's own named entry, exactly like the real
        // one-asset-per-lake shape (see the Bug 13/15 tests above).
        const boundaryPoint = GeoPoint(47.354865314, 8.563694834);

        const tileAGrid = '''
ncols 2
nrows 2
xllcorner 2684000
yllcorner 1245000
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';
        const tileBGrid = '''
ncols 2
nrows 2
xllcorner 2685000
yllcorner 1245000
cellsize 500
nodata_value -9999
410.0 410.0
410.0 -9999
''';

        var itemCalls = 0;
        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'assets': {
                      'grid': {'href': 'https://example.org/shared_lake.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          downloadCalls++;
          return http.Response.bytes(
            _zipOfMultiple({
              'swissBATHY3D_CHLV95_LN02_2684_1245.asc': tileAGrid,
              'swissBATHY3D_CHLV95_LN02_2685_1245.asc': tileBGrid,
            }),
            200,
          );
        });

        final grid = await source.fetch(boundaryPoint, spanMeters: 200);

        expect(itemCalls, 1);
        expect(downloadCalls, 1);
        expect(grid.rows, 2);
        expect(grid.cols, 4);

        // West tile (Z=400 -> depth 6.1) occupies the western columns, east
        // tile (Z=410 -> depth -3.9) the eastern ones: stitched side by
        // side, not overwritten or overlapping.
        expect(grid.depthAt(0, 0), closeTo(405.92 - 400.0, 1e-6));
        expect(grid.depthAt(1, 0), closeTo(405.92 - 400.0, 1e-6));
        expect(grid.depthAt(0, 2), closeTo(405.92 - 410.0, 1e-6));
        expect(grid.depthAt(1, 3), closeTo(405.92 - 410.0, 1e-6));
        // The east tile's nodata sentinel survives stitching as a gap.
        expect(grid.depthAt(0, 3), isNull);
      },
    );

    test(
      'a wide-span fetch converts each tile with ITS OWN lake\'s reference '
      'level, not the fetch center\'s (regression: Rotsee vs. '
      'Vierwaldstättersee, ~14.6 m depth error, Copilot review on #1756)',
      () async {
        // Real registered bboxes: Rotsee (a small, real, physically separate
        // lake) sits entirely inside Vierwaldstättersee's bounding box, so a
        // Rotsee-centered 8 km fetch reaches tiles that are genuinely
        // Vierwaldstättersee, not Rotsee -- confirmed live via
        // findSwissLake: tile 2666_1213 (this fetch's center) is Rotsee,
        // tile 2666_1215 (2 km north, still within the requested span) is
        // Vierwaldstättersee.
        const rotseeTileE = 2666;
        const rotseeTileN = 1213;
        const vierwaldstaetterTileN = 1215;
        final center = Lv95Transform.toWgs84(
          (rotseeTileE + 0.5) * 1000,
          (rotseeTileN + 0.5) * 1000,
        );
        final centerPoint = GeoPoint(center.latitude, center.longitude);
        expect(findSwissLake(centerPoint)?.name, 'Rotsee');

        // Both tiles carry the exact same raw LN02 elevation (400.0), so any
        // difference in the resulting depth can only come from which lake's
        // mean level was applied to convert it -- isolating the bug from
        // every other moving part.
        String tileAsc(int tileE, int tileN) =>
            'ncols 2\n'
            'nrows 2\n'
            'xllcorner ${tileE * 1000}\n'
            'yllcorner ${tileN * 1000}\n'
            'cellsize 500\n'
            'nodata_value -9999\n'
            '400.0 400.0\n'
            '400.0 400.0\n';

        // Since #1764's fix, the items lookup is queried once per LAKE (not
        // once per tile) using that lake's own registered bbox -- see
        // _findAssetCandidatesForLake. So the mock now tells Rotsee's and
        // Vierwaldstättersee's requests apart by which lake's own bbox was
        // actually requested, not by an ad-hoc per-tile latitude threshold.
        final rotseeBox = swissLakeLevels.firstWhere((l) => l.name == 'Rotsee');
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            final bbox = _requestedBbox(req);
            final isRotseeQuery = (bbox[1] - rotseeBox.minLat).abs() < 1e-3;
            final href = isRotseeQuery
                ? 'https://example.org/rotsee_tile.zip'
                : 'https://example.org/vw_tile.zip';
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': bbox,
                    'assets': {
                      'grid': {'href': href},
                    },
                  },
                ],
              }),
              200,
            );
          }
          final body = req.url.path.endsWith('vw_tile.zip')
              ? tileAsc(rotseeTileE, vierwaldstaetterTileN)
              : tileAsc(rotseeTileE, rotseeTileN);
          return http.Response.bytes(_zipOf('tile.asc', body), 200);
        });

        final grid = await source.fetch(centerPoint, spanMeters: 8000);

        final depths = grid.depthsMeters.whereType<double>().toSet();
        // Rotsee: 419.00 - 400.0. Vierwaldstättersee: 433.58 - 400.0. Before
        // the fix, every tile used the center's Rotsee level, so only the
        // first value would ever appear.
        expect(depths, contains(closeTo(419.00 - 400.0, 1e-6)));
        expect(depths, contains(closeTo(433.58 - 400.0, 1e-6)));
      },
    );

    test('multiple distinct tile coordinates that resolve to the same STAC '
        'asset href download and parse it only once', () async {
      // Regression test for the real Bug 12 symptom, reported via the
      // per-tile diagnostic panel: a fresh install, querying a wide span
      // around a real Walensee dive site, found every one of ~72 distinct
      // 1-km tile coordinates carrying byte-identical raw grid content.
      // The per-tile pipeline itself is stateless and correctly keyed
      // (verified by every other test in this file using genuinely
      // different hrefs per tile), so the only way distinct tile
      // coordinates legitimately end up with identical content is the
      // STAC server resolving them to the very same asset href — this
      // reproduces exactly that server behavior and verifies the fetch
      // still succeeds, still serves each tile its (correctly identical,
      // matching what the server actually said) grid, but stops
      // re-downloading and re-parsing that same zip once per tile
      // coordinate.
      //
      // Since #1764's fix, the items lookup itself is ALSO memoized per
      // lake (not just the download), so it now happens exactly once for
      // this whole span too -- superseding the original Bug 12 fix's
      // narrower "only the download is shared" scope.
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  // A real STAC item's own bbox can legitimately be wider
                  // than the 1-km tile bbox that was queried -- as long
                  // as it still overlaps every one of this fetch's tile
                  // queries, SwissStacClient._featureOverlaps accepts it
                  // for each of them, exactly like a genuinely
                  // lake-scale (not 1-km-scale) asset would.
                  'bbox': [8.0, 46.0, 10.0, 48.0],
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_tile.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 2500);

      expect(itemCalls, 1); // one lake, one shared items lookup
      expect(downloadCalls, 1); // and the shared href is fetched once
      expect(grid.sourceId, 'swissbathy3d');
    });

    test(
      'a single lake-wide asset is sliced per tile instead of caching the '
      'exact same whole-lake content under every tile it spans (Bug 13)',
      () async {
        // Regression test for the real Bug 13 symptom: a live STAC check
        // found swissBATHY3D publishes one asset per LAKE, not per 1-km
        // tile (already established by the Bug 12 fix's shared-href
        // dedup) -- e.g. all of Walensee in a single
        // "swissbathy3d_walensee" zip. Without slicing that shared raw
        // grid per tile, every tile coordinate within the lake cached and
        // returned the exact same whole-lake content regardless of its
        // own coordinates, which is why distant, genuinely different dive
        // sites on the same lake rendered identical meshes.
        //
        // The mocked asset spans three adjacent tiles with distinct,
        // tile-specific values; fetching the west and east tiles must
        // each recover only their own tile-sized slice, not the whole
        // three-tile asset and not each other's content.
        const cellsPerTile = 10;
        String row(double value) => List.filled(cellsPerTile, value).join(' ');
        final buffer = StringBuffer()
          ..writeln('ncols ${cellsPerTile * 3}')
          ..writeln('nrows $cellsPerTile')
          ..writeln('xllcorner 2685000')
          ..writeln('yllcorner 1240000')
          ..writeln('cellsize 100')
          ..writeln('nodata_value -9999');
        final dataRow = '${row(100.0)} ${row(150.0)} ${row(200.0)}';
        for (var r = 0; r < cellsPerTile; r++) {
          buffer.writeln(dataRow);
        }
        final wideGrid = buffer.toString();

        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    // Wide enough to overlap every tile bbox this test
                    // queries -- mirrors a genuinely lake-scale asset.
                    'bbox': [8.0, 46.0, 10.0, 48.0],
                    'assets': {
                      'grid': {'href': 'https://example.org/lake_wide.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          downloadCalls++;
          return http.Response.bytes(_zipOf('lake.asc', wideGrid), 200);
        });

        final west = Lv95Transform.toWgs84(2685500, 1240500); // tile 2685
        final east = Lv95Transform.toWgs84(2687500, 1240500); // tile 2687

        final westGrid = await source.fetch(
          GeoPoint(west.latitude, west.longitude),
          spanMeters: 100,
        );
        final eastGrid = await source.fetch(
          GeoPoint(east.latitude, east.longitude),
          spanMeters: 100,
        );

        // Separate fetch() calls each download their own copy (tile-level
        // caching, not asset-level -- see the dedicated Bug 12 test above
        // for within-one-fetch() sharing); what matters here is content.
        expect(downloadCalls, 2);

        // Each fetch recovered just its own 1-km tile's cells, not the
        // whole three-tile-wide asset.
        expect(westGrid.rows, cellsPerTile);
        expect(westGrid.cols, cellsPerTile);
        expect(eastGrid.rows, cellsPerTile);
        expect(eastGrid.cols, cellsPerTile);

        const referenceLevel = 405.92; // Zürichsee
        expect(westGrid.depthAt(0, 0), closeTo(referenceLevel - 100.0, 1e-9));
        expect(eastGrid.depthAt(0, 0), closeTo(referenceLevel - 200.0, 1e-9));
        // The exact Bug 13 symptom this guards against: two distinct,
        // far-apart tiles must not end up with identical content.
        expect(westGrid.depthAt(0, 0), isNot(eastGrid.depthAt(0, 0)));
      },
    );

    test('a zip asset containing several separate internal sub-tile grids is '
        'searched for the one that actually covers each requested tile, not '
        'just its first entry (Bug 15)', () async {
      // Regression test for the real Bug 15 symptom, reported via the
      // per-tile diagnostic panel after the Bug 13/14 fixes: a live
      // download of the actual swissBATHY3D zip found its own header
      // described only a ~1-km area, not the whole lake the Bug 13 fix
      // assumed a single asset always covered -- yet the STAC item's
      // bbox and the zip's filename both suggested lake-wide coverage.
      // The remaining explanation is that the zip holds several separate
      // `.asc` entries (swisstopo's own internal sub-tiling), and the
      // code only ever read the zip's FIRST matching entry -- so every
      // requested tile outside that one entry's own footprint came back
      // as a false "no data" gap, except the one tile that happened to
      // coincide with it. This mocks exactly that zip shape: three
      // separate `.asc` entries, each covering a different 1-km area
      // with its own distinct value, inside one asset.
      const cellsPerTile = 10;
      String row(double value) => List.filled(cellsPerTile, value).join(' ');
      String tileAsc(double xll, double value) =>
          'ncols $cellsPerTile\n'
          'nrows $cellsPerTile\n'
          'xllcorner $xll\n'
          'yllcorner 1240000\n'
          'cellsize 100\n'
          'nodata_value -9999\n'
          '${List.filled(cellsPerTile, row(value)).join('\n')}\n';

      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  // Wide enough to overlap every tile bbox this test
                  // queries -- mirrors the real STAC item's declared,
                  // lake-scale bbox.
                  'bbox': [8.0, 46.0, 10.0, 48.0],
                  'assets': {
                    'grid': {'href': 'https://example.org/lake_zip.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(
          _zipOfMultiple({
            // The FIRST entry the zip lists covers tile 2685 only --
            // exactly what a "read only the zip's first entry" bug would
            // return for every one of the three tile requests below.
            'first.asc': tileAsc(2685000, 111.0),
            'second.asc': tileAsc(2687000, 222.0),
            'third.asc': tileAsc(2689000, 333.0),
          }),
          200,
        );
      });

      final first = Lv95Transform.toWgs84(2685500, 1240500); // tile 2685
      final second = Lv95Transform.toWgs84(2687500, 1240500); // tile 2687
      final third = Lv95Transform.toWgs84(2689500, 1240500); // tile 2689

      final firstGrid = await source.fetch(
        GeoPoint(first.latitude, first.longitude),
        spanMeters: 100,
      );
      final secondGrid = await source.fetch(
        GeoPoint(second.latitude, second.longitude),
        spanMeters: 100,
      );
      final thirdGrid = await source.fetch(
        GeoPoint(third.latitude, third.longitude),
        spanMeters: 100,
      );

      // Separate fetch() calls each download their own copy (tile-level
      // caching, not asset-level).
      expect(downloadCalls, 3);

      const referenceLevel = 405.92; // Zürichsee
      expect(firstGrid.depthAt(0, 0), closeTo(referenceLevel - 111.0, 1e-9));
      expect(secondGrid.depthAt(0, 0), closeTo(referenceLevel - 222.0, 1e-9));
      expect(thirdGrid.depthAt(0, 0), closeTo(referenceLevel - 333.0, 1e-9));
      // The exact Bug 15 symptom this guards against: only the entry
      // matching the FIRST tile's own footprint must resolve to it --
      // the second and third tiles must not silently fall back to that
      // same first zip entry's content.
      expect(secondGrid.depthAt(0, 0), isNot(firstGrid.depthAt(0, 0)));
      expect(thirdGrid.depthAt(0, 0), isNot(firstGrid.depthAt(0, 0)));
      expect(secondGrid.depthAt(0, 0), isNot(thirdGrid.depthAt(0, 0)));
    });

    test('only parses zip entries whose filename-declared tile is near the '
        'requested one, never a distant entry that happens to share the '
        'asset -- proven by giving the distant entry unparseable content '
        'that would blow up the whole fetch if it were ever read', () async {
      // Regression test for the selective-parse optimization added after a
      // live measurement found a large lake's asset zip (Bodensee: 751
      // entries, 237 MB) takes tens of seconds and ~1 GB of RAM to parse in
      // full just to answer one 1-km tile's query. If the filename-based
      // prefilter in extractGridZipTextsFiltered ever regresses to "parse
      // everything regardless of name", this test fails loudly (a
      // FormatException from the garbage entry) instead of silently, since
      // functional correctness alone (Bug 15's test) cannot tell "parsed
      // and discarded" apart from "never parsed".
      const cellsPerTile = 4;
      String row(double value) => List.filled(cellsPerTile, value).join(' ');
      String tileAsc(int tileE, int tileN, double value) =>
          'ncols $cellsPerTile\n'
          'nrows $cellsPerTile\n'
          'xllcorner ${tileE * 1000}\n'
          'yllcorner ${tileN * 1000}\n'
          'cellsize 250\n'
          'nodata_value -9999\n'
          '${List.filled(cellsPerTile, row(value)).join('\n')}\n';

      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': [8.0, 46.0, 10.0, 48.0],
                  'assets': {
                    'grid': {'href': 'https://example.org/lake_wide.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(
          _zipOfMultiple({
            // Matches the requested tile (2685_1240, see zurichseePoint's
            // own tile fixture at the top of this file).
            'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
              2685,
              1240,
              111.0,
            ),
            // 15 tiles away -- well outside the ±1 neighborhood -- and
            // deliberately not valid ESRI ASCII grid content at all. If
            // this entry is ever decompressed and handed to
            // EsriAsciiGridParser.parseRaw, the whole fetch throws.
            'swissBATHY3D_CHLV95_LN02_2700_1240.asc': 'not a valid grid at all',
          }),
          200,
        );
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      expect(downloadCalls, 1);
      const referenceLevel = 405.92; // Zürichsee
      expect(grid.depthAt(0, 0), closeTo(referenceLevel - 111.0, 1e-9));
    });

    test('two distinct tiles requested within one fetch() call that share an '
        'asset href each resolve their own filename-filtered entry, not a '
        'neighboring tile\'s (regression: sharing the FILTERED/parsed '
        'result across tiles -- rather than just the downloaded bytes -- '
        'would silently starve whichever tile\'s entry was not part of the '
        'other\'s neighborhood)', () async {
      const cellsPerTile = 4;
      String row(double value) => List.filled(cellsPerTile, value).join(' ');
      String tileAsc(int tileE, int tileN, double value) =>
          'ncols $cellsPerTile\n'
          'nrows $cellsPerTile\n'
          'xllcorner ${tileE * 1000}\n'
          'yllcorner ${tileN * 1000}\n'
          'cellsize 250\n'
          'nodata_value -9999\n'
          '${List.filled(cellsPerTile, row(value)).join('\n')}\n';

      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': [8.0, 46.0, 10.0, 48.0],
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_lake.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(
          _zipOfMultiple({
            'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
              2685,
              1240,
              111.0,
            ),
            // 3 tiles east: outside tile 2685's own ±1 neighborhood
            // (2684-2686), so the pre-fix (sharing a single filtered
            // result across every tile in the fetch) would have this
            // entry available only to whichever tile's request happened
            // to trigger the download first.
            'swissBATHY3D_CHLV95_LN02_2688_1240.asc': tileAsc(
              2688,
              1240,
              222.0,
            ),
          }),
          200,
        );
      });

      final center = Lv95Transform.toWgs84(2687000, 1240500);
      // Wide enough to span both tile 2685 and tile 2688 (and the tiles in
      // between/around them) in a single fetch() call, so both requests
      // share one `sharedZipBytes` entry for this href.
      await source.fetch(
        GeoPoint(center.latitude, center.longitude),
        spanMeters: 2400,
      );
      expect(downloadCalls, 1);

      final tileCache = SwissBathyTileCacheRepository(db);
      final west = await tileCache.read('2685_1240');
      final east = await tileCache.read('2688_1240');
      const referenceLevel = 405.92; // Zürichsee
      expect(west!.grid.depthAt(0, 0), closeTo(referenceLevel - 111.0, 1e-9));
      expect(east!.grid.depthAt(0, 0), closeTo(referenceLevel - 222.0, 1e-9));
    });

    test('falls through to the next STAC candidate when the first one\'s '
        'declared bbox overlaps but its actual downloaded content does not '
        '(Bug 14)', () async {
      // Regression test for the real Bug 14 symptom, reported after the
      // Bug 13 fix: almost every tile in a wide-span fetch came back as
      // "no swissBATHY3D tile here" even though the coordinate was
      // confirmed, by a live STAC check, to sit kilometers inside a
      // lake-wide item's own declared bbox. extractRawEsriSubgrid's row/
      // col math itself checks out against the real coordinates (see the
      // class doc), so the actual defect is one layer up: findAsset()
      // trusted the FIRST feature whose declared bbox merely claimed to
      // overlap, and never checked whether its real, downloaded raster
      // (its own xllcorner/yllcorner/ncols/nrows) covered the tile at
      // all. A declared bbox can be coarser -- or simply wrong -- than
      // the file it labels.
      //
      // Here the STAC response lists two candidates for the requested
      // tile's bbox: the first "claims" to overlap but its real content
      // sits far away (a decoy, like the wrong-tile symptom that inspired
      // Bug 6's bbox check -- except this time the item's own declared
      // bbox is the thing lying, not the server's spatial filter). The
      // second candidate's real content genuinely covers the tile. The
      // fetch must recover the second candidate's data, not treat the
      // first's mismatch as a definitive "no tile here".
      const decoyGrid = '''
ncols 4
nrows 4
xllcorner 2900000
yllcorner 1400000
cellsize 100
nodata_value -9999
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
''';

      var itemCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          final requestedBbox = _requestedBbox(req);
          return http.Response(
            jsonEncode({
              'features': [
                {
                  // Declares overlap with the query, but its real
                  // content (above) sits nowhere near it.
                  'bbox': requestedBbox,
                  'assets': {
                    'grid': {'href': 'https://example.org/decoy.zip'},
                  },
                },
                {
                  'bbox': requestedBbox,
                  'assets': {
                    'grid': {'href': 'https://example.org/real.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path.endsWith('decoy.zip')) {
          return http.Response.bytes(_zipOf('tile.asc', decoyGrid), 200);
        }
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      expect(itemCalls, 1);
      expect(grid.sourceId, 'swissbathy3d');
      expect(grid.rows, 4);
      expect(grid.cols, 4);
      const referenceLevel = 405.92; // Zürichsee
      // gridBody's cell (0, 0) resolves to 408.0 once the parser's south-
      // first row flip is applied to the fixture's data lines; what
      // matters here is that it is the fixture's real content, not the
      // decoy's uniform 1.0 everywhere.
      expect(grid.depthAt(0, 0), closeTo(referenceLevel - 408.0, 1e-9));
    });

    test('skips a candidate whose OWN declared bbox does not reach the '
        'requested tile without even downloading it (GitHub Copilot '
        'review: since #1764 queries STAC per LAKE rather than per tile, '
        'a genuinely different neighboring lake\'s asset can pass the '
        'wider lake-level bbox check yet still declare a bbox that never '
        'reaches this specific tile)', () async {
      var farAwayDownloads = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  // Inside Zürichsee's own registered bbox (lat
                  // 47.19-47.36, lon 8.55-8.85) -- so it survives the
                  // existing lake-level query-bbox check -- but nowhere
                  // near zurichseePoint's own tile (lon ~8.569), at the
                  // opposite edge of that same generous lake box.
                  'bbox': [8.80, 47.30, 8.82, 47.32],
                  'assets': {
                    'grid': {'href': 'https://example.org/far_away.zip'},
                  },
                },
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/real.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path.endsWith('far_away.zip')) {
          farAwayDownloads++;
          return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
        }
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      expect(farAwayDownloads, 0);
      expect(grid.depthAt(0, 0), closeTo(405.92 - 408.0, 1e-9));
    });

    test('treats the tile as a genuine gap only once every candidate\'s real '
        'content has been checked and none of them overlap (Bug 14)', () async {
      const decoyGrid = '''
ncols 4
nrows 4
xllcorner 2900000
yllcorner 1400000
cellsize 100
nodata_value -9999
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
''';

      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          final requestedBbox = _requestedBbox(req);
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': requestedBbox,
                  'assets': {
                    'grid': {'href': 'https://example.org/decoy1.zip'},
                  },
                },
                {
                  'bbox': requestedBbox,
                  'assets': {
                    'grid': {'href': 'https://example.org/decoy2.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', decoyGrid), 200);
      });

      await expectLater(
        source.fetch(zurichseePoint, spanMeters: 100),
        throwsA(isA<BathymetryNoDataException>()),
      );
      // Both candidates' real content was checked before giving up.
      expect(downloadCalls, 2);
    });

    test('the query coordinate stays inside the stitched mosaic\'s rendered '
        'bounds, at realistic tile resolution and tile count', () async {
      // The 3D scene always places the dive site marker at (0,0) in a
      // frame centered on the exact query coordinate (see
      // SiteSeascapeGeometryService._sitePin / BathymetryTerrainBuilder.
      // enuBounds), so the terrain mesh built from a stitched mosaic must
      // actually enclose that coordinate -- otherwise the marker renders
      // outside the mesh it is supposed to sit on.
      final center = zurichseePoint;
      final centerLv95 = Lv95Transform.fromWgs84(
        center.latitude,
        center.longitude,
      );
      final baseTileE = (centerLv95.easting / 1000).floor();
      final baseTileN = (centerLv95.northing / 1000).floor();

      const cellsize = 2.0;
      const cellsPerTile = 500; // swissBATHY3D's real 1 km / 2 m tiling

      String tileGrid(int tileE, int tileN) {
        final row = List.filled(cellsPerTile, '400.0').join(' ');
        final buffer = StringBuffer()
          ..writeln('ncols $cellsPerTile')
          ..writeln('nrows $cellsPerTile')
          ..writeln('xllcorner ${tileE * 1000}')
          ..writeln('yllcorner ${tileN * 1000}')
          ..writeln('cellsize $cellsize')
          ..writeln('nodata_value -9999');
        for (var r = 0; r < cellsPerTile; r++) {
          buffer.writeln(row);
        }
        return buffer.toString();
      }

      final tileKeys = <String>[
        for (var tN = baseTileN - 1; tN <= baseTileN + 1; tN++)
          for (var tE = baseTileE - 1; tE <= baseTileE + 1; tE++) '${tE}_$tN',
      ];
      final tileBodies = {
        for (final key in tileKeys)
          key: tileGrid(
            int.parse(key.split('_')[0]),
            int.parse(key.split('_')[1]),
          ),
      };

      // All nine tiles are the same lake, so since #1764's fix they share
      // one items lookup and one href -- modeled as one zip with each
      // tile's own named entry, exactly like the real one-asset-per-lake
      // shape (see the Bug 13/15 tests above).
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_lake.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(
          _zipOfMultiple({
            for (final key in tileKeys)
              'swissBATHY3D_CHLV95_LN02_$key.asc': tileBodies[key]!,
          }),
          200,
        );
      });

      final grid = await source.fetch(center, spanMeters: 2500);
      final box = BathymetryTerrainBuilder.enuBounds(grid, center);

      expect(box.minEast, lessThanOrEqualTo(0));
      expect(box.maxEast, greaterThanOrEqualTo(0));
      expect(box.minNorth, lessThanOrEqualTo(0));
      expect(box.maxNorth, greaterThanOrEqualTo(0));
    });

    test('a STAC server that ignores bbox filtering and always answers with an '
        'unrelated tile fails the fetch instead of silently returning a mesh '
        'that does not actually cover the query coordinate', () async {
      // Regression test for the real Bug 6 symptom: the rendered terrain
      // looked like genuine, plausible swissBATHY3D data, but the dive
      // site marker (placed at the exact query coordinate, per
      // BathymetryTerrainBuilder.enuBounds / SiteSeascapeGeometryService)
      // sat far outside it. That can only happen if fetch() returns a
      // grid whose real geographic footprint does not actually contain
      // the query coordinate -- which is exactly what happens if
      // SwissStacClient trusts the server's spatial filtering blindly and
      // the server (bug, unsupported bbox param, or a differently-shaped
      // items response than assumed -- never verified live, see
      // SwissStacClient's class doc) answers every tile lookup with the
      // same unrelated item regardless of the requested bbox.
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          // A real item, but for a location nowhere near any of the 9x9
          // tiles this fetch actually asked about (its own declared bbox
          // sits far from every requested tile bbox).
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': [8.9, 46.0, 8.91, 46.01],
                  'assets': {
                    'grid': {'href': 'https://example.org/unrelated.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      await expectLater(
        source.fetch(zurichseePoint, spanMeters: 2000),
        throwsA(isA<BathymetryNoDataException>()),
      );
      // One shared items lookup for the whole lake (#1764) -- and even the
      // unrelated item's own declared bbox does not overlap Zürichsee's
      // registered bbox, so SwissStacClient's own client-side overlap
      // check (_featureOverlaps) already rejects it...
      expect(itemCalls, 1);
      // ...so the mismatched asset was never downloaded and spliced into
      // the mosaic at all.
      expect(downloadCalls, 0);
    });

    test('a transient failure on one tile fails the whole fetch, even when a '
        'neighboring tile already succeeded, so the outer repository never '
        'caches a partial grid as a complete, definitive answer (regression: '
        'with minKnownFraction at 0.0, a span that mostly failed transiently '
        'but had one wet tile survive would otherwise pass every floor and '
        'get cached as "ok", permanently starving the failed tiles of a '
        'retry -- Copilot review)', () async {
      // Since #1764's fix shares one items lookup per LAKE (not per tile)
      // within a single fetch() call, a mixed success/failure outcome
      // across two tiles of the SAME lake can no longer happen at the
      // network layer -- both would share the one lookup's single fate.
      // This demonstrates the same regression across two different real
      // lakes instead, reusing the Rotsee/Vierwaldstättersee geometry from
      // the reference-level regression test above: Rotsee's shared lookup
      // always succeeds; Vierwaldstättersee's fails once (a one-off
      // hiccup that becomes likely once a single view can need several
      // lakes' worth of lookups) and recovers on retry.
      const rotseeTileE = 2666;
      const rotseeTileN = 1213;
      const vierwaldstaetterTileN = 1215;
      final center = Lv95Transform.toWgs84(
        (rotseeTileE + 0.5) * 1000,
        (rotseeTileN + 0.5) * 1000,
      );
      final centerPoint = GeoPoint(center.latitude, center.longitude);
      expect(findSwissLake(centerPoint)?.name, 'Rotsee');

      String tileAsc(int tileE, int tileN) =>
          'ncols 2\n'
          'nrows 2\n'
          'xllcorner ${tileE * 1000}\n'
          'yllcorner ${tileN * 1000}\n'
          'cellsize 500\n'
          'nodata_value -9999\n'
          '400.0 400.0\n'
          '400.0 400.0\n';

      final rotseeBox = swissLakeLevels.firstWhere((l) => l.name == 'Rotsee');

      var rotseeItemCalls = 0;
      var vwItemCalls = 0;
      var rotseeDownloads = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          final bbox = _requestedBbox(req);
          final isRotseeQuery = (bbox[1] - rotseeBox.minLat).abs() < 1e-3;
          if (isRotseeQuery) {
            rotseeItemCalls++;
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': bbox,
                    'assets': {
                      'grid': {'href': 'https://example.org/rotsee_tile.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          vwItemCalls++;
          // Fails only on the first attempt -- a one-off network hiccup
          // that has since recovered by the retry below.
          if (vwItemCalls == 1) return http.Response('server error', 500);
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': bbox,
                  'assets': {
                    'grid': {'href': 'https://example.org/vw_tile.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path.endsWith('vw_tile.zip')) {
          return http.Response.bytes(
            _zipOf('tile.asc', tileAsc(rotseeTileE, vierwaldstaetterTileN)),
            200,
          );
        }
        rotseeDownloads++;
        return http.Response.bytes(
          _zipOf('tile.asc', tileAsc(rotseeTileE, rotseeTileN)),
          200,
        );
      });

      await expectLater(
        source.fetch(centerPoint, spanMeters: 8000),
        throwsA(isA<BathymetryFetchException>()),
      );
      expect(rotseeItemCalls, 1);
      expect(rotseeDownloads, 1);

      // Rotsee's own success is still durably cached even though the
      // overall fetch threw -- a retry only re-queries the LAKE that
      // actually failed (Vierwaldstättersee), not every tile of the span.
      final again = await source.fetch(centerPoint, spanMeters: 8000);
      expect(rotseeItemCalls, 1);
      expect(rotseeDownloads, 1);
      final depths = again.depthsMeters.whereType<double>().toSet();
      expect(depths, contains(closeTo(419.00 - 400.0, 1e-6)));
      expect(depths, contains(closeTo(433.58 - 400.0, 1e-6)));
    });

    test(
      'a single shared metadata-lookup failure is logged once, not once '
      'per tile sharing it (GitHub Copilot review: up to 81 tiles of the '
      'same lake sharing one failed lookup used to each log their own '
      'near-identical warning line, flooding the persistent log file)',
      () async {
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            return http.Response('server error', 500);
          }
          return http.Response('', 404);
        });

        final failureWarnings = <LogEntry>[];
        final subscription = LoggerService.logStream.listen((entry) {
          if (entry.level == LogLevel.warning &&
              entry.message.contains('failed')) {
            failureWarnings.add(entry);
          }
        });

        // A wide span over a single lake: every tile shares the SAME
        // failed metadata lookup (#1764), so without deduplication this
        // would log one warning per tile instead of one for the whole
        // call.
        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 8000),
          throwsA(isA<BathymetryFetchException>()),
        );
        await subscription.cancel();

        expect(failureWarnings, hasLength(1));
      },
    );

    // A tile number tells where a dive site is, to about a kilometre, and the
    // log can go along with a problem report (issue #6239).
    test(
      'neither the log nor the exception tells which tiles failed',
      () async {
        final source = buildSource((_) async => http.Response('error', 500));
        final messages = <String>[];
        final subscription = LoggerService.logStream.listen(
          (entry) => messages.add(entry.message),
        );
        addTearDown(subscription.cancel);

        try {
          await source.fetch(zurichseePoint, spanMeters: 8000);
          fail('The fetch should fail');
        } on BathymetryFetchException catch (e) {
          messages.add('$e');
        }

        expect(messages.where((m) => m.contains('tile')), isNotEmpty);
        expect(
          messages.where((m) => m.contains(RegExp(r'\d{4}_\d{4}|\d{4}\.\.'))),
          isEmpty,
        );
      },
    );

    test('throws when every tile in the span fails transiently, so the '
        'resolver falls through instead of caching a false negative', () async {
      const boundaryPoint = GeoPoint(47.354865314, 8.563694834);
      var itemCalls = 0;
      final source = buildSource((req) async {
        itemCalls++;
        return http.Response('server error', 500);
      });

      await expectLater(
        source.fetch(boundaryPoint, spanMeters: 200),
        throwsA(isA<BathymetryFetchException>()),
      );
      // One shared lake, so one shared (failed) items lookup for the whole
      // span, not one per tile (#1764).
      expect(itemCalls, 1);
    });

    test('two tiles of the SAME lake -- sharing one items lookup and one '
        'download (#1764) -- can still fail independently at the '
        'parse/slice stage: a corrupt entry for one tile does not take '
        'down its neighbor, and only the corrupt tile\'s key is reported '
        'failed', () async {
      // A and B are 6 tiles apart in easting -- well outside
      // extractGridZipTextsFiltered's own +/-1-tile filename-proximity
      // window, so each tile's OWN _downloadAndParseFiltered call only
      // ever decompresses its own entry, never its neighbor's (a smaller
      // separation would fold both entries into BOTH tiles' filtered set
      // and B's corrupt content would take A down too, defeating the
      // point of this test).
      const tileAE = 2684;
      const tileBE = 2690;
      const tileN = 1245;
      final center = Lv95Transform.toWgs84(
        (tileAE + tileBE) / 2 * 1000 + 500,
        tileN * 1000 + 500,
      );
      final centerPoint = GeoPoint(center.latitude, center.longitude);
      const tileAGrid = '''
ncols 2
nrows 2
xllcorner 2684000
yllcorner 1245000
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_lake.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(
          _zipOfMultiple({
            'swissBATHY3D_CHLV95_LN02_${tileAE}_$tileN.asc': tileAGrid,
            // Not a valid ESRI ASCII grid at all -- EsriAsciiGridParser
            // throws FormatException('missing ESRI header: ncols') on it.
            'swissBATHY3D_CHLV95_LN02_${tileBE}_$tileN.asc': 'not a grid',
          }),
          200,
        );
      });

      // Wide enough to reach both A (2684) and B (2690) in one span.
      await expectLater(
        source.fetch(centerPoint, spanMeters: 7000),
        throwsA(isA<BathymetryFetchException>()),
      );
      // Shared lake, so the items lookup and the zip download both still
      // happened only once, even though one of the two tiles inside that
      // shared zip failed to parse.
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      // Tile A's own success is still durably cached despite the overall
      // throw -- checked directly rather than via a second fetch() call,
      // since tile B's corrupt entry is a deterministic parse failure
      // (unlike a transient network error, retrying it would just fail
      // again the exact same way).
      final tileCache = SwissBathyTileCacheRepository(db);
      final cachedA = await tileCache.read(
        '${tileAE}_$tileN',
        expectedReferenceLevelMeters: 405.92,
      );
      expect(cachedA, isNotNull);
      expect(cachedA!.grid.depthAt(0, 0), closeTo(405.92 - 400.0, 1e-6));
      final cachedB = await tileCache.read(
        '${tileBE}_$tileN',
        expectedReferenceLevelMeters: 405.92,
      );
      expect(cachedB, isNull);
    });

    test('a missing tile inside the span is a gap, not a crash, when at least '
        'one neighboring tile has data', () async {
      // Same boundary point/span as above, but this time the shared
      // lake-wide asset's zip holds an entry for the west tile only -- the
      // east tile is a genuine coverage gap within an asset that does
      // otherwise cover the lake (since #1764's fix, both tiles share one
      // items lookup and one href, so a per-tile gap can only come from
      // the downloaded content itself, not from the items response).
      const boundaryPoint = GeoPoint(47.354865314, 8.563694834);
      const tileAGrid = '''
ncols 2
nrows 2
xllcorner 2684000
yllcorner 1245000
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';

      var itemCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_lake.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(
          _zipOfMultiple({'swissBATHY3D_CHLV95_LN02_2684_1245.asc': tileAGrid}),
          200,
        );
      });

      final grid = await source.fetch(boundaryPoint, spanMeters: 200);

      expect(itemCalls, 1);
      expect(grid.rows, 2);
      expect(grid.cols, 2);
      expect(grid.depthAt(0, 0), closeTo(405.92 - 400.0, 1e-6));
    });

    test('a wide span never has more than one items request in flight at '
        'once, since every one of its tiles shares the same lake\'s single '
        'memoized lookup (#1764) -- superseding the old per-tile concurrency '
        'cap, which this same 9-tile span used to exercise up to '
        'maxConcurrentTileRequests before that fix', () async {
      // 3x3 = 9 tiles for spanMeters 2500 (matches the realistic-tile-
      // count stitching test above), all inside the same lake. Before
      // #1764, each tile fired its own items request and a bounded worker
      // pool capped how many ran at once; now every one of the 9 shares
      // one memoized lookup, so at most one ever reaches the network
      // regardless of maxConcurrentTileRequests. _runBounded's general
      // boundedness for genuinely independent lookups is still exercised
      // by the Rotsee/Vierwaldstättersee-style multi-lake tests elsewhere
      // in this file.
      var active = 0;
      var peak = 0;
      var calls = 0;
      final gate = Completer<void>();

      final source = buildSource((req) async {
        calls++;
        active += 1;
        if (active > peak) peak = active;
        await gate.future;
        active -= 1;
        // Reports "no data here" once released, so the fetch fails
        // cleanly -- this test only cares how many requests were ever in
        // flight, not the resulting grid.
        return http.Response(jsonEncode({'features': []}), 200);
      });

      final pending = source.fetch(zurichseePoint, spanMeters: 2500);

      // Yield repeatedly so every one of the 9 tile tasks gets a chance to
      // reach the (shared) lookup before it is released.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(peak, 1);
      expect(calls, 1);

      gate.complete();
      await expectLater(pending, throwsA(isA<BathymetryNoDataException>()));
    });

    test('a tile already cached from an earlier fetch is served without a '
        'repeat network call when a later, wider fetch spans it alongside a '
        'genuinely new neighboring tile', () async {
      // Same boundary point/span/tiles as the stitching test above: both
      // tiles are the same lake, sharing one items lookup and one href
      // (#1764), modeled as one zip with each tile's own named entry.
      const boundaryPoint = GeoPoint(47.354865314, 8.563694834);
      const tileAGrid = '''
ncols 2
nrows 2
xllcorner 2684000
yllcorner 1245000
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';
      const tileBGrid = '''
ncols 2
nrows 2
xllcorner 2685000
yllcorner 1245000
cellsize 500
nodata_value -9999
410.0 410.0
410.0 410.0
''';

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/shared_lake.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(
          _zipOfMultiple({
            'swissBATHY3D_CHLV95_LN02_2684_1245.asc': tileAGrid,
            'swissBATHY3D_CHLV95_LN02_2685_1245.asc': tileBGrid,
          }),
          200,
        );
      });

      // Narrow fetch centered well inside tile A only (not at the
      // boundary), caching just that one tile -- mirrors an earlier visit
      // to a dive site before this wider one.
      final tileACenter = Lv95Transform.toWgs84(2684500, 1245500);
      await source.fetch(
        GeoPoint(tileACenter.latitude, tileACenter.longitude),
        spanMeters: 100,
      );
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      // Wider fetch spans both tile A (already cached) and tile B (new).
      // The concurrency limit applies to the pool of tasks, but a
      // cache-hit task resolves without ever reaching the network, so
      // only tile B should trigger a fresh STAC lookup and download.
      final grid = await source.fetch(boundaryPoint, spanMeters: 200);
      expect(itemCalls, 2);
      expect(downloadCalls, 2);
      expect(grid.cols, 4);
    });
  });

  group(
    'SwissBathy3dSource pre-caching sibling dive sites (#1764 follow-up)',
    () {
      // Fire-and-forget (see fetch()'s own doc): pumpEventQueue drains the
      // microtasks/timers the background pre-cache pass runs on, since
      // fetch()'s own returned Future does not wait for it.
      Future<void> settle() => pumpEventQueue();

      String tileAsc(int tileE, int tileN, double value) =>
          'ncols 2\n'
          'nrows 2\n'
          'xllcorner ${tileE * 1000}\n'
          'yllcorner ${tileN * 1000}\n'
          'cellsize 500\n'
          'nodata_value -9999\n'
          '$value $value\n'
          '$value $value\n';

      test('another known site on the SAME lake, outside the fetched span, '
          'gets its own tile cached from the already-downloaded asset -- no '
          'extra items lookup or download', () async {
        // zurichseePoint's own tile is 2685_1240 (see file header); this
        // sibling is a different, distant tile still inside Zürichsee's
        // registered bbox, that a spanMeters: 100 fetch never touches on its
        // own.
        final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
        final siblingPoint = GeoPoint(
          siblingWgs84.latitude,
          siblingWgs84.longitude,
        );
        expect(findSwissLake(siblingPoint)?.name, 'Zürichsee');

        var itemCalls = 0;
        var downloadCalls = 0;
        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                itemCalls++;
                return http.Response(
                  jsonEncode({
                    'features': [
                      {
                        'bbox': _requestedBbox(req),
                        'assets': {
                          'grid': {
                            'href': 'https://example.org/shared_lake.zip',
                          },
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              downloadCalls++;
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                    2685,
                    1240,
                    100.0,
                  ),
                  'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                    2690,
                    1245,
                    200.0,
                  ),
                }),
                200,
              );
            }),
          ),
          knownSiteLocations: () async => [siblingPoint],
        );

        await source.fetch(zurichseePoint, spanMeters: 100);
        await settle();

        final tileCache = SwissBathyTileCacheRepository(db);
        final cached = await tileCache.read(
          '2690_1245',
          expectedReferenceLevelMeters: 405.92,
        );
        expect(cached, isNotNull);
        expect(cached!.grid.depthAt(0, 0), closeTo(405.92 - 200.0, 1e-9));
        // The sibling's tile came out of the SAME lookup and download the
        // requested tile already triggered -- neither count grew.
        expect(itemCalls, 1);
        expect(downloadCalls, 1);
      });

      test('a known site on a DIFFERENT lake is left untouched', () async {
        // Rotsee, nowhere near Zürichsee -- see the reference-level
        // regression test above for this coordinate's provenance.
        const rotseeTileE = 2666;
        const rotseeTileN = 1213;
        final rotseeWgs84 = Lv95Transform.toWgs84(
          (rotseeTileE + 0.5) * 1000,
          (rotseeTileN + 0.5) * 1000,
        );
        final rotseePoint = GeoPoint(
          rotseeWgs84.latitude,
          rotseeWgs84.longitude,
        );
        expect(findSwissLake(rotseePoint)?.name, 'Rotsee');

        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                return http.Response(
                  jsonEncode({
                    'features': [
                      {
                        'bbox': _requestedBbox(req),
                        'assets': {
                          'grid': {
                            'href': 'https://example.org/shared_lake.zip',
                          },
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                    2685,
                    1240,
                    100.0,
                  ),
                }),
                200,
              );
            }),
          ),
          knownSiteLocations: () async => [rotseePoint],
        );

        await source.fetch(zurichseePoint, spanMeters: 100);
        await settle();

        final tileCache = SwissBathyTileCacheRepository(db);
        final cached = await tileCache.read(
          '${rotseeTileE}_$rotseeTileN',
          expectedReferenceLevelMeters: 419.00,
        );
        expect(cached, isNull);
      });

      test('a sibling site still gets its own real data even though the '
          'fetch-center tile itself resolved to no data (GitHub Copilot '
          'review: candidates are shared per LAKE, but each tile -- '
          'including every sibling -- still re-checks its OWN entry '
          'proximity and content coverage independently)', () async {
        // The fetched tile (2685_1240) has NO matching zip entry at all,
        // so its own resolution is a genuine "no data" gap -- while the
        // sibling (2690_1245), five tiles away, has a real entry. Sharing
        // the (non-empty) asset CANDIDATES list between them must not
        // make the sibling inherit the center tile's own "no data"
        // verdict.
        final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
        final siblingPoint = GeoPoint(
          siblingWgs84.latitude,
          siblingWgs84.longitude,
        );

        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                return http.Response(
                  jsonEncode({
                    'features': [
                      {
                        'bbox': _requestedBbox(req),
                        'assets': {
                          'grid': {
                            'href': 'https://example.org/shared_lake.zip',
                          },
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              // Only the SIBLING's own tile has a matching entry -- the
              // fetched tile (2685_1240) has none, so it must resolve to
              // a genuine gap regardless of this non-empty candidates
              // list.
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                    2690,
                    1245,
                    200.0,
                  ),
                }),
                200,
              );
            }),
          ),
          knownSiteLocations: () async => [siblingPoint],
        );

        // The fetch center's own tile is a genuine, single-tile gap (no
        // entry at all), so fetch() itself throws -- fire-and-forget
        // precaching is deliberately dispatched BEFORE that throw (see
        // fetch()'s own doc) and must still run regardless.
        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 100),
          throwsA(isA<BathymetryNoDataException>()),
        );
        await settle();

        final tileCache = SwissBathyTileCacheRepository(db);
        final siblingCached = await tileCache.read(
          '2690_1245',
          expectedReferenceLevelMeters: 405.92,
        );
        expect(siblingCached, isNotNull);
        expect(
          siblingCached!.grid.depthAt(0, 0),
          closeTo(405.92 - 200.0, 1e-9),
        );
      });

      test('a transient failure on the fetch-center tile does not trigger '
          'pre-caching for its known siblings (GitHub Copilot review: '
          'marking a lake "fresh" on a failed attempt let the precache '
          'pass retry that same failing lookup once per known sibling, '
          'instead of leaving it to the caller\'s own retry)', () async {
        final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
        final siblingPoint = GeoPoint(
          siblingWgs84.latitude,
          siblingWgs84.longitude,
        );

        var itemCalls = 0;
        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                itemCalls++;
                return http.Response('server error', 500);
              }
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                    2690,
                    1245,
                    200.0,
                  ),
                }),
                200,
              );
            }),
          ),
          knownSiteLocations: () async => [siblingPoint],
        );

        await expectLater(
          source.fetch(zurichseePoint, spanMeters: 100),
          throwsA(isA<BathymetryFetchException>()),
        );
        await settle();

        // The precache pass never fired: only the fetch-center tile's
        // own (failed) attempt hit the metadata endpoint.
        expect(itemCalls, 1);

        final tileCache = SwissBathyTileCacheRepository(db);
        final siblingCached = await tileCache.read(
          '2690_1245',
          expectedReferenceLevelMeters: 405.92,
        );
        expect(siblingCached, isNull);
      });

      test('a stale tile that actually re-downloads a changed asset also '
          'triggers pre-caching for sibling sites, not just a first-ever '
          'fetch (GitHub Copilot review)', () async {
        final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
        final siblingPoint = GeoPoint(
          siblingWgs84.latitude,
          siblingWgs84.longitude,
        );

        var version = 1;
        Future<http.Response> handler(http.Request req) async {
          if (req.url.path.endsWith('/items')) {
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'properties': {
                      'datetime': version == 1
                          ? '2023-01-01T00:00:00Z'
                          : '2024-06-01T00:00:00Z',
                    },
                    'assets': {
                      'grid': {'href': 'https://example.org/shared_lake.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response.bytes(
            _zipOfMultiple({
              'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                2685,
                1240,
                version == 1 ? 100.0 : 150.0,
              ),
              'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                2690,
                1245,
                200.0,
              ),
            }),
            200,
          );
        }

        // First fetch (no known sites yet) caches the tile normally.
        final seedingSource = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(client: MockClient(handler)),
        );
        await seedingSource.fetch(zurichseePoint, spanMeters: 100);

        // Backdate its check so the next fetch treats it as stale, and
        // bump the served version so that stale check genuinely
        // re-downloads and re-parses, not just confirms "unchanged".
        await (db.update(
          db.swissBathyTileCache,
        )..where((t) => t.tileKey.equals('2685_1240'))).write(
          SwissBathyTileCacheCompanion(
            checkedAt: Value(
              DateTime.now()
                  .subtract(SwissBathy3dSource.staleCheckInterval * 2)
                  .millisecondsSinceEpoch,
            ),
          ),
        );
        version = 2;

        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(client: MockClient(handler)),
          knownSiteLocations: () async => [siblingPoint],
        );

        final grid = await source.fetch(zurichseePoint, spanMeters: 100);
        await settle();

        // The stale tile genuinely picked up the new version.
        expect(grid.depthAt(0, 0), closeTo(405.92 - 150.0, 1e-9));

        final tileCache = SwissBathyTileCacheRepository(db);
        final siblingCached = await tileCache.read(
          '2690_1245',
          expectedReferenceLevelMeters: 405.92,
        );
        expect(siblingCached, isNotNull);
        expect(
          siblingCached!.grid.depthAt(0, 0),
          closeTo(405.92 - 200.0, 1e-9),
        );
      });

      test('a failing knownSiteLocations callback never affects the caller\'s '
          'own result', () async {
        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                return http.Response(
                  jsonEncode({
                    'features': [
                      {
                        'bbox': _requestedBbox(req),
                        'assets': {
                          'grid': {
                            'href': 'https://example.org/shared_lake.zip',
                          },
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                    2685,
                    1240,
                    100.0,
                  ),
                }),
                200,
              );
            }),
          ),
          knownSiteLocations: () async =>
              throw StateError('site database unavailable'),
        );

        final grid = await source.fetch(zurichseePoint, spanMeters: 100);
        await settle();

        expect(grid.depthAt(0, 0), closeTo(405.92 - 100.0, 1e-9));
      });

      test('one known site with corrupt coordinates does not abort '
          'pre-caching for every OTHER known site in the same call', () async {
        final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
        final siblingPoint = GeoPoint(
          siblingWgs84.latitude,
          siblingWgs84.longitude,
        );
        const corruptSite = GeoPoint(double.nan, double.nan);

        var downloadCalls = 0;
        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
          stacClient: SwissStacClient(
            client: MockClient((req) async {
              if (req.url.path.endsWith('/items')) {
                return http.Response(
                  jsonEncode({
                    'features': [
                      {
                        'bbox': _requestedBbox(req),
                        'assets': {
                          'grid': {
                            'href': 'https://example.org/shared_lake.zip',
                          },
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              downloadCalls++;
              return http.Response.bytes(
                _zipOfMultiple({
                  'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                    2685,
                    1240,
                    100.0,
                  ),
                  'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                    2690,
                    1245,
                    200.0,
                  ),
                }),
                200,
              );
            }),
          ),
          // The corrupt entry is listed FIRST, so a missing per-site
          // guard would abort the loop before ever reaching the valid
          // sibling after it.
          knownSiteLocations: () async => [corruptSite, siblingPoint],
        );

        await source.fetch(zurichseePoint, spanMeters: 100);
        await settle();

        final tileCache = SwissBathyTileCacheRepository(db);
        final cached = await tileCache.read(
          '2690_1245',
          expectedReferenceLevelMeters: 405.92,
        );
        expect(cached, isNotNull);
        expect(cached!.grid.depthAt(0, 0), closeTo(405.92 - 200.0, 1e-9));
        expect(downloadCalls, 1);
      });
    },
  );

  group('SwissBathy3dSource.warmKnownSites', () {
    String tileAsc(int tileE, int tileN, double value) =>
        'ncols 2\n'
        'nrows 2\n'
        'xllcorner ${tileE * 1000}\n'
        'yllcorner ${tileN * 1000}\n'
        'cellsize 500\n'
        'nodata_value -9999\n'
        '$value $value\n'
        '$value $value\n';

    test('two known sites on the SAME lake share one items lookup and one '
        'download, even without any prior fetch() call', () async {
      final siblingWgs84 = Lv95Transform.toWgs84(2690500, 1245500);
      final siblingPoint = GeoPoint(
        siblingWgs84.latitude,
        siblingWgs84.longitude,
      );
      expect(findSwissLake(siblingPoint)?.name, 'Zürichsee');

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/items')) {
              itemCalls++;
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': _requestedBbox(req),
                      'assets': {
                        'grid': {'href': 'https://example.org/shared_lake.zip'},
                      },
                    },
                  ],
                }),
                200,
              );
            }
            downloadCalls++;
            return http.Response.bytes(
              _zipOfMultiple({
                'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                  2685,
                  1240,
                  100.0,
                ),
                'swissBATHY3D_CHLV95_LN02_2690_1245.asc': tileAsc(
                  2690,
                  1245,
                  200.0,
                ),
              }),
              200,
            );
          }),
        ),
        knownSiteLocations: () async => [zurichseePoint, siblingPoint],
      );

      await source.warmKnownSites();

      expect(itemCalls, 1);
      expect(downloadCalls, 1);
      final tileCache = SwissBathyTileCacheRepository(db);
      final a = await tileCache.read(
        '2685_1240',
        expectedReferenceLevelMeters: 405.92,
      );
      final b = await tileCache.read(
        '2690_1245',
        expectedReferenceLevelMeters: 405.92,
      );
      expect(a, isNotNull);
      expect(b, isNotNull);
    });

    test('sites on different lakes each get their own items lookup/download, '
        'never merged into one', () async {
      const rotseeTileE = 2666;
      const rotseeTileN = 1213;
      final rotseeWgs84 = Lv95Transform.toWgs84(
        (rotseeTileE + 0.5) * 1000,
        (rotseeTileN + 0.5) * 1000,
      );
      final rotseePoint = GeoPoint(rotseeWgs84.latitude, rotseeWgs84.longitude);
      expect(findSwissLake(rotseePoint)?.name, 'Rotsee');

      var itemCalls = 0;
      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/items')) {
              itemCalls++;
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': _requestedBbox(req),
                      'assets': {
                        'grid': {
                          'href': 'https://example.org/lake_${itemCalls}_.zip',
                        },
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response.bytes(
              _zipOfMultiple({
                'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                  2685,
                  1240,
                  100.0,
                ),
                'swissBATHY3D_CHLV95_LN02_$rotseeTileE'
                    '_$rotseeTileN.asc': tileAsc(
                  rotseeTileE,
                  rotseeTileN,
                  50.0,
                ),
              }),
              200,
            );
          }),
        ),
        knownSiteLocations: () async => [zurichseePoint, rotseePoint],
      );

      await source.warmKnownSites();

      // One lookup per lake, not one shared across both.
      expect(itemCalls, 2);
    });

    test('isCancelled is checked BETWEEN lakes: once true, no further lake '
        'is started, but a lake already in flight still finishes', () async {
      const rotseeTileE = 2666;
      const rotseeTileN = 1213;
      final rotseeWgs84 = Lv95Transform.toWgs84(
        (rotseeTileE + 0.5) * 1000,
        (rotseeTileN + 0.5) * 1000,
      );
      final rotseePoint = GeoPoint(rotseeWgs84.latitude, rotseeWgs84.longitude);
      expect(findSwissLake(rotseePoint)?.name, 'Rotsee');

      var itemCalls = 0;
      var cancelled = false;
      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/items')) {
              itemCalls++;
              // The first lake's own lookup flips the flag, simulating a
              // cancel pressed while that lake was already in flight.
              cancelled = true;
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': _requestedBbox(req),
                      'assets': {
                        'grid': {'href': 'https://example.org/lake.zip'},
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response.bytes(
              _zipOfMultiple({
                'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                  2685,
                  1240,
                  100.0,
                ),
                'swissBATHY3D_CHLV95_LN02_$rotseeTileE'
                    '_$rotseeTileN.asc': tileAsc(
                  rotseeTileE,
                  rotseeTileN,
                  50.0,
                ),
              }),
              200,
            );
          }),
        ),
        knownSiteLocations: () async => [zurichseePoint, rotseePoint],
      );

      await source.warmKnownSites(isCancelled: () => cancelled);

      // Exactly one lake's lookup ran (whichever the map iteration reached
      // first); the second lake was never started once cancelled flipped.
      expect(itemCalls, 1);
    });

    test('onLakeStart fires once per lake with its 1-based position, the '
        'total lake count, and its name', () async {
      const rotseeTileE = 2666;
      const rotseeTileN = 1213;
      final rotseeWgs84 = Lv95Transform.toWgs84(
        (rotseeTileE + 0.5) * 1000,
        (rotseeTileN + 0.5) * 1000,
      );
      final rotseePoint = GeoPoint(rotseeWgs84.latitude, rotseeWgs84.longitude);
      expect(findSwissLake(rotseePoint)?.name, 'Rotsee');

      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            if (req.url.path.endsWith('/items')) {
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': _requestedBbox(req),
                      'assets': {
                        'grid': {'href': 'https://example.org/lake.zip'},
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response.bytes(
              _zipOfMultiple({
                'swissBATHY3D_CHLV95_LN02_2685_1240.asc': tileAsc(
                  2685,
                  1240,
                  100.0,
                ),
                'swissBATHY3D_CHLV95_LN02_$rotseeTileE'
                    '_$rotseeTileN.asc': tileAsc(
                  rotseeTileE,
                  rotseeTileN,
                  50.0,
                ),
              }),
              200,
            );
          }),
        ),
        knownSiteLocations: () async => [zurichseePoint, rotseePoint],
      );

      final calls = <(String, int, int)>[];
      await source.warmKnownSites(
        onLakeStart: (name, index, total) => calls.add((name, index, total)),
      );

      expect(calls, hasLength(2));
      expect(calls.map((c) => c.$1).toSet(), {'Zürichsee', 'Rotsee'});
      expect(calls.every((c) => c.$3 == 2), isTrue);
      expect(calls.map((c) => c.$2).toSet(), {1, 2});
    });

    test('a null knownSiteLocations callback is a no-op', () async {
      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            fail('must not make any network call without known sites');
          }),
        ),
      );

      await source.warmKnownSites();
    });

    test('a failing knownSiteLocations callback never throws', () async {
      final source = SwissBathy3dSource(
        tileCache: SwissBathyTileCacheRepository(db),
        stacClient: SwissStacClient(
          client: MockClient((req) async {
            fail('must not make any network call when the callback throws');
          }),
        ),
        knownSiteLocations: () async =>
            throw StateError('site repository unavailable'),
      );

      await source.warmKnownSites();
    });
  });

  group('SwissBathy3dSource periodic freshness check', () {
    Future<void> backdateCheckedAt(GeoPoint point, DateTime checkedAt) async {
      final lv95 = Lv95Transform.fromWgs84(point.latitude, point.longitude);
      final tileKey = SwissBathy3dSource.tileKeyFor(lv95);
      await (db.update(
        db.swissBathyTileCache,
      )..where((t) => t.tileKey.equals(tileKey))).write(
        SwissBathyTileCacheCompanion(
          checkedAt: Value(checkedAt.millisecondsSinceEpoch),
        ),
      );
    }

    test('a stale cached tile triggers exactly one light metadata check and '
        'no download when the source version is unchanged', () async {
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'properties': {'datetime': '2023-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final first = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      await backdateCheckedAt(
        zurichseePoint,
        DateTime.now().subtract(const Duration(days: 31)),
      );

      final second = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 2); // exactly one extra light metadata lookup
      expect(downloadCalls, 1); // unchanged version: no re-download
      expect(second.depthAt(0, 0), first.depthAt(0, 0));
    });

    test('a stale check matches back to the previously-covering candidate by '
        'href, not list position, so a still-present decoy does not trigger '
        'a spurious re-download (Copilot review)', () async {
      // The first fetch sees two candidates for the tile: a decoy whose
      // declared bbox overlaps but whose real content does not (Bug 14),
      // and the real one that actually covers it. _firstOverlappingCandidate
      // resolves to the real one, so ITS href/datetime -- not the decoy's,
      // and not just "whichever is candidates.first" -- is what a later
      // stale check must compare against.
      const decoyGrid = '''
ncols 4
nrows 4
xllcorner 2900000
yllcorner 1400000
cellsize 100
nodata_value -9999
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
1.0 1.0 1.0 1.0
''';

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          final requestedBbox = _requestedBbox(req);
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': requestedBbox,
                  'properties': {'datetime': '2020-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/decoy.zip'},
                  },
                },
                {
                  'bbox': requestedBbox,
                  'properties': {'datetime': '2023-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/real.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        if (req.url.path.endsWith('decoy.zip')) {
          return http.Response.bytes(_zipOf('tile.asc', decoyGrid), 200);
        }
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final first = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 1);
      // Both candidates are tried once during the initial resolution: the
      // decoy is downloaded and rejected before the real one is found.
      expect(downloadCalls, 2);

      await backdateCheckedAt(
        zurichseePoint,
        DateTime.now().subtract(const Duration(days: 31)),
      );

      // The stale check must recognize that the real candidate's own
      // datetime (2023-01-01) is unchanged. Comparing against
      // candidates.first (the decoy, 2020-01-01) instead -- the pre-fix
      // behavior -- would always look "changed" and force an unnecessary
      // re-download of both candidates on every single check.
      final second = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 2); // exactly one extra light metadata lookup
      expect(downloadCalls, 2); // unchanged version: no re-download
      expect(second.depthAt(0, 0), first.depthAt(0, 0));
    });

    test(
      'a stale cached tile is re-downloaded when the source version changed',
      () async {
        // xllcorner/yllcorner match zurichseePoint's own tile (2685_1240,
        // see gridBody's fixture header) so the re-downloaded grid still
        // overlaps the requested tile's LV95 bounding box and is not
        // discarded as a genuine "no overlap" gap by extractRawEsriSubgrid.
        const updatedGrid = '''
ncols 2
nrows 2
xllcorner 2685000
yllcorner 1240000
cellsize 500
nodata_value -9999
500.0 500.0
500.0 500.0
''';

        var itemCalls = 0;
        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            final datetime = itemCalls == 1
                ? '2023-01-01T00:00:00Z'
                : '2024-06-01T00:00:00Z';
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'properties': {'datetime': datetime},
                    'assets': {
                      'grid': {'href': 'https://example.org/tile_grid.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          downloadCalls++;
          final body = downloadCalls == 1 ? gridBody : updatedGrid;
          return http.Response.bytes(_zipOf('tile.asc', body), 200);
        });

        final first = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(downloadCalls, 1);

        await backdateCheckedAt(
          zurichseePoint,
          DateTime.now().subtract(const Duration(days: 31)),
        );

        final second = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(itemCalls, 2);
        expect(downloadCalls, 2); // changed version: re-downloaded
        expect(second.depthAt(0, 0), isNot(first.depthAt(0, 0)));

        // The refreshed version is now cached: a third fetch right after
        // does not check again (checkedAt was just bumped).
        final third = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(itemCalls, 2);
        expect(third.depthAt(0, 0), second.depthAt(0, 0));
      },
    );

    test(
      'a failed metadata check on a stale tile serves the cached grid '
      'without throwing, offline-safe like the fetch-failure fallback',
      () async {
        var itemCalls = 0;
        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            if (itemCalls == 1) {
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': _requestedBbox(req),
                      'properties': {'datetime': '2023-01-01T00:00:00Z'},
                      'assets': {
                        'grid': {'href': 'https://example.org/tile_grid.zip'},
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('server error', 500);
          }
          downloadCalls++;
          return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
        });

        final first = await source.fetch(zurichseePoint, spanMeters: 100);

        await backdateCheckedAt(
          zurichseePoint,
          DateTime.now().subtract(const Duration(days: 31)),
        );

        final second = await source.fetch(zurichseePoint, spanMeters: 100);
        expect(itemCalls, 2);
        expect(downloadCalls, 1); // the failed check never re-downloads
        expect(second.depthAt(0, 0), first.depthAt(0, 0));
      },
    );

    test('a tile cached before the freshness fields existed (checkedAt null) '
        'is treated as due for a check immediately', () async {
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'properties': {'datetime': '2023-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      // Simulate a row written before checkedAt/sourceDatetime existed.
      final lv95 = Lv95Transform.fromWgs84(
        zurichseePoint.latitude,
        zurichseePoint.longitude,
      );
      final tileKey = SwissBathy3dSource.tileKeyFor(lv95);
      await (db.update(
        db.swissBathyTileCache,
      )..where((t) => t.tileKey.equals(tileKey))).write(
        const SwissBathyTileCacheCompanion(
          checkedAt: Value(null),
          sourceDatetime: Value(null),
        ),
      );

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 2); // checked immediately since checkedAt is null
      // A null sourceDatetime (pre-v15 row) never equals a real version
      // token, so this one-off check re-downloads once to establish a
      // baseline -- after which sourceDatetime is populated and later
      // checks behave like the "unchanged version" case above.
      expect(downloadCalls, 2);
      expect(grid.rows, 4);
    });
  });

  group('SwissBathy3dSource.refreshAllCachedTiles (manual reload)', () {
    test('no cached tiles: nothing to check, no HTTP calls', () async {
      final source = buildSource((_) async => http.Response('', 404));
      final summary = await source.refreshAllCachedTiles();
      expect(summary.total, 0);
      expect(summary.updated, 0);
      expect(summary.upToDate, 0);
      expect(summary.failed, 0);
    });

    test('revalidates a freshly cached tile immediately, without waiting for '
        'staleCheckInterval, and finds it unchanged', () async {
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'properties': {'datetime': '2023-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      await source.fetch(zurichseePoint, spanMeters: 100);
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      // No backdating of checkedAt here: the manual action must revalidate
      // right away instead of waiting for staleCheckInterval to elapse.
      final summary = await source.refreshAllCachedTiles();
      expect(itemCalls, 2); // exactly one extra light metadata lookup
      expect(downloadCalls, 1); // unchanged version: no re-download
      expect(summary.total, 1);
      expect(summary.upToDate, 1);
      expect(summary.updated, 0);
      expect(summary.failed, 0);
    });

    test('re-downloads a cached tile whose version actually changed', () async {
      // xllcorner/yllcorner match zurichseePoint's own tile (2685_1240, see
      // gridBody's fixture header) so the re-downloaded grid still overlaps
      // the requested tile's LV95 bounding box instead of being discarded
      // as a genuine "no overlap" gap by extractRawEsriSubgrid.
      const updatedGrid = '''
ncols 2
nrows 2
xllcorner 2685000
yllcorner 1240000
cellsize 500
nodata_value -9999
500.0 500.0
500.0 500.0
''';
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          final datetime = itemCalls == 1
              ? '2023-01-01T00:00:00Z'
              : '2024-06-01T00:00:00Z';
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'properties': {'datetime': datetime},
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        final body = downloadCalls == 1 ? gridBody : updatedGrid;
        return http.Response.bytes(_zipOf('tile.asc', body), 200);
      });

      final first = await source.fetch(zurichseePoint, spanMeters: 100);

      final summary = await source.refreshAllCachedTiles();
      expect(itemCalls, 2);
      expect(downloadCalls, 2); // changed version: re-downloaded
      expect(summary.updated, 1);
      expect(summary.upToDate, 0);
      expect(summary.failed, 0);

      final again = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(again.depthAt(0, 0), isNot(first.depthAt(0, 0)));
    });

    test('a failed metadata check counts as failed and keeps the cached grid '
        'unchanged, offline-safe like the periodic check', () async {
      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          if (itemCalls == 1) {
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': _requestedBbox(req),
                    'properties': {'datetime': '2023-01-01T00:00:00Z'},
                    'assets': {
                      'grid': {'href': 'https://example.org/tile_grid.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('server error', 500);
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final first = await source.fetch(zurichseePoint, spanMeters: 100);

      final summary = await source.refreshAllCachedTiles();
      expect(summary.failed, 1);
      expect(summary.updated, 0);
      expect(summary.upToDate, 0);
      expect(downloadCalls, 1); // no re-download attempted

      final again = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(again.depthAt(0, 0), first.depthAt(0, 0));
    });

    test(
      'sweeps every cached tile independently and tallies mixed outcomes',
      () async {
        // Distinct lake, well outside zurichseePoint's tile (and away from
        // its own tile's boundary, so spanMeters: 100 stays single-tile).
        const bodenseePoint = GeoPoint(47.55, 9.20);

        // Each point needs its own tile-positioned grid body -- since
        // extractRawEsriSubgrid now requires the downloaded content to
        // actually overlap the requested tile's LV95 bounding box, reusing
        // gridBody (positioned only near Zürichsee) for bodenseePoint would
        // extract to a gap instead of data.
        String tileGridFor(GeoPoint point) {
          final lv95 = Lv95Transform.fromWgs84(point.latitude, point.longitude);
          final tileE = (lv95.easting / 1000).floor() * 1000;
          final tileN = (lv95.northing / 1000).floor() * 1000;
          return '''
ncols 2
nrows 2
xllcorner $tileE
yllcorner $tileN
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';
        }

        final zurichGrid = tileGridFor(zurichseePoint);
        final bodenseeGrid = tileGridFor(bodenseePoint);

        var itemCalls = 0;
        var downloadCalls = 0;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            // Calls 1-2 are the initial fetches for the two tiles; call 3
            // (whichever tile the sweep checks first) finds no change,
            // call 4 (the other tile) fails transiently.
            if (itemCalls <= 3) {
              final bbox = _requestedBbox(req);
              final centerLon = (bbox[0] + bbox[2]) / 2;
              final href = centerLon < 9.0
                  ? 'https://example.org/zurich_tile.zip'
                  : 'https://example.org/bodensee_tile.zip';
              return http.Response(
                jsonEncode({
                  'features': [
                    {
                      'bbox': bbox,
                      'properties': {'datetime': '2023-01-01T00:00:00Z'},
                      'assets': {
                        'grid': {'href': href},
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response('server error', 500);
          }
          downloadCalls++;
          final body = req.url.path.endsWith('zurich_tile.zip')
              ? zurichGrid
              : bodenseeGrid;
          return http.Response.bytes(_zipOf('tile.asc', body), 200);
        });

        await source.fetch(zurichseePoint, spanMeters: 100);
        await source.fetch(bodenseePoint, spanMeters: 100);
        expect(itemCalls, 2);
        expect(downloadCalls, 2);

        final summary = await source.refreshAllCachedTiles();
        expect(summary.total, 2);
        expect(summary.upToDate, 1);
        expect(summary.failed, 1);
        expect(summary.updated, 0);
      },
    );

    test('a transient metadata-check failure for a lake does not poison the '
        'sweep\'s check for a LATER tile of the SAME lake, once the pool '
        'has moved past the failed attempt (#1764 follow-up: the shared '
        'per-lake candidates lookup must evict a failed attempt instead of '
        'replaying it forever to every tile sharing it)', () async {
      // maxConcurrentTileRequests + 1 tiles of the same lake, all sharing
      // one STAC asset href: the first maxConcurrentTileRequests tiles'
      // checks all start together and genuinely share ONE in-flight
      // attempt (intended -- see _memoizeFuture's doc), so they fail
      // together when it does. The pool only starts the LAST tile's
      // check once one of those slots frees up, i.e. strictly after that
      // shared attempt has already failed and (with the fix) evicted
      // itself -- so this last tile must get its own fresh attempt
      // rather than silently inheriting the others' failure.
      const tileCount = SwissBathy3dSource.maxConcurrentTileRequests + 1;
      const cellsPerTile = 10;
      String row(double value) => List.filled(cellsPerTile, value).join(' ');
      final wideGrid = () {
        final buffer = StringBuffer()
          ..writeln('ncols ${cellsPerTile * tileCount}')
          ..writeln('nrows $cellsPerTile')
          ..writeln('xllcorner 2685000')
          ..writeln('yllcorner 1240000')
          ..writeln('cellsize 100')
          ..writeln('nodata_value -9999');
        final dataRow = List.generate(
          tileCount,
          (i) => row(100.0 + i),
        ).join(' ');
        for (var r = 0; r < cellsPerTile; r++) {
          buffer.writeln(dataRow);
        }
        return buffer.toString();
      }();

      var sweeping = false;
      var sweepItemCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          if (sweeping) {
            sweepItemCalls++;
            // Only the FIRST metadata lookup during the sweep fails.
            // If the shared per-lake lookup wrongly kept that failure
            // cached, every later tile's check would fail without ever
            // issuing a second request.
            if (sweepItemCalls == 1) {
              return http.Response('server error', 500);
            }
          }
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': [8.0, 46.0, 10.0, 48.0],
                  'properties': {'datetime': '2023-01-01T00:00:00Z'},
                  'assets': {
                    'grid': {'href': 'https://example.org/lake_wide.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(_zipOf('lake.asc', wideGrid), 200);
      });

      for (var i = 0; i < tileCount; i++) {
        final tileE = 2685 + i;
        final center = Lv95Transform.toWgs84(tileE * 1000 + 500, 1240500);
        await source.fetch(
          GeoPoint(center.latitude, center.longitude),
          spanMeters: 100,
        );
      }

      sweeping = true;
      final summary = await source.refreshAllCachedTiles();

      expect(summary.total, tileCount);
      // The first maxConcurrentTileRequests tiles' checks genuinely
      // share -- and so all fail with -- the one in-flight attempt; the
      // one tile the pool only starts afterward gets its own fresh,
      // successful attempt instead of inheriting that failure.
      expect(summary.failed, SwissBathy3dSource.maxConcurrentTileRequests);
      expect(summary.upToDate, 1);
      expect(summary.updated, 0);
      // Exactly two metadata attempts for the whole sweep: the one
      // shared (and failed) attempt, and the later tile's own fresh
      // retry -- not one attempt per tile, and not the failure silently
      // replayed to every tile sharing the cache entry.
      expect(sweepItemCalls, 2);
    });

    test(
      'caps concurrent freshness checks at maxConcurrentTileRequests when '
      'more tiles are cached than the limit, the same bounded pool fetch '
      'uses -- the manual "reload map data" action and the periodic check '
      'must not each grow their own, independent concurrency policy',
      () async {
        // Five different lakes, so each fetch below caches exactly one
        // distinct tile -- comfortably more than
        // SwissBathy3dSource.maxConcurrentTileRequests.
        const points = [
          GeoPoint(47.25, 8.65), // Zürichsee
          GeoPoint(47.65, 9.30), // Bodensee
          GeoPoint(47.00, 8.45), // Vierwaldstättersee
          GeoPoint(46.70, 7.75), // Thunersee
          GeoPoint(47.14, 9.20), // Walensee
        ];

        // Each point needs its own tile-positioned grid body -- since
        // extractRawEsriSubgrid now requires the downloaded content to
        // actually overlap the requested tile's LV95 bounding box, a
        // single shared body (positioned near just one of these five
        // lakes) would extract to a gap for the other four.
        String tileGridFor(GeoPoint point) {
          final lv95 = Lv95Transform.fromWgs84(point.latitude, point.longitude);
          final tileE = (lv95.easting / 1000).floor() * 1000;
          final tileN = (lv95.northing / 1000).floor() * 1000;
          return '''
ncols 2
nrows 2
xllcorner $tileE
yllcorner $tileN
cellsize 500
nodata_value -9999
400.0 400.0
400.0 400.0
''';
        }

        final gridsByFilename = {
          for (var i = 0; i < points.length; i++)
            'tile_$i.zip': tileGridFor(points[i]),
        };

        // Nearest-point match so the mock can tell which of the five
        // widely-separated lakes a request's bbox belongs to, without
        // depending on the exact epsilon-buffered bbox math.
        int nearestPointIndex(List<double> bbox) {
          final centerLat = (bbox[1] + bbox[3]) / 2;
          final centerLon = (bbox[0] + bbox[2]) / 2;
          var bestIndex = 0;
          var bestDist = double.infinity;
          for (var i = 0; i < points.length; i++) {
            final d =
                (points[i].latitude - centerLat).abs() +
                (points[i].longitude - centerLon).abs();
            if (d < bestDist) {
              bestDist = d;
              bestIndex = i;
            }
          }
          return bestIndex;
        }

        var itemCalls = 0;
        var gatingEnabled = false;
        // Once true, later requests (the tile picked up after the first
        // release, since 5 tiles exceed the 4-worker pool) resolve
        // immediately instead of queuing a new gate -- otherwise that late
        // gate would never be completed and the sweep would hang forever,
        // since the release loop below only runs once.
        var released = false;
        var active = 0;
        var peak = 0;
        final pendingGates = <Completer<void>>[];

        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            itemCalls++;
            if (gatingEnabled && !released) {
              active += 1;
              if (active > peak) peak = active;
              final gate = Completer<void>();
              pendingGates.add(gate);
              await gate.future;
              active -= 1;
            }
            final bbox = _requestedBbox(req);
            final index = nearestPointIndex(bbox);
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': bbox,
                    'properties': {'datetime': '2023-01-01T00:00:00Z'},
                    'assets': {
                      'grid': {'href': 'https://example.org/tile_$index.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          final filename = req.url.pathSegments.last;
          return http.Response.bytes(
            _zipOf('tile.asc', gridsByFilename[filename]!),
            200,
          );
        });

        // Sequential, un-gated setup: cache one tile per lake.
        for (final point in points) {
          await source.fetch(point, spanMeters: 100);
        }
        expect(itemCalls, 5);

        // Now the sweep itself, gated so peak concurrency is observable.
        gatingEnabled = true;
        final pending = source.refreshAllCachedTiles();
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(peak, SwissBathy3dSource.maxConcurrentTileRequests);

        released = true;
        for (final gate in pendingGates) {
          gate.complete();
        }
        final summary = await pending;
        expect(summary.total, 5);
        expect(summary.upToDate, 5);
      },
    );

    test(
      'a version change on a shared lake-wide asset re-downloads it once for '
      'the whole sweep, not once per affected tile',
      () async {
        // Two adjacent 1-km tiles sharing one STAC asset href, cached via
        // two separate fetch() calls -- the same wideGrid shape as the Bug
        // 13 test above, but here to set up a sweep where BOTH cached tiles
        // point at the one href that changes version. Without a downloader
        // shared across the whole sweep (only within one fetch() call, via
        // fetch()'s own sharedRawGrids), refreshAllCachedTiles would
        // re-download this one changed zip once per tile it happens to
        // cover instead of once for the sweep -- exactly the redundant
        // download the OGD fair-use requirement forbids.
        const cellsPerTile = 10;
        String row(double value) => List.filled(cellsPerTile, value).join(' ');
        String wideGridWith(double westValue, double eastValue) {
          final buffer = StringBuffer()
            ..writeln('ncols ${cellsPerTile * 2}')
            ..writeln('nrows $cellsPerTile')
            ..writeln('xllcorner 2685000')
            ..writeln('yllcorner 1240000')
            ..writeln('cellsize 100')
            ..writeln('nodata_value -9999');
          final dataRow = '${row(westValue)} ${row(eastValue)}';
          for (var r = 0; r < cellsPerTile; r++) {
            buffer.writeln(dataRow);
          }
          return buffer.toString();
        }

        var downloadCalls = 0;
        var sweeping = false;
        final source = buildSource((req) async {
          if (req.url.path.endsWith('/items')) {
            return http.Response(
              jsonEncode({
                'features': [
                  {
                    'bbox': [8.0, 46.0, 10.0, 48.0],
                    'properties': {
                      'datetime': sweeping
                          ? '2024-06-01T00:00:00Z'
                          : '2023-01-01T00:00:00Z',
                    },
                    'assets': {
                      'grid': {'href': 'https://example.org/lake_wide.zip'},
                    },
                  },
                ],
              }),
              200,
            );
          }
          downloadCalls++;
          final body = sweeping
              ? wideGridWith(150.0, 250.0)
              : wideGridWith(100.0, 200.0);
          return http.Response.bytes(_zipOf('lake.asc', body), 200);
        });

        final west = Lv95Transform.toWgs84(2685500, 1240500); // tile 2685
        final east = Lv95Transform.toWgs84(2686500, 1240500); // tile 2686

        await source.fetch(
          GeoPoint(west.latitude, west.longitude),
          spanMeters: 100,
        );
        await source.fetch(
          GeoPoint(east.latitude, east.longitude),
          spanMeters: 100,
        );
        // Separate fetch() calls each download their own copy (tile-level
        // caching, not asset-level -- matches the Bug 12/13 tests above).
        expect(downloadCalls, 2);

        sweeping = true;
        final summary = await source.refreshAllCachedTiles();

        expect(summary.total, 2);
        expect(summary.updated, 2);
        // The shared href's new version is downloaded exactly once for the
        // whole sweep -- not once per one of the two tiles it covers, which
        // would make this 4 instead of 3.
        expect(downloadCalls, 3);
      },
    );

    test('a cached "no tile here" negative is not part of the sweep, since '
        'there is no grid to revalidate', () async {
      var itemCalls = 0;
      final source = buildSource((req) async {
        itemCalls++;
        return http.Response(jsonEncode({'features': []}), 200);
      });

      await expectLater(
        source.fetch(zurichseePoint, spanMeters: 100),
        throwsA(isA<BathymetryNoDataException>()),
      );
      expect(itemCalls, 1);

      final summary = await source.refreshAllCachedTiles();
      expect(summary.total, 0);
      expect(itemCalls, 1); // no extra lookup for the cached negative
    });

    test('a cached negative under a STALE reference level is deleted by the '
        'sweep, so the next fetch retries instead of staying pinned "no '
        'data" forever (regression: allTileKeys() now includes empty rows, '
        'but the sweep itself must actually invalidate a mismatch, not just '
        'visit it -- Copilot review)', () async {
      // zurichseePoint resolves to tile 2685_1240 (see gridBody's fixture
      // header above). Seeded directly as a raw 'empty' row under a
      // level that is NOT Zürichsee's real 405.92 m, simulating a tile
      // that was cached before a lake table correction.
      await db
          .into(db.swissBathyTileCache)
          .insert(
            SwissBathyTileCacheCompanion.insert(
              tileKey: '2685_1240',
              status: 'empty',
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
              referenceLevelMeters: const Value(433.58), // wrong lake
            ),
          );

      var itemCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final summary = await source.refreshAllCachedTiles();
      expect(summary.total, 0); // deleted, not counted as a freshness hit
      expect(itemCalls, 0); // pure local invalidation, no network call

      // The stale negative is gone, so a real fetch retries it instead
      // of hasCachedAnswer() suppressing it.
      final grid = await source.fetch(zurichseePoint, spanMeters: 100);
      expect(grid.sourceId, 'swissbathy3d');
      expect(itemCalls, 1);
    });

    test("a tile whose own center CURRENTLY resolves to a different lake than "
        "the one it was cached under is invalidated by the sweep even though "
        "findSwissLake(tileCenter) now returns non-null (regression: verifies "
        "the sweep's main lake!=null branch, not just the deleteIfLevelUnknown "
        "null branch, actually catches a tile that used to belong to a "
        "different, e.g. since-corrected-bbox lake -- Copilot review, round "
        "3)", () async {
      // zurichseeTileCenter's own tile (2685_1240, see the fixture header
      // above) currently resolves to Zürichsee (405.92 m). Seeded directly
      // as though it were still cached under Walensee's level (419.07 m)
      // -- e.g. from before some past bbox correction moved this tile from
      // one lake's registered bbox to another's.
      const tileKey = '2685_1240';
      await db
          .into(db.swissBathyTileCache)
          .insert(
            SwissBathyTileCacheCompanion.insert(
              tileKey: tileKey,
              status: 'empty',
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
              referenceLevelMeters: const Value(419.07),
            ),
          );

      final source = buildSource((_) async => http.Response('', 404));

      final summary = await source.refreshAllCachedTiles();
      // Deleted via read()'s own mismatch check inside the sweep's
      // lake!=null branch -- no network call needed for a pure local
      // invalidation.
      expect(summary.total, 0);

      final row = await (db.select(
        db.swissBathyTileCache,
      )..where((t) => t.tileKey.equals(tileKey))).getSingleOrNull();
      expect(row, isNull);
    });
  });

  test('a legacy "empty" tile at the right level is re-resolved on the next '
      'fetch rather than served as a definitive gap (issue #1770: it may be '
      'a bad download the old decoder misread as an empty zip)', () async {
    // zurichseePoint resolves to tile 2685_1240 (see gridBody's fixture
    // header above), cached under Zürichsee's real 405.92 m.
    await db
        .into(db.swissBathyTileCache)
        .insert(
          SwissBathyTileCacheCompanion.insert(
            tileKey: '2685_1240',
            status: 'empty',
            fetchedAt: DateTime.now().millisecondsSinceEpoch,
            referenceLevelMeters: const Value(405.92),
          ),
        );

    var itemCalls = 0;
    final source = buildSource((req) async {
      if (req.url.path.endsWith('/items')) {
        itemCalls++;
        return http.Response(
          jsonEncode({
            'features': [
              {
                'bbox': _requestedBbox(req),
                'assets': {
                  'grid': {'href': 'https://example.org/tile_grid.zip'},
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
    });

    final grid = await source.fetch(zurichseePoint, spanMeters: 100);
    expect(grid.sourceId, 'swissbathy3d');
    expect(itemCalls, 1);
  });

  group('SwissBathy3dSource in the resolver chain', () {
    // Regression test for a bug observed after the swissBATHY3D integration:
    // a land coordinate outside every known lake stopped loading a 3D model
    // at all. Root cause turned out to be the multi-tile stitching bug (a
    // separate fix) rather than the fallback logic itself, but nothing
    // previously exercised the full resolver + real source combination for
    // this case — this locks that path in.
    test('a land coordinate outside every known lake falls through to the '
        'next resolver tier and still yields a result', () async {
      var httpCalls = 0;
      final swissSource = buildSource((_) async {
        httpCalls++;
        return http.Response('', 404);
      });
      final fallback = _FakeFallbackSource();

      final resolution = await BathymetryResolver(
        sources: [swissSource, fallback],
      ).resolve(alpsPoint);

      // covers() already excludes it; the tier makes no network call.
      expect(httpCalls, 0);
      expect(fallback.fetchCount, 1);
      expect(resolution.grid?.sourceId, 'fallback');
      expect(resolution.definitive, isTrue);
    });
  });

  group('SwissBathy3dSource._fetchTile with a corrupted cache row', () {
    // Regression test for the SwissBathyTileCacheRepository.read() fix: a
    // row whose gridJson fails to parse used to be left in the database
    // with status 'ok'. read() correctly returned null for it, but
    // hasCachedAnswer() then still saw a row and reported the tile as
    // already resolved -- so fetch() treated real, recoverable corruption
    // as a permanent "no data here" and never tried the network again.
    // Deleting the corrupt row on read() closes that gap: hasCachedAnswer()
    // now sees nothing, so this fetch proceeds exactly like a first visit.
    test('a tile whose cached row has corrupt gridJson is re-downloaded '
        'instead of being treated as a confirmed cache hit or miss', () async {
      final lv95 = Lv95Transform.fromWgs84(
        zurichseePoint.latitude,
        zurichseePoint.longitude,
      );
      final tileKey = SwissBathy3dSource.tileKeyFor(lv95);
      await db
          .into(db.swissBathyTileCache)
          .insert(
            SwissBathyTileCacheCompanion.insert(
              tileKey: tileKey,
              status: 'ok',
              gridJson: const Value('not valid json {{{'),
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      expect(itemCalls, 1);
      expect(downloadCalls, 1);
      expect(grid.depthAt(0, 0), isNotNull);

      // The corrupt row was replaced by a real one, not just deleted.
      final rows = await (db.select(
        db.swissBathyTileCache,
      )..where((t) => t.tileKey.equals(tileKey))).get();
      expect(rows, hasLength(1));
      expect(rows.single.status, 'ok');
    });
  });

  group('SwissBathy3dSource tile cache reference-level mismatch', () {
    // Regression test for the tile-cache-staleness gap found during
    // review of the swissBATHY3D lake whitelist correction: a coordinate
    // whose lake assignment (or documented mean level) changes must not
    // keep serving a cached grid whose depths were computed against the
    // OLD reference level forever. Simulates exactly that: the tile is
    // pre-seeded as if it had been cached under a different lake's level
    // (433.58, e.g. Vierwaldstättersee) before Zürichsee's own entry
    // (405.92) covered this coordinate.
    test('a cached tile whose stored reference level does not match the '
        'current lake is re-fetched, not served with the stale depth '
        'conversion', () async {
      final lv95 = Lv95Transform.fromWgs84(
        zurichseePoint.latitude,
        zurichseePoint.longitude,
      );
      final tileKey = SwissBathy3dSource.tileKeyFor(lv95);
      await db
          .into(db.swissBathyTileCache)
          .insert(
            SwissBathyTileCacheCompanion.insert(
              tileKey: tileKey,
              status: 'ok',
              gridJson: const Value('{}'),
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
              checkedAt: Value(DateTime.now().millisecondsSinceEpoch),
              referenceLevelMeters: const Value(433.58),
            ),
          );

      var itemCalls = 0;
      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          itemCalls++;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      // The mismatched row forced a real re-fetch instead of an immediate
      // cache hit.
      expect(itemCalls, 1);
      expect(downloadCalls, 1);

      const referenceLevel = 405.92; // Zürichsee
      expect(grid.depthAt(0, 0), closeTo(referenceLevel - 408.0, 1e-9));

      final rows = await (db.select(
        db.swissBathyTileCache,
      )..where((t) => t.tileKey.equals(tileKey))).get();
      expect(rows, hasLength(1));
      expect(rows.single.referenceLevelMeters, referenceLevel);
    });

    test('a cached tile with no stored reference level at all (pre-v17 '
        'row) is also re-fetched rather than trusted as-is', () async {
      final lv95 = Lv95Transform.fromWgs84(
        zurichseePoint.latitude,
        zurichseePoint.longitude,
      );
      final tileKey = SwissBathy3dSource.tileKeyFor(lv95);
      await db
          .into(db.swissBathyTileCache)
          .insert(
            SwissBathyTileCacheCompanion.insert(
              tileKey: tileKey,
              status: 'ok',
              gridJson: const Value('{}'),
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
              checkedAt: Value(DateTime.now().millisecondsSinceEpoch),
              // referenceLevelMeters intentionally absent.
            ),
          );

      var downloadCalls = 0;
      final source = buildSource((req) async {
        if (req.url.path.endsWith('/items')) {
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'bbox': _requestedBbox(req),
                  'assets': {
                    'grid': {'href': 'https://example.org/tile_grid.zip'},
                  },
                },
              ],
            }),
            200,
          );
        }
        downloadCalls++;
        return http.Response.bytes(_zipOf('tile.asc', gridBody), 200);
      });

      final grid = await source.fetch(zurichseePoint, spanMeters: 100);

      expect(downloadCalls, 1);
      const referenceLevel = 405.92; // Zürichsee
      expect(grid.depthAt(0, 0), closeTo(referenceLevel - 408.0, 1e-9));
    });
  });
}

class _FakeFallbackSource implements BathymetrySource {
  int fetchCount = 0;

  @override
  String get id => 'fallback';

  @override
  bool get global => true;

  @override
  double get minKnownFraction => 0.60;

  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 100, detail: 'fallback');

  @override
  Future<BathymetryGrid> fetch(
    GeoPoint center, {
    required double spanMeters,
  }) async {
    fetchCount++;
    return BathymetryGrid(
      originLat: center.latitude,
      originLon: center.longitude,
      cellSizeLatDeg: 0.004,
      cellSizeLonDeg: 0.004,
      rows: 1,
      cols: 10,
      depthsMeters: [for (var i = 0; i < 10; i++) 50.0],
      sourceId: 'fallback',
      resolutionMeters: 100,
      fetchedAt: DateTime.utc(2026, 7, 28),
    );
  }
}
