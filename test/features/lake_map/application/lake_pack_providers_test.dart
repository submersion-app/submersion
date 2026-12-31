import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_coverage_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';

final _manifestUrl = Uri.parse('https://example.org/v0/manifest.json');
final _outlinesUrl = Uri.parse('https://example.org/v0/outlines.geojson');
const _inLake = GeoPoint(47.05, 9.05);

List<int> _outlines(String id) => utf8.encode(
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'id': id,
        'properties': {'name': id},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [9.0, 47.0],
              [9.1, 47.0],
              [9.1, 47.1],
              [9.0, 47.1],
              [9.0, 47.0],
            ],
          ],
        },
      },
    ],
  }),
);

String _manifest(String id, List<int> outlines) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  'outlines': {
    'url': _outlinesUrl.toString(),
    'size': outlines.length,
    'sha256': sha256.convert(outlines).toString(),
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
      'id': id,
      'name': id,
      'country': 'CH',
      'sourceId': 'src',
      'bbox': [9.0, 47.0, 9.1, 47.1],
      'waterLevelM': 400.0,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/v0/$id.pmtiles',
        'size': 1,
        'sha256': sha256.convert([1]).toString(),
      },
    },
  ],
});

/// A host publishing water [id] (both the manifest and its outlines).
Future<http.Response> Function(http.Request) _publishing(String id) {
  final outlines = _outlines(id);
  final manifest = utf8.encode(_manifest(id, outlines));
  return (req) async => req.url == _outlinesUrl
      ? http.Response.bytes(outlines, 200)
      : http.Response.bytes(manifest, 200);
}

/// Offline lakes in a folder that cannot be listed.
class _UnreadableOfflineStore extends LakeOfflineStore {
  _UnreadableOfflineStore(super.root);

  @override
  Future<LakePackManifest?> offlineManifest() async =>
      throw const FileSystemException('denied');
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_pack_');
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  /// Keeps water [id] on the device, as an earlier session would have that
  /// the host last answered [ago]: by default long enough to ask again.
  Future<void> keep(String id, {Duration ago = const Duration(days: 2)}) async {
    final release = await LakePackClient(
      client: MockClient(_publishing(id)),
      url: _manifestUrl,
    ).fetchRelease();
    final store = LakePackCoverageStore(temp);
    await store.save(release!);
    await store.confirm(DateTime.now().subtract(ago));
  }

  ProviderContainer container(
    Future<http.Response> Function(http.Request) host, {
    Duration retryInterval = const Duration(minutes: 10),
    Duration recheckInterval = const Duration(days: 1),
    LakeOfflineStore? offline,
  }) {
    final c = ProviderContainer(
      overrides: [
        // The real store would reach the device's cache folder.
        lakeOfflineStoreProvider.overrideWith((ref) async => offline),
        lakePackClientProvider.overrideWithValue(
          LakePackClient(client: MockClient(host), url: _manifestUrl),
        ),
        lakePackCoverageStoreProvider.overrideWith(
          (ref) async => LakePackCoverageStore(temp),
        ),
        lakePackRetryIntervalProvider.overrideWithValue(retryInterval),
        lakePackRecheckIntervalProvider.overrideWithValue(recheckInterval),
      ],
      // No automatic retry in tests: the first outcome is what is checked.
      retry: (retryCount, error) => null,
    );
    addTearDown(c.dispose);
    return c;
  }

  String? knownWater(ProviderContainer c) =>
      c.read(lakeLocatorProvider).value?.manifest.waters.single.id;

  test('reading the coverage alone sends no request', () async {
    var requests = 0;
    final c = container((req) async {
      requests++;
      return http.Response('', 404);
    });
    expect(await c.read(lakeLocatorProvider.future), isNull);
    expect(requests, 0);
  });

  test('a fetched release is published and kept on the device', () async {
    final c = container(_publishing('ch-a'));
    await c.read(lakeLocatorProvider.future);
    await c.read(lakeLocatorProvider.notifier).refresh();
    expect(knownWater(c), 'ch-a');
    // Process-wide, so the bathymetry cache key can ask at once.
    expect(LakePackCoverage.waterAt(_inLake)?.id, 'ch-a');
    final kept = await LakePackCoverageStore(temp).load();
    expect(kept?.manifest.waters.single.id, 'ch-a');
  });

