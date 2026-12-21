import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';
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

/// An unusable pack file: an error, so a resolve near the pack's lakes is
/// not taken as definitive, rather than "no pack".
Matcher _fails(LakePackFailure reason) =>
    throwsA(isA<LakePackException>().having((e) => e.reason, 'reason', reason));

void main() {
  // Reading a manifest registers its captions in a process-wide map, and CI
  // runs many test files in one isolate: put it back after every test.
  late Map<String, String> captionsBefore;
  setUp(() => captionsBefore = Map.of(lakePackSourceCaptions));
  tearDown(
    () => lakePackSourceCaptions
      ..clear()
      ..addAll(captionsBefore),
  );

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
      await expectLater(
        _readOnce(c, lakeLocatorProvider.future),
        _fails(LakePackFailure.missing),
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
        _fails(LakePackFailure.checksumMismatch),
      );
      expect(manifestRequests, 2);
    });
  });

  test('a broken manifest is an error that is not retried', () async {
    // Taken as "no pack", another source's grid would be cached as final
    // for the pack's lakes and kept after the pack works again.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      return http.Response('<html>', 200);
    });
    final sub = c.listen(lakePackManifestProvider, (_, _) {});
    addTearDown(sub.close);
    await expectLater(
      c.read(lakePackManifestProvider.future),
      _fails(LakePackFailure.malformed),
    );
    await c.pump();
    expect(c.read(lakePackManifestProvider).isLoading, isFalse);
    expect(requests, 1);
  });

  test('a schema too new is an error that is kept', () async {
    // This build will not read it however often it asks, so it does not.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      return http.Response(
        _manifest.replaceFirst('"schemaVersion":0', '"schemaVersion":99'),
        200,
      );
    });
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      _fails(LakePackFailure.unsupportedFormat),
    );
    await expectLater(
      _readOnce(c, lakePackManifestProvider.future),
      _fails(LakePackFailure.unsupportedFormat),
    );
    expect(requests, 1);
  });

  test('reading the manifest takes the captions of its sources', () async {
    final c = _container(
      (req) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'schemaVersion': 0,
            'release': 'v0',
            'sources': [
              {
                'id': 'test-survey',
                'name': 'Test survey',
                'attribution': 'Test office',
                'license': 'CC BY',
                'url': 'https://example.org/survey',
              },
            ],
            'waters': <Object>[],
          }),
        ),
        200,
      ),
    );
    expect(await _readOnce(c, lakePackManifestProvider.future), isNotNull);
    expect(lakePackSourceCaptions['test-survey'], 'Test survey (Test office)');
  });

  group('reads for a resolve with no screen open', () {
    // The repository reads without listening, so a failure or a missing
    // pack is not kept by the provider: asked again at once, every resolve
    // downloaded the pack again (the outlines twice, for probe and fetch).
    test('a failure is the answer for a while, then asked again', () {
      fakeAsync((async) {
        var calls = 0;
        final c = _container((req) async {
          calls++;
          throw http.ClientException('offline');
        });
        final read = Provider(
          (ref) =>
              () => readSettled(ref, lakePackManifestProvider),
        );
        Object? failure;
        void readOnce() {
          failure = null;
          c
              .read(read)()
              .then(
                (_) {},
                onError: (Object e) {
                  failure = e;
                },
              );
          // As between two resolves: the read settles and a provider that
          // keeps nothing is disposed.
          async.elapse(const Duration(milliseconds: 10));
        }

        readOnce();
        // The pack's own failure, not Riverpod's note that the provider
        // was disposed while loading.
        expect(failure, _isNetwork);
        expect(calls, 1);
        readOnce();
        expect(failure, _isNetwork);
        expect(calls, 1);
        async.elapse(kLakePackMaxRetryDelay + const Duration(seconds: 1));
        readOnce();
        expect(calls, 2);
      });
    });

    test('a first fetch a screen keeps retrying fails at its error', () async {
      // The screen's listener keeps the provider, and so its retries,
      // alive: its future does not settle while they go on.
      final c = _container(
        (req) async => throw http.ClientException('offline'),
      );
      c.listen(lakePackManifestProvider, (_, _) {});
      final read = Provider(
        (ref) =>
            () => readSettled(ref, lakePackManifestProvider),
      );
      await expectLater(
        c.read(read)().timeout(const Duration(seconds: 1)),
        throwsA(_isNetwork),
      );
    });

    test('replaced outlines are read from the new manifest at once', () async {
      // The failure that found them gone fetched the manifest again; kept
      // as the answer for a minute, it failed every resolve meanwhile.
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
      final read = Provider(
        (ref) =>
            () => readLakeLocator(ref),
      );
      await expectLater(c.read(read)(), _fails(LakePackFailure.missing));
      await c.pump(); // as between two resolves
      final locator = await c.read(read)();
      expect(locator!.manifest.outlines!.url, _outlinesUrlB);
    });

    test('broken outlines are not downloaded by every resolve', () async {
      var manifestRequests = 0;
      var outlineRequests = 0;
      final c = _container((req) async {
        if (req.url == _outlinesUrl) {
          outlineRequests++;
          return http.Response.bytes([1, 2], 200);
        }
        manifestRequests++;
        return http.Response(_manifest, 200);
      });
      final read = Provider(
        (ref) =>
            () => readLakeLocator(ref),
      );
      for (var i = 0; i < 3; i++) {
        await expectLater(
          c.read(read)(),
          _fails(LakePackFailure.checksumMismatch),
        );
        await c.pump(); // as between two resolves
      }
      expect(outlineRequests, 1);
      // Once, and once more to see whether it changed.
      expect(manifestRequests, 2);
    });

    test('with no pack published no locator is built', () async {
      var requests = 0;
      final c = _container((req) async {
        requests++;
        return http.Response('', 404);
      });
      final read = Provider(
        (ref) =>
            () => readLakeLocator(ref),
      );
      expect(await c.read(read)(), isNull);
      await c.pump();
      expect(await c.read(read)(), isNull);
      await c.pump();
      expect(requests, 1);
      expect(c.exists(lakeLocatorProvider), isFalse);
    });
  });

  group('read for a resolve', () {
    // Waiting for the provider's future while a retry is pending held a
    // resolve (and every cached lake grid) until the last retry failed.
    Future<void> failing(ProviderContainer c) {
      final seen = Completer<void>();
      c.listen(lakePackManifestProvider, (_, next) {
        if (next.hasError && !seen.isCompleted) seen.complete();
      }, fireImmediately: true);
      return seen.future;
    }

    test('a manifest being retried fails at once', () async {
      final c = _container(
        (req) async => throw http.ClientException('offline'),
      );
      final read = Provider(
        (ref) =>
            () => readSettled(ref, lakePackManifestProvider),
      );
      await failing(c);
      await expectLater(
        c.read(read)().timeout(const Duration(seconds: 1)),
        throwsA(isA<LakePackException>()),
      );
    });

    test('the locator fails at once while the manifest is retried', () async {
      final c = _container(
        (req) async => throw http.ClientException('offline'),
      );
      final read = Provider(
        (ref) =>
            () => readLakeLocator(ref),
      );
      await failing(c);
      await expectLater(
        c.read(read)().timeout(const Duration(seconds: 1)),
        throwsA(isA<LakePackException>()),
      );
    });

    test('a first fetch is waited for', () async {
      final c = _container((req) async => http.Response('', 404));
      final read = Provider(
        (ref) =>
            () => readSettled(ref, lakePackManifestProvider),
      );
      expect(await c.read(read)(), isNull);
      expect(await c.read(read)(), isNull); // and then read as loaded
    });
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
      _fails(LakePackFailure.malformed),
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

  test('a missing outlines file is an error, not retried or kept', () async {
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
      _fails(LakePackFailure.missing),
    );
    // Not retried as if it were a network failure.
    expect(outlineRequests, 1);
    // Nor kept: the next screen asks again, in case it has been published.
    await expectLater(
      _readOnce(c, lakeLocatorProvider.future),
      _fails(LakePackFailure.missing),
    );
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
    await expectLater(
      _readOnce(c, lakeLocatorProvider.future),
      _fails(LakePackFailure.malformed),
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
}
