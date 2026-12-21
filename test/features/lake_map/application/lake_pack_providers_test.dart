import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_extents.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

final _outlinesUrl = Uri.parse('https://example.org/outlines.geojson');

final _outlines = utf8.encode(
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'id': 'ch-a',
        'properties': {'name': 'A'},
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

final _manifest = jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  'outlines': {
    'url': _outlinesUrl.toString(),
    'size': _outlines.length,
    'sha256': sha256.convert(_outlines).toString(),
  },
  'sources': [
    {
      'id': 'src',
      'name': 'Source',
      'attribution': 'Source',
      'license': 'OGD',
      'url': 'https://example.org',
    },
  ],
  'waters': [
    {
      'id': 'ch-a',
      'name': 'A',
      'country': 'CH',
      'sourceId': 'src',
      'bbox': [9.0, 47.0, 9.1, 47.1],
      'waterLevelM': 400.0,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/ch-a.pmtiles',
        'size': 1,
        'sha256': sha256.convert([1]).toString(),
      },
    },
  ],
});

/// The manifest of a later release, whose outlines live at another URL.
final _outlinesUrlB = Uri.parse('https://example.org/outlines-b.geojson');
final _manifestB = _manifest.replaceAll(
  _outlinesUrl.toString(),
  _outlinesUrlB.toString(),
);