  test('a kept copy is known at once, before the host answers', () async {
    await keep('ch-kept');
    final c = container((req) => Completer<http.Response>().future);
    expect(
      (await c.read(lakeLocatorProvider.future))?.manifest.waters.single.id,
      'ch-kept',
    );
    // A fetch that hangs changes nothing and holds nobody up.
    c.read(lakeLocatorProvider.notifier).refreshIfDue();
    expect(knownWater(c), 'ch-kept');
    expect(LakePackCoverage.waterAt(_inLake)?.id, 'ch-kept');
  });

  test(
    'a failed fetch keeps the known coverage and is tried again later',
    () async {
      await keep('ch-kept');
      var calls = 0;
      final publishing = _publishing('ch-new');
      final c = container((req) async {
        if (calls++ == 0) throw http.ClientException('offline');
        return publishing(req);
      }, retryInterval: Duration.zero);
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh();
      expect(c.read(lakeLocatorProvider).hasError, isFalse);
      expect(knownWater(c), 'ch-kept');
      await notifier.refresh();
      expect(knownWater(c), 'ch-new');
    },
  );

  test('a failed fetch is not repeated within the interval', () async {
    var requests = 0;
    final c = container((req) async {
      requests++;
      throw http.ClientException('offline');
    });
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh();
    await notifier.refresh();
    expect(requests, 1);
  });

  test('a retry the diver asked for skips the interval', () async {
    var calls = 0;
    final publishing = _publishing('ch-a');
    final c = container((req) async {
      if (calls++ == 0) throw http.ClientException('offline');
      return publishing(req);
    });
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    expect(notifier.lastFetchFailed, isFalse);
    await notifier.refresh();
    expect(notifier.lastFetchFailed, isTrue);
    await notifier.refresh(retryNow: true);
    expect(knownWater(c), 'ch-a');
    expect(notifier.lastFetchFailed, isFalse);
  });

  test('an answered release is not asked for again within a day', () async {
    var manifests = 0;
    final publishing = _publishing('ch-a');
    final c = container((req) {
      if (req.url == _manifestUrl) manifests++;
      return publishing(req);
    }, retryInterval: Duration.zero);
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh();
    await notifier.refresh();
    expect(manifests, 1);
  });

  group('after a restart', () {
    test('a release that answered within a day is not asked for', () async {
      await keep('ch-kept', ago: const Duration(hours: 2));
      var requests = 0;
      final publishing = _publishing('ch-kept');
      final c = container((req) {
        requests++;
        return publishing(req);
      });
      // At once, while the kept copy is still being read, as a map opened
      // right after the start does.
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(requests, 0);
      expect(knownWater(c), 'ch-kept');
      expect(c.read(lakeLocatorProvider.notifier).lastFetchFailed, isFalse);
    });

    test('an unchanged release costs its manifest, not the outlines', () async {
      await keep('ch-kept');
      final asked = <Uri>[];
      final publishing = _publishing('ch-kept');
      Future<http.Response> host(http.Request req) {
        asked.add(req.url);
        return publishing(req);
      }

      final c = container(host);
      final known = await c.read(lakeLocatorProvider.future);
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(asked, [_manifestUrl]);
      expect(
        c.read(lakeLocatorProvider).value,
        same(known),
        reason: 'nothing changed, so no map or terrain is built again',
      );

      // The answer is kept: the next start does not ask at all.
      final next = container(host);
      await next.read(lakeLocatorProvider.future);
      await next.read(lakeLocatorProvider.notifier).refresh();
      expect(asked, [_manifestUrl]);
    });

    test(
      'a corrected lake arrives without the outlines, and is kept',
      () async {
        await keep('ch-kept');
        final outlines = _outlines('ch-kept');
        final corrected = _manifest(
          'ch-kept',
          outlines,
        ).replaceFirst('400.0', '401.5');
        final asked = <Uri>[];
        final c = container((req) async {
          asked.add(req.url);
          return http.Response.bytes(
            req.url == _outlinesUrl ? outlines : utf8.encode(corrected),
            200,
          );
        });
        await c.read(lakeLocatorProvider.future);
        await c.read(lakeLocatorProvider.notifier).refresh();
        expect(asked, [_manifestUrl]);
        final now = c.read(lakeLocatorProvider).value!;
        expect(now.manifest.waters.single.waterLevelM, 401.5);
        expect(now.outlineOf('ch-kept'), isNotNull);
        final kept = await LakePackCoverageStore(temp).load();
        expect(kept?.manifest.waters.single.waterLevelM, 401.5);
        expect(kept?.outlines, hasLength(1));
      },
    );

    test('an answer dated in the future does not stop the checks', () async {
      // The device's clock was set back since.
      await keep('ch-kept', ago: const Duration(days: -30));
      var requests = 0;
      final publishing = _publishing('ch-kept');
      final c = container((req) {
        requests++;
        return publishing(req);
      });
      await c.read(lakeLocatorProvider.future);
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(requests, 1);
    });
  });

