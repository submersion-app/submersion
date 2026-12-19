import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/features/lake_map/data/imagery/lake_imagery_client.dart';

void main() {
  final png = Uint8List.fromList([1, 2, 3]);

  test('asks the style\'s tile server and caps at its native zoom', () async {
    final urls = <Uri>[];
    final client = LakeImageryClient(
      MockClient((request) async {
        urls.add(request.url);
        expect(request.headers['User-Agent'], 'app.submersion');
        return http.Response.bytes(png, 200);
      }),
      MapStyle.esriSatellite,
    );
    expect(client.maxZoom, MapTileConfig.nativeMaxZoom(MapStyle.esriSatellite));
    expect(await client.tile(15, 17000, 11500), png);
    expect(
      urls.single.toString(),
      MapTileConfig.tileUrl(MapStyle.esriSatellite, 15, 17000, 11500),
    );
    expect(
      client.attribution,
      MapTileConfig.attribution(MapStyle.esriSatellite),
    );
  });

  test('a tile is fetched once, also while the first fetch runs', () async {
    var requests = 0;
    final gate = Completer<void>();
    final client = LakeImageryClient(
      MockClient((request) async {
        requests++;
        await gate.future;
        return http.Response.bytes(png, 200);
      }),
      MapStyle.openStreetMap,
    );
    final a = client.tile(14, 1, 2);
    final b = client.tile(14, 1, 2);
    gate.complete();
    expect(await a, png);
    expect(await b, png);
    expect(await client.tile(14, 1, 2), png);
    expect(requests, 1);
  });

  test('a failed tile is not kept: the next ask tries again', () async {
    var requests = 0;
    final client = LakeImageryClient(
      MockClient((request) async {
        requests++;
        if (requests == 1) return http.Response('busy', 503);
        if (requests == 2) throw http.ClientException('offline');
        return http.Response.bytes(png, 200);
      }),
      MapStyle.openStreetMap,
    );
    expect(await client.tile(14, 1, 2), isNull);
    expect(await client.tile(14, 1, 2), isNull);
    expect(await client.tile(14, 1, 2), png);
    expect(requests, 3);
  });

  test('a request that hangs counts as failed after the timeout', () async {
    var requests = 0;
    final client = LakeImageryClient(
      MockClient((request) {
        requests++;
        return Completer<http.Response>().future; // never answers
      }),
      MapStyle.openStreetMap,
      timeout: const Duration(milliseconds: 50),
    );
    expect(await client.tile(14, 1, 2), isNull);
    expect(await client.tile(14, 1, 2), isNull);
    expect(requests, 2, reason: 'not kept: asked again');
  });

  test('an empty answer counts as no tile', () async {
    final client = LakeImageryClient(
      MockClient((request) async => http.Response.bytes(const [], 200)),
      MapStyle.openStreetMap,
    );
    expect(await client.tile(14, 1, 2), isNull);
  });

  test('keeps the most recently used tiles up to its limit', () async {
    final asked = <String>[];
    final client = LakeImageryClient(
      MockClient((request) async {
        asked.add(request.url.path);
        return http.Response.bytes(png, 200);
      }),
      MapStyle.openStreetMap,
      maxCached: 2,
    );
    await client.tile(14, 1, 1);
    await client.tile(14, 2, 2);
    await client.tile(14, 1, 1); // most recent now
    await client.tile(14, 3, 3); // evicts 2/2
    asked.clear();
    await client.tile(14, 1, 1);
    expect(asked, isEmpty, reason: 'still cached');
    await client.tile(14, 2, 2);
    expect(asked, hasLength(1), reason: 'evicted, fetched again');
  });
}