ProviderContainer _container(Future<http.Response> Function(http.Request) h) {
  final container = ProviderContainer(
    overrides: [
      lakePackClientProvider.overrideWithValue(
        LakePackClient(
          client: MockClient(h),
          url: Uri.parse('https://example.org/manifest.json'),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Reads [provider] while a listener holds it, then lets it go, as a screen
/// that opens and closes does.
Future<T> _readOnce<T>(
  ProviderContainer c,
  ProviderListenable<Future<T>> provider,
) async {
  final sub = c.listen(provider, (_, _) {});
  try {
    return await sub.read();
  } finally {
    sub.close();
    await c.pump();
  }
}

/// The first error [lakePackManifestProvider] shows a listening screen.
/// While Riverpod retries, its future stays pending, so the state is read.
Future<Object?> _firstManifestError(ProviderContainer c) async {
  final error = Completer<Object?>();
  final sub = c.listen(lakePackManifestProvider, (_, next) {
    if (next.hasError && !error.isCompleted) error.complete(next.error);
  }, fireImmediately: true);
  try {
    return await error.future;
  } finally {
    sub.close();
    await c.pump();
  }
}

/// The first locator [lakeLocatorProvider] gives a listening screen.
Future<LakeLocator> _firstLocator(ProviderContainer c) {
  final found = Completer<LakeLocator>();
  final sub = c.listen(lakeLocatorProvider, (_, next) {
    final locator = next.value;
    if (locator != null && !found.isCompleted) found.complete(locator);
  }, fireImmediately: true);
  return found.future.whenComplete(sub.close);
}

final _isNetwork = isA<LakePackException>().having(
  (e) => e.reason,
  'reason',
  LakePackFailure.network,
);

void main() {
  test('nothing published means no pack', () async {
    final c = _container((req) async => http.Response('', 404));
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
  });

  test('nothing published is asked again by the next screen', () async {
    // A 404 also comes back while the pack re-uploads manifest.json to
    // its release; kept, it would keep the pack off for the session.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      if (requests == 1) return http.Response('', 404);
      return http.Response(_manifest, 200);
    });
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(requests, 2);
  });

  group('a kept manifest whose outlines are gone', () {
    test('is fetched again when the pack has a newer one', () async {
      // The pack updates its release in place: the kept manifest names an
      // outlines file that was replaced.
      var manifestRequests = 0;
      var oldOutlineRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) {
          oldOutlineRequests++;
          return http.Response('', 404);
        }
        if (req.url == _outlinesUrlB) {
          return http.Response.bytes(_outlines, 200);
        }
        manifestRequests++;
        return http.Response(
          manifestRequests == 1 ? _manifest : _manifestB,
          200,
        );
      });
      final sub = c.listen(lakeLocatorProvider, (_, _) {});
      addTearDown(sub.close);
      final locator = await _firstLocator(c);
      expect(locator.manifest.outlines!.url, _outlinesUrlB);
      expect(oldOutlineRequests, 1);
    });

    test('is not fetched again and again when nothing changed', () async {
      var manifestRequests = 0;
      var outlineRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) {
          outlineRequests++;
          return http.Response('', 404);
        }
        manifestRequests++;
        return http.Response(_manifest, 200);
      });
      expect(await _readOnce(c, lakeLocatorProvider.future), isNull);
      await c.pump();
      // The manifest once, and once more to see whether it changed.
      expect(manifestRequests, 2);
      expect(outlineRequests, 1);
    });

    test('a mismatching outlines file also checks the manifest', () async {
      var manifestRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) return http.Response.bytes([1, 2], 200);
        manifestRequests++;
        return http.Response(_manifest, 200);
      });
      expect(await _readOnce(c, lakeLocatorProvider.future), isNull);
      expect(manifestRequests, 2);
    });
  });

  test('a broken manifest means no pack, not an error', () async {
    final c = _container((req) async => http.Response('<html>', 200));
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
  });

  test('a schema this build does not know means no pack', () async {
    final c = _container(
      (req) async => http.Response('{"schemaVersion": 99}', 200),
    );
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
  });

  test('a network failure stays an error, so it can be retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    expect(await _firstManifestError(c), _isNetwork);
  });

  test('after a network failure the next screen fetches again', () async {
    // Riverpod's own retries end after a few tries; a screen opened later,
    // back in coverage, must not find the pack off until a restart.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      if (requests == 1) throw http.ClientException('offline');
      return http.Response(_manifest, 200);
    });
    expect(await _firstManifestError(c), _isNetwork);
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(requests, 2);
  });

  test('after a broken manifest the next screen fetches again', () async {
    // A 200 with the wrong body (a proxy's block page) does not keep the
    // pack off once the diver is on another network.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      if (requests == 1) return http.Response('<html>', 200);
      return http.Response(_manifest, 200);
    });
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(requests, 2);
  });

  test('a manifest once read is kept', () async {
    var requests = 0;
    final c = _container((req) async {
      requests++;
      return http.Response(_manifest, 200);
    });
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(requests, 1);
  });

  test('a missing outlines file means no locator, not an error', () async {
    var outlineRequests = 0;
    final c = _container((req) async {
      if (req.url == _outlinesUrl) {
        outlineRequests++;
        return http.Response('', 404);
      }
      return http.Response(_manifest, 200);
    });
    expect(await _readOnce(c, lakeLocatorProvider.future), isNull);
    // Not retried as if it were a network failure.
    expect(outlineRequests, 1);
    // Nor kept: the next screen asks again, in case it has been published.
    expect(await _readOnce(c, lakeLocatorProvider.future), isNull);
    expect(outlineRequests, 2);
  });

  test('outlines that load give a locator', () async {
    final c = _container((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response(_manifest, 200);
    });
    final locator = await _readOnce(c, lakeLocatorProvider.future);
    expect(locator!.outlines.single.waterId, 'ch-a');
  });

  test('after a broken manifest the locator fetches again', () async {
    // The locator watches the manifest: kept itself, it would keep the
    // unusable manifest too, and the pack would stay off for the session.
    var manifestRequests = 0;
    final c = _container((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      manifestRequests++;
      if (manifestRequests == 1) return http.Response('<html>', 200);
      return http.Response(_manifest, 200);
    });
    expect(await _readOnce(c, lakeLocatorProvider.future), isNull);
    expect(await _readOnce(c, lakeLocatorProvider.future), isNotNull);
    expect(manifestRequests, 2);
  });

  group('a screen closed during a download', () {
    test('keeps the manifest that arrives after it', () async {
      var requests = 0;
      final asked = Completer<void>();
      final sent = Completer<http.Response>();
      final c = _container((req) {
        requests++;
        if (!asked.isCompleted) asked.complete();
        return sent.future;
      });
      final sub = c.listen(lakePackManifestProvider, (_, _) {});
      await asked.future;
      sub.close();
      await c.pump();
      sent.complete(http.Response(_manifest, 200));
      expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
      expect(requests, 1);
    });

    test('keeps the outlines that arrive after it', () async {
      var outlineRequests = 0;
      final asked = Completer<void>();
      final sent = Completer<http.Response>();
      final c = _container((req) {
        if (req.url != _outlinesUrl) {
          return Future.value(http.Response(_manifest, 200));
        }
        outlineRequests++;
        if (!asked.isCompleted) asked.complete();
        return sent.future;
      });
      final sub = c.listen(lakeLocatorProvider, (_, _) {});
      await asked.future;
      sub.close();
      await c.pump();
      sent.complete(http.Response.bytes(_outlines, 200));
      expect(await _readOnce(c, lakeLocatorProvider.future), isNotNull);
      expect(outlineRequests, 1);
    });

    test('makes no request after the download fails', () {
      fakeAsync((async) {
        var calls = 0;
        final sent = Completer<http.Response>();
        final c = _container((req) {
          calls++;
          return sent.future;
        });
        final sub = c.listen(lakePackManifestProvider, (_, _) {});
        async.flushMicrotasks();
        expect(calls, 1);
        sub.close();
        async.flushMicrotasks();
        sent.completeError(http.ClientException('offline'));
        async.elapse(const Duration(minutes: 10));
        expect(calls, 1);
      });
    });

    test('makes no request while the network stays down', () {
      fakeAsync((async) {
        var calls = 0;
        final c = _container((req) async {
          calls++;
          throw http.ClientException('offline');
        });
        final sub = c.listen(lakeLocatorProvider, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        sub.close();
        async.flushMicrotasks();
        final before = calls;
        async.elapse(const Duration(minutes: 10));
        expect(calls, before);
      });
    });
  });

  test('a network failure is retried for as long as it lasts', () {
    fakeAsync((async) {
      var calls = 0;
      final c = _container((req) async {
        calls++;
        // Offline for longer than Riverpod's own ten retries, then online
        // with nothing published.
        if (calls <= 12) throw http.ClientException('offline');
        return http.Response('', 404);
      });
      c.listen(lakePackManifestProvider, (_, _) {});
      async.flushMicrotasks();
      final failing = c.read(lakePackManifestProvider);
      expect(failing.error, isA<LakePackException>());
      expect(failing.isLoading, isTrue); // a retry is pending
      async.elapse(const Duration(minutes: 10));
      expect(calls, 13);
      final settled = c.read(lakePackManifestProvider);
      expect(settled.hasError, isFalse);
      expect(settled.hasValue, isTrue);
      expect(settled.value, isNull);
    });
  });

  group('retry', () {
    test('network failures and server errors are retried without end', () {
      for (final e in [
        const LakePackException(LakePackFailure.network, 'offline'),
        const LakePackException(LakePackFailure.httpStatus, 'HTTP 503', 503),
        const LakePackException(LakePackFailure.httpStatus, 'HTTP 429', 429),
      ]) {
        expect(lakePackRetry(0, e), isNotNull, reason: '$e');
        expect(lakePackRetry(50, e), kLakePackMaxRetryDelay, reason: '$e');
      }
    });

    test('a file that will not change on its own is not retried', () {
      for (final e in [
        const LakePackException(LakePackFailure.httpStatus, 'HTTP 403', 403),
        const LakePackException(LakePackFailure.missing, 'HTTP 404'),
        const LakePackException(LakePackFailure.malformed),
        const LakePackException(LakePackFailure.checksumMismatch),
        const LakePackException(LakePackFailure.tooLarge),
        const LakePackException(LakePackFailure.unsupportedFormat),
      ]) {
        expect(lakePackRetry(0, e), isNull, reason: '$e');
      }
      expect(lakePackRetry(0, StateError('bug')), isNull);
    });

    test('backs off to at most a minute and never gives up', () {
      const offline = LakePackException(LakePackFailure.network);
      expect(lakePackRetry(0, offline), const Duration(milliseconds: 200));
      expect(lakePackRetry(3, offline), const Duration(milliseconds: 1600));
      expect(lakePackRetry(8, offline), const Duration(milliseconds: 51200));
      expect(lakePackRetry(9, offline), const Duration(minutes: 1));
      expect(lakePackRetry(500, offline), const Duration(minutes: 1));
    });

    test('drives both lake pack providers', () {
      expect(lakePackManifestProvider.retry, lakePackRetry);
      expect(lakeLocatorProvider.retry, lakePackRetry);
    });
  });

  group('readLakeLocator, for a caller no screen holds', () {
    // The bathymetry source reads the locator without listening. A bare
    // ref.read let the autoDispose locator go while it waited for the
    // manifest, and it then answered null: "no pack" on every launch.
    Future<LakeLocator?> read(
      ProviderContainer c, {
      Duration wait = const Duration(seconds: 20),
    }) => c.read(
      Provider<Future<LakeLocator?> Function()>(
        (ref) =>
            () => readLakeLocator(ref, wait: wait),
      ),
    )();

    test('gives the locator on the first read', () async {
      final c = _container((req) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
        return http.Response(_manifest, 200);
      });
      expect(await read(c), isNotNull);
    });

    test('waits for the locator built from a replaced manifest', () async {
      var manifestRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) return http.Response('', 404);
        if (req.url == _outlinesUrlB) {
          return http.Response.bytes(_outlines, 200);
        }
        manifestRequests++;
        return http.Response(
          manifestRequests == 1 ? _manifest : _manifestB,
          200,
        );
      });
      final locator = await read(c);
      expect(locator?.manifest.outlines!.url, _outlinesUrlB);
    });

    test('gives up after the wait and leaves nothing retrying', () {
      fakeAsync((async) {
        var calls = 0;
        final c = _container((req) async {
          calls++;
          throw http.ClientException('offline');
        });
        Object? failure;
        read(
          c,
          wait: const Duration(seconds: 5),
        ).then<void>((_) {}, onError: (Object e) => failure = e);
        async.elapse(const Duration(seconds: 6));
        expect(failure, isA<TimeoutException>());
        final before = calls;
        async.elapse(const Duration(minutes: 10));
        expect(calls, before);
      });
    });
  });

  group('lake pack extents', () {
    Future<ProviderContainer> withPrefs(Map<String, Object> stored) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    const walensee = LakeBbox(
      west: 9.09914,
      south: 47.11047,
      east: 9.30196,
      north: 47.13974,
    );
    final manifest = LakePackManifest(
      schemaVersion: 0,
      release: 'v0',
      prototype: true,
      sources: const [],
      waters: [
        LakeWater(
          id: 'ch-walensee',
          name: 'Walensee',
          country: 'CH',
          sourceId: 'swissbathy3d',
          bbox: walensee,
          waterLevelM: 419,
          minZoom: 10,
          maxZoom: 17,
          asset: LakePackAsset(
            url: Uri.parse('https://example.org/w.pmtiles'),
            size: 1,
            sha256: 'a' * 64,
          ),
        ),
      ],
    );

    test('before any manifest, the release v0 region', () async {
      final c = await withPrefs({});
      expect(
        c.read(lakePackExtentsProvider).boxes,
        LakePackExtents.releaseV0.boxes,
      );
    });

    test('a manifest read is remembered across launches', () async {
      final first = await withPrefs({});
      first.read(lakePackExtentsProvider.notifier).remember(manifest);
      expect(first.read(lakePackExtentsProvider).boxes, [walensee]);

      final prefs = await SharedPreferences.getInstance();
      final next = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(next.dispose);
      final extents = next.read(lakePackExtentsProvider);
      expect(extents.boxes, [walensee]);
      // Bonaire is outside, so its bathymetry never waits on the pack.
      expect(extents.mayCover(const GeoPoint(12.16, -68.29)), isFalse);
    });

    test('remember names each water only the first time it appears', () async {
      final c = await withPrefs({});
      final notifier = c.read(lakePackExtentsProvider.notifier);
      List<LakeBbox> boxes(List<LakeWater> waters) => [
        for (final w in waters) w.bbox,
      ];
      final first = notifier.remember(manifest);
      expect(boxes(first), [walensee]);
      // Not seen until marked: a cleanup that failed comes back next time.
      expect(boxes(notifier.remember(manifest)), [walensee]);
      notifier.markSeen(first);
      expect(notifier.remember(manifest), isEmpty);
      const zuerichsee = LakeBbox(
        west: 8.533,
        south: 47.19949,
        east: 8.81703,
        north: 47.3666,
      );
      final more = manifest.copyWith(
        waters: [
          ...manifest.waters,
          manifest.waters.first.copyWith(id: 'ch-zuerichsee', bbox: zuerichsee),
        ],
      );
      expect(boxes(notifier.remember(more)), [zuerichsee]);
    });

    test('unreadable stored extents fall back to release v0', () async {
      final c = await withPrefs({'lake_pack_extents': 'garbage'});
      expect(
        c.read(lakePackExtentsProvider).boxes,
        LakePackExtents.releaseV0.boxes,
      );
    });
  });
}