  test('an app left open asks again once the answer is old', () async {
    // A desktop app can stay open for days: a release corrected meanwhile
    // must still reach it.
    final hosts = [_publishing('ch-old'), _publishing('ch-new')];
    var calls = 0;
    final c = container((req) {
      final host = hosts[calls < 2 ? 0 : 1];
      calls++;
      return host(req);
    }, recheckInterval: Duration.zero);
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh();
    expect(knownWater(c), 'ch-old');
    await notifier.refresh();
    expect(knownWater(c), 'ch-new');
  });

  test('a server error is tried again after the interval', () async {
    await keep('ch-kept');
    var calls = 0;
    final publishing = _publishing('ch-new');
    final c = container((req) async {
      if (calls++ == 0) return http.Response('', 503);
      return publishing(req);
    }, retryInterval: Duration.zero);
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh();
    expect(knownWater(c), 'ch-kept');
    await notifier.refresh();
    expect(knownWater(c), 'ch-new');
  });

  test(
    'a refused fetch keeps the coverage and waits for the recheck',
    () async {
      // A 403 from a proxy says nothing about the pack, and asking again at
      // once will not change it.
      await keep('ch-kept');
      var requests = 0;
      final c = container((req) async {
        requests++;
        return http.Response('', 403);
      }, retryInterval: Duration.zero);
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh();
      await notifier.refresh();
      expect(requests, 1);
      expect(knownWater(c), 'ch-kept');
      expect(
        (await LakePackCoverageStore(temp).load())?.manifest.waters.single.id,
        'ch-kept',
      );
    },
  );

  test('a retry the diver asked for tries again after a refusal', () async {
    // The proxy that refused may be gone: another network, or signed in.
    var calls = 0;
    final publishing = _publishing('ch-a');
    final c = container((req) async {
      if (calls++ == 0) return http.Response('', 403);
      return publishing(req);
    });
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh(retryNow: true);
    expect(notifier.lastFetchFailed, isTrue);
    await notifier.refresh(retryNow: true);
    expect(knownWater(c), 'ch-a');
    expect(notifier.lastFetchFailed, isFalse);
  });

  test('nothing published twice forgets the kept coverage', () async {
    await keep('ch-kept');
    final c = container(
      (req) async => http.Response('', 404),
      retryInterval: Duration.zero,
    );
    await c.read(lakeLocatorProvider.future);
    final notifier = c.read(lakeLocatorProvider.notifier);
    await notifier.refresh();
    await notifier.refresh();
    expect(c.read(lakeLocatorProvider).value, isNull);
    expect(LakePackCoverage.locator, isNull);
    expect(await LakePackCoverageStore(temp).load(), isNull);
  });

