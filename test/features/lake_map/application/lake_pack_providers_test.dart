import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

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

/// A manifest with one water, [id], over [bbox] (west, south, east, north).
String _manifestOf(String id, List<double> bbox) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  'sources': [
    {
      'id': 'swissbathy3d',
      'name': 'swissBATHY3D',
      'attribution': '© swisstopo',
      'license': 'OGD',
      'url': 'https://www.swisstopo.admin.ch',
    },
  ],
  'waters': [
    {
      'id': id,
      'name': id,
      'country': 'CH',
      'sourceId': 'swissbathy3d',
      'bbox': bbox,
      'waterLevelM': 400.0,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/$id.pmtiles',
        'size': 1,
        'sha256': 'a' * 64,
      },
    },
  ],
});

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

/// Fails with [reason]: an error, not null, so the bathymetry resolver does
/// not take the pack as absent and cache another source's grid as final.
Matcher _failsWith(LakePackFailure reason) =>
    throwsA(isA<LakePackException>().having((e) => e.reason, 'reason', reason));

void main() {
  test('nothing published stays an error, never no pack', () async {
    final c = _container((req) async => http.Response('', 404));
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      _failsWith(LakePackFailure.missing),
    );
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
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      _failsWith(LakePackFailure.missing),
    );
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
      await expectLater(
        _readOnce(c, lakeLocatorProvider.future),
        _failsWith(LakePackFailure.missing),
      );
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
      await expectLater(
        _readOnce(c, lakeLocatorProvider.future),
        _failsWith(LakePackFailure.checksumMismatch),
      );
      expect(manifestRequests, 2);
    });
  });

  test('a page that is no manifest stays an error, so it is retried', () async {
    // A captive portal answers the manifest URL with its own page: turning
    // the pack off for the session would let other sources' grids be
    // cached as final for its lakes.
    final c = _container((req) async => http.Response('<html>', 200));
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      throwsA(
        isA<LakePackException>().having(
          (e) => e.reason,
          'reason',
          LakePackFailure.malformed,
        ),
      ),
    );
  });

  test('a manifest of a newer schema means no pack', () async {
    final c = _container(
      (req) async => http.Response('{"schemaVersion": 99}', 200),
    );
    expect(await _readOnce(c, lakePackManifestProvider.future), isNull);
  });

  test('the known waters include a newer manifest waiting for its '
      'outlines', () async {
    // The kept pair knows one lake; the next release, fetched but not yet
    // promoted, adds another far from it. A site there must still reach
    // the pack, or nothing would ever read its outlines and promote it.
    final temp = await Directory.systemTemp.createTemp('lake_known_');
    addTearDown(() => temp.delete(recursive: true));
    await File(
      p.join(temp.path, 'manifest.json'),
    ).writeAsString(_manifestOf('ch-zuerichsee', [8.5, 47.2, 8.9, 47.4]));
    await File(p.join(temp.path, 'manifest.next.json')).writeAsString(
      _manifestOf('de-starnberger-see', [11.2, 47.8, 11.4, 48.0]),
    );
    final container = ProviderContainer(
      overrides: [
        lakePackClientProvider.overrideWithValue(
          LakePackClient(
            client: MockClient((req) async => http.Response('', 500)),
            url: Uri.parse('https://example.org/manifest.json'),
            store: () async => temp,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(lakeKnownWatersProvider.future),
      unorderedEquals(const [
        LakeBbox(west: 8.5, south: 47.2, east: 8.9, north: 47.4),
        LakeBbox(west: 11.2, south: 47.8, east: 11.4, north: 48.0),
      ]),
    );
  });

  test('the known waters are read again once a new manifest arrives', () async {
    // A release adds a lake outside the kept manifest's: its sites must
    // reach the pack without waiting for the next session.
    final temp = await Directory.systemTemp.createTemp('lake_known_');
    addTearDown(() => temp.delete(recursive: true));
    await File(
      p.join(temp.path, 'manifest.json'),
    ).writeAsString(_manifestOf('ch-zuerichsee', [8.5, 47.2, 8.9, 47.4]));
    final client = LakePackClient(
      client: MockClient((req) async => http.Response(_manifest, 200)),
      url: Uri.parse('https://example.org/manifest.json'),
      store: () async => temp,
    );
    final container = ProviderContainer(
      overrides: [lakePackClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);
    const added = LakeBbox(west: 9.0, south: 47.0, east: 9.1, north: 47.1);
    expect(
      await container.read(lakeKnownWatersProvider.future),
      isNot(contains(added)),
    );

    await client.fetchManifest(); // the lake list loads the new release
    await pumpEventQueue();
    expect(
      await container.read(lakeKnownWatersProvider.future),
      contains(added),
    );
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
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      _failsWith(LakePackFailure.malformed),
    );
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

  test(
    'a missing outlines file stays an error, neither retried nor kept',
    () async {
      var outlineRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) {
          outlineRequests++;
          return http.Response('', 404);
        }
        return http.Response(_manifest, 200);
      });
      await expectLater(
        _readOnce(c, lakeLocatorProvider.future),
        _failsWith(LakePackFailure.missing),
      );
      // Not retried as if it were a network failure.
      expect(outlineRequests, 1);
      // Nor kept: the next screen asks again, in case it has been published.
      await expectLater(
        _readOnce(c, lakeLocatorProvider.future),
        _failsWith(LakePackFailure.missing),
      );
      expect(outlineRequests, 2);
    },
  );

  group('a lookup that does not watch the locator', () {
    test('gets it once a slow manifest arrives', () async {
      // The bathymetry resolver reads the locator with no screen open:
      // unheld, it would be disposed while the manifest downloads and
      // answer null, which reads as no pack.
      final manifest = Completer<void>();
      final c = _container((req) async {
        if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
        await manifest.future;
        return http.Response(_manifest, 200);
      });
      final lookup = readLakeLocator(c);
      // Long enough for Riverpod to dispose what nothing listens to.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      manifest.complete();
      expect((await lookup)!.outlines.single.waterId, 'ch-a');
    });

    test('fails at once while the network is down', () async {
      // Retried while someone listens, the manifest's future stays pending:
      // the lookup must not wait for the signal to come back.
      final c = _container((req) async {
        throw http.ClientException('offline');
      });
      await expectLater(
        readLakeLocator(c).timeout(const Duration(seconds: 5)),
        throwsA(_isNetwork),
      );
    });

    test('gets null for a manifest of a newer schema', () async {
      final c = _container(
        (req) async => http.Response('{"schemaVersion": 99}', 200),
      );
      expect(await readLakeLocator(c), isNull);
    });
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
    await expectLater(
      _readOnce(c, lakeLocatorProvider.future),
      _failsWith(LakePackFailure.malformed),
    );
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
        // with the manifest being re-uploaded (a 404 reads no body, which a
        // fake clock does not stream).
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
      // Settled, not retried on: a missing manifest is no network failure,
      // and an error rather than no pack.
      expect(settled.isLoading, isFalse);
      expect(
        settled.error,
        isA<LakePackException>().having(
          (e) => e.reason,
          'reason',
          LakePackFailure.missing,
        ),
      );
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
}
