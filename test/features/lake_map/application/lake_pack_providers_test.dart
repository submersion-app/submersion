import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';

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

  test('a broken manifest means no pack, not an error', () async {
    final c = _container((req) async => http.Response('<html>', 200));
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
  });

  test('outlines that load give a locator', () async {
    final c = _container((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response(_manifest, 200);
    });
    final locator = await _readOnce(c, lakeLocatorProvider.future);
    expect(locator!.outlines.single.waterId, 'ch-a');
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
  });
}