  group('while the pack re-uploads its release', () {
    // The pack updates its release in place: for a few minutes the manifest
    // can be missing, or name outlines that are gone or not yet replaced.
    Future<void> expectKept(
      Future<http.Response> Function(http.Request) host,
    ) async {
      await keep('ch-kept');
      var requests = 0;
      final c = container((req) {
        requests++;
        return host(req);
      }, retryInterval: const Duration(hours: 1));
      await c.read(lakeLocatorProvider.future);
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(knownWater(c), 'ch-kept');
      expect(LakePackCoverage.waterAt(_inLake)?.id, 'ch-kept');
      expect(
        (await LakePackCoverageStore(temp).load())?.manifest.waters.single.id,
        'ch-kept',
      );
      // Asked again after the retry interval, not a day later.
      final before = requests;
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(requests, before);
    }

    test('a missing manifest keeps the coverage', () async {
      await expectKept((req) async => http.Response('', 404));
    });

    test('missing outlines keep the coverage', () async {
      final publishing = _publishing('ch-new');
      await expectKept(
        (req) async =>
            req.url == _outlinesUrl ? http.Response('', 404) : publishing(req),
      );
    });

    test('outlines not yet replaced keep the coverage', () async {
      final publishing = _publishing('ch-new');
      await expectKept(
        (req) async => req.url == _outlinesUrl
            ? http.Response.bytes(_outlines('ch-other'), 200)
            : publishing(req),
      );
    });

    test('is asked again after the retry interval', () async {
      await keep('ch-kept');
      var calls = 0;
      final publishing = _publishing('ch-new');
      final c = container((req) async {
        if (calls++ == 0) return http.Response('', 404);
        return publishing(req);
      }, retryInterval: Duration.zero);
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh();
      expect(knownWater(c), 'ch-kept');
      await notifier.refresh();
      expect(knownWater(c), 'ch-new');
    });

    test('quick retries of the diver do not end the wait', () async {
      // Two misses seconds apart say no more than one: the release is found
      // missing for as long as the upload takes.
      final publishing = _publishing('ch-new');
      var uploading = true;
      final c = container(
        (req) async => uploading ? http.Response('', 404) : publishing(req),
      );
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      for (var i = 0; i < 3; i++) {
        await notifier.refresh(retryNow: true);
        expect(notifier.lastFetchFailed, isTrue, reason: 'retry $i');
      }
      uploading = false;
      await notifier.refresh(retryNow: true);
      expect(knownWater(c), 'ch-new');
      expect(notifier.lastFetchFailed, isFalse);
    });

    test('a release in between starts the count again', () async {
      await keep('ch-kept');
      Future<http.Response> absent(http.Request req) async =>
          http.Response('', 404);
      var host = absent;
      final c = container(
        (req) => host(req),
        retryInterval: Duration.zero,
        recheckInterval: Duration.zero,
      );
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh(); // a first absence: kept
      host = _publishing('ch-new');
      await notifier.refresh();
      expect(knownWater(c), 'ch-new');
      host = absent;
      await notifier.refresh(); // a first absence again: kept
      expect(knownWater(c), 'ch-new');
    });
  });

  test('a broken manifest means no pack, not an error', () async {
    final c = container((req) async => http.Response('<html>', 200));
    await c.read(lakeLocatorProvider.future);
    await c.read(lakeLocatorProvider.notifier).refresh();
    expect(c.read(lakeLocatorProvider).hasError, isFalse);
    expect(c.read(lakeLocatorProvider).value, isNull);
  });

  test('disposing the container takes its coverage back', () async {
    final c = container(_publishing('ch-a'));
    await c.read(lakeLocatorProvider.future);
    await c.read(lakeLocatorProvider.notifier).refresh();
    expect(LakePackCoverage.locator, isNotNull);
    c.dispose();
    expect(LakePackCoverage.locator, isNull);
  });

  group('lakes downloaded for offline use, without a lake list', () {
    /// An offline store that holds lake [id], as an earlier run left it.
    Future<LakeOfflineStore> holding(String id) async {
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient((req) async => http.Response.bytes([1], 206)),
      );
      addTearDown(store.close);
      final manifest = LakePackManifest.parse(_manifest(id, _outlines(id)));
      await store.download(manifest.waters.single, manifest: manifest);
      return store;
    }

    /// The lakes the screens list, once the check for a release is over.
    Future<Iterable<String>?> shown(ProviderContainer c) async {
      final screen = c.listen(lakeScreenManifestProvider, (_, _) {});
      addTearDown(screen.close);
      final manifest = await c.read(lakeScreenManifestProvider.future);
      return manifest?.waters.map((w) => w.id);
    }

    test(
      'stay listed and removable when the list has a newer format',
      () async {
        await keep('ch-kept');
        final store = await holding('ch-kept');
        final newer = jsonEncode({
          ...jsonDecode(_manifest('ch-kept', _outlines('ch-kept'))) as Map,
          'schemaVersion': 99,
        });
        final c = container(
          (req) async => http.Response.bytes(utf8.encode(newer), 200),
          offline: store,
        );
        await c.read(lakeLocatorProvider.future);
        await c.read(lakeLocatorProvider.notifier).refresh();
        expect(c.read(lakeLocatorProvider).value, isNull, reason: 'forgotten');
        expect(await shown(c), ['ch-kept']);
        final lakes = c.listen(lakeOfflineLakesProvider, (_, _) {});
        addTearDown(lakes.close);
        expect(await c.read(lakeOfflineLakesProvider.future), {
          'ch-kept': LakeOfflineState.current,
        });
        expect(
          await store.copyOf('ch-kept'),
          isNotNull,
          reason: 'the sweep of dropped lakes leaves it alone',
        );
      },
    );

    test('are listed when the pack cannot be reached', () async {
      final c = container(
        (req) async => throw http.ClientException('offline'),
        offline: await holding('ch-kept'),
      );
      expect(await shown(c), ['ch-kept']);
    });

    test('give way to the release as soon as it is fetched', () async {
      final publishing = _publishing('ch-new');
      var offline = true;
      final c = container(
        (req) async =>
            offline ? throw http.ClientException('offline') : publishing(req),
        retryInterval: Duration.zero,
        offline: await holding('ch-kept'),
      );
      expect(await shown(c), ['ch-kept']);
      offline = false;
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(await shown(c), ['ch-new']);
    });

    test('that cannot be listed leave the failed check an error', () async {
      final c = container(
        (req) async => throw http.ClientException('offline'),
        offline: _UnreadableOfflineStore(temp),
      );
      await expectLater(shown(c), throwsA(isA<LakePackException>()));
    });
  });

  group('the manifest the lake map shows', () {
    String? shown(LakePackManifest? m) => m?.waters.single.id;

    test('is the known coverage, and asks for the release when due', () async {
      await keep('ch-kept');
      final c = container(_publishing('ch-new'));
      final screen = c.listen(lakePackManifestProvider, (_, _) {});
      addTearDown(screen.close);
      expect(shown(await c.read(lakePackManifestProvider.future)), 'ch-kept');
      await c.read(lakeLocatorProvider.notifier).refresh();
      expect(shown(await c.read(lakePackManifestProvider.future)), 'ch-new');
    });

    test('with nothing known, waits for the check', () async {
      final c = container(_publishing('ch-a'));
      final screen = c.listen(lakePackManifestProvider, (_, _) {});
      addTearDown(screen.close);
      expect(shown(await c.read(lakePackManifestProvider.future)), 'ch-a');
      // The release is shown before it is kept: let the save finish before
      // the folder goes (Windows does not delete a file still open).
      await c.read(lakeLocatorProvider.notifier).refresh();
    });

    test('with nothing known, a failed check is an error a retry clears at '
        'once', () async {
      var calls = 0;
      final publishing = _publishing('ch-a');
      final c = container((req) async {
        if (calls++ == 0) throw http.ClientException('offline');
        return publishing(req);
      });
      final screen = c.listen(lakePackManifestProvider, (_, _) {});
      addTearDown(screen.close);
      await expectLater(
        c.read(lakePackManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      // Within the retry interval: rebuilding alone asks nobody.
      c.invalidate(lakeLocatorProvider);
      c.invalidate(lakePackManifestProvider);
      await expectLater(
        c.read(lakePackManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      expect(calls, 1);
      // What the retry button does.
      final retried = c
          .read(lakeLocatorProvider.notifier)
          .refresh(retryNow: true);
      c.invalidate(lakePackManifestProvider);
      expect(shown(await c.read(lakePackManifestProvider.future)), 'ch-a');
      // The release is shown before it is kept: let the save finish before
      // the folder goes (Windows does not delete a file still open).
      await retried;
    });

    test('with nothing known, a refused check is an error a retry asks '
        'again at once', () async {
      var calls = 0;
      final publishing = _publishing('ch-a');
      final c = container((req) async {
        if (calls++ == 0) return http.Response('', 403);
        return publishing(req);
      });
      final screen = c.listen(lakePackManifestProvider, (_, _) {});
      addTearDown(screen.close);
      await expectLater(
        c.read(lakePackManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      expect(c.read(lakeLocatorProvider.notifier).lastFetchFailed, isTrue);
      // A refusal waits for the daily recheck, so only the diver's own retry
      // asks again today.
      final retried = c
          .read(lakeLocatorProvider.notifier)
          .refresh(retryNow: true);
      c.invalidate(lakePackManifestProvider);
      expect(shown(await c.read(lakePackManifestProvider.future)), 'ch-a');
      await retried;
      expect(calls, greaterThan(1));
      expect(c.read(lakeLocatorProvider.notifier).lastFetchFailed, isFalse);
    });

    test('a release found missing is an error first, since it may be '
        'uploading, and then nothing published', () async {
      final c = container(
        (req) async => http.Response('', 404),
        retryInterval: Duration.zero,
      );
      final screen = c.listen(lakePackManifestProvider, (_, _) {});
      addTearDown(screen.close);
      await expectLater(
        c.read(lakePackManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      c.invalidate(lakePackManifestProvider);
      expect(await c.read(lakePackManifestProvider.future), isNull);
    });
  });

  group('whether a screen without coverage waits for the pack', () {
    test(
      'is running while the release is fetched, idle once it is known',
      () async {
        final answer = Completer<void>();
        final publishing = _publishing('ch-a');
        final c = container((req) async {
          await answer.future;
          return publishing(req);
        });
        final pending = c.listen(lakePackPendingProvider, (_, _) {});
        addTearDown(pending.close);
        await c.read(lakeLocatorProvider.future);
        expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
        final notifier = c.read(lakeLocatorProvider.notifier);
        final check = notifier.refresh();
        await pumpEventQueue();
        expect(c.read(lakePackPendingProvider), LakePackCheck.running);
        answer.complete();
        await check;
        await pumpEventQueue();
        expect(knownWater(c), 'ch-a');
        expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
        expect(c.read(lakePackCheckProvider), LakePackCheck.idle);
      },
    );

    test('is failed when the fetch failed, running again on a retry', () async {
      var calls = 0;
      final answer = Completer<void>();
      final publishing = _publishing('ch-a');
      final c = container((req) async {
        if (calls++ == 0) throw http.ClientException('offline');
        await answer.future;
        return publishing(req);
      });
      final pending = c.listen(lakePackPendingProvider, (_, _) {});
      addTearDown(pending.close);
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh();
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.failed);
      // Within the retry interval nothing runs, and the failure stays.
      notifier.refreshIfDue();
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.failed);
      final retried = notifier.refresh(retryNow: true);
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.running);
      answer.complete();
      await retried;
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
    });

    test('a refused fetch is failed too', () async {
      final c = container((req) async => http.Response('', 403));
      final pending = c.listen(lakePackPendingProvider, (_, _) {});
      addTearDown(pending.close);
      await c.read(lakeLocatorProvider.future);
      await c.read(lakeLocatorProvider.notifier).refresh();
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.failed);
    });

    test('nothing published counts as failed until it is confirmed', () async {
      // One absence may be a release being replaced; a second one after the
      // retry interval says there is no pack.
      final c = container(
        (req) async => http.Response('', 404),
        retryInterval: Duration.zero,
      );
      final pending = c.listen(lakePackPendingProvider, (_, _) {});
      addTearDown(pending.close);
      await c.read(lakeLocatorProvider.future);
      final notifier = c.read(lakeLocatorProvider.notifier);
      await notifier.refresh();
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.failed);
      await notifier.refresh();
      await pumpEventQueue();
      expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
    });

    test(
      'a pack already known is never waited for, its recheck silent',
      () async {
        await keep('ch-kept');
        final c = container((req) => Completer<http.Response>().future);
        final pending = c.listen(lakePackPendingProvider, (_, _) {});
        addTearDown(pending.close);
        await c.read(lakeLocatorProvider.future);
        c.read(lakeLocatorProvider.notifier).refreshIfDue();
        await pumpEventQueue();
        expect(c.read(lakePackCheckProvider), LakePackCheck.running);
        expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
      },
    );

    test('reading the kept copy alone is no wait', () {
      final c = container(_publishing('ch-a'));
      final pending = c.listen(lakePackPendingProvider, (_, _) {});
      addTearDown(pending.close);
      expect(c.read(lakePackPendingProvider), LakePackCheck.idle);
    });
  });
}
