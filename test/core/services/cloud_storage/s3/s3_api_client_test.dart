import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_api_client.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_config.dart';

S3Config minioConfig() => S3Config(
  endpoint: 'http://nas.local:9000',
  bucket: 'dive-sync',
  accessKeyId: 'ak',
  secretAccessKey: 'sk',
);

S3Config awsConfig() => S3Config(
  endpoint: '',
  region: 'eu-west-1',
  bucket: 'dive-sync',
  accessKeyId: 'ak',
  secretAccessKey: 'sk',
);

S3ApiClient clientWith(S3Config config, MockClient mock) => S3ApiClient(
  config,
  httpClient: mock,
  now: () => DateTime.utc(2026, 6, 9, 12),
  retryDelay: Duration.zero,
);

/// Always picks the low end of the jitter range, so a backoff test asserts
/// the guaranteed floor rather than a random draw above it.
class _MinJitter implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;
}

String malformedAuthBody(String expectedRegion) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<Error><Code>AuthorizationHeaderMalformed</Code>'
    '<Message>the region is wrong; expecting $expectedRegion</Message>'
    '<Region>$expectedRegion</Region></Error>';

void main() {
  group('request shape', () {
    test(
      'path-style custom endpoint: bucket in path, port preserved',
      () async {
        late http.Request seen;
        final mock = MockClient((request) async {
          seen = request;
          return http.Response('', 200);
        });
        await clientWith(
          minioConfig(),
          mock,
        ).putObject('submersion-sync/file.json', Uint8List.fromList([1, 2]));

        expect(seen.method, 'PUT');
        expect(
          seen.url.toString(),
          'http://nas.local:9000/dive-sync/submersion-sync/file.json',
        );
        expect(seen.bodyBytes, [1, 2]);
        expect(seen.headers['authorization'], startsWith('AWS4-HMAC-SHA256 '));
        expect(seen.headers['x-amz-date'], '20260609T120000Z');
        expect(seen.headers['x-amz-content-sha256'], isNotNull);
      },
    );

    test('virtual-hosted AWS: bucket in host, regional endpoint', () async {
      late http.Request seen;
      final mock = MockClient((request) async {
        seen = request;
        return http.Response.bytes([9, 9], 200);
      });
      await clientWith(
        awsConfig(),
        mock,
      ).getObject('submersion-sync/file.json');

      expect(
        seen.url.toString(),
        'https://dive-sync.s3.eu-west-1.amazonaws.com/submersion-sync/file.json',
      );
    });

    test(
      'AWS with pathStyle forced: bucket in path on regional host',
      () async {
        late http.Request seen;
        final mock = MockClient((request) async {
          seen = request;
          return http.Response.bytes([9], 200);
        });
        final config = awsConfig().copyWith(pathStyle: true);
        await clientWith(config, mock).getObject('k.json');

        expect(
          seen.url.toString(),
          'https://s3.eu-west-1.amazonaws.com/dive-sync/k.json',
        );
      },
    );

    test(
      'dotted AWS bucket routes path-style to dodge the wildcard cert (#335)',
      () async {
        late http.Request seen;
        final mock = MockClient((request) async {
          seen = request;
          return http.Response.bytes([9], 200);
        });
        // pathStyle defaults to false for AWS; the dot must force it anyway,
        // otherwise the host would be my.dive.bucket.s3...amazonaws.com and
        // fail the *.s3.<region>.amazonaws.com TLS handshake.
        final config = awsConfig().copyWith(bucket: 'my.dive.bucket');
        await clientWith(config, mock).getObject('k.json');

        expect(seen.url.host, 's3.eu-west-1.amazonaws.com');
        expect(
          seen.url.toString(),
          'https://s3.eu-west-1.amazonaws.com/my.dive.bucket/k.json',
        );
      },
    );

    test('keys needing encoding sign and ship the same bytes', () async {
      late http.Request seen;
      final mock = MockClient((request) async {
        seen = request;
        return http.Response('', 200);
      });
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('sub dir/submersion_sync_ā.json', Uint8List.fromList([1]));
      expect(
        seen.url.toString(),
        'http://nas.local:9000/dive-sync/sub%20dir/submersion_sync_%C4%81.json',
      );
    });
  });

  group('hashing a request body', () {
    // sha256sum of 300 KiB of zeros.
    const largeBodyHash =
        '7818f5542a0404157573be6cffc0e0c8e68ce3c0f5d17d07ccdd9313fb700baf';

    Future<(http.Request, int)> sendBody(int length) async {
      late http.Request seen;
      var hops = 0;
      final mock = MockClient((request) async {
        seen = request;
        return http.Response('', 200);
      });
      await S3ApiClient(
        minioConfig(),
        httpClient: mock,
        hashRunner: <R>(work) async {
          hops++;
          return Isolate.run(work);
        },
      ).putObject('k', Uint8List(length));
      return (seen, hops);
    }

    test('a large body is hashed on another isolate', () async {
      final (request, hops) = await sendBody(300 * 1024);
      expect(hops, 1);
      expect(request.headers['x-amz-content-sha256'], largeBodyHash);
    });

    test('a small body is hashed here', () async {
      final (_, hops) = await sendBody(16);
      expect(hops, 0);
    });
  });

  group('putObject', () {
    test('completes on 200', () async {
      final mock = MockClient((_) async => http.Response('', 200));
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('k', Uint8List.fromList([1]));
    });

    test('403 throws CloudStorageException mentioning access', () async {
      final mock = MockClient((_) async => http.Response('denied', 403));
      expect(
        () => clientWith(
          minioConfig(),
          mock,
        ).putObject('k', Uint8List.fromList([1])),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('Access denied'),
          ),
        ),
      );
    });
  });

  group('getObject', () {
    test('returns body bytes on 200', () async {
      final mock = MockClient(
        (_) async => http.Response.bytes([10, 20, 30], 200),
      );
      final bytes = await clientWith(minioConfig(), mock).getObject('k');
      expect(bytes, [10, 20, 30]);
    });

    test('404 throws CloudStorageException naming the key', () async {
      final mock = MockClient((_) async => http.Response('missing', 404));
      expect(
        () => clientWith(minioConfig(), mock).getObject('gone.json'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('gone.json'),
          ),
        ),
      );
    });
  });

  group('retry', () {
    test('retries once after a transport error, then succeeds', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        if (calls == 1) throw http.ClientException('connection reset');
        return http.Response('', 200);
      });
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('k', Uint8List.fromList([1]));
      expect(calls, 2);
    });

    test('retries once after a 5xx, then succeeds', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return http.Response('oops', calls == 1 ? 500 : 200);
      });
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('k', Uint8List.fromList([1]));
      expect(calls, 2);
    });

    test(
      'persistent transport failure surfaces CloudStorageException',
      () async {
        final mock = MockClient((_) async {
          throw http.ClientException('refused');
        });
        expect(
          () => clientWith(minioConfig(), mock).getObject('k'),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.message,
              'message',
              contains('nas.local'),
            ),
          ),
        );
      },
    );

    // Issue #942: a base publish is 15+ sequential multi-megabyte PUTs. With
    // only two attempts 500ms apart - the same network moment on a mobile
    // radio - one routine blip aborted the whole sync, and nothing is
    // resumable, so the next attempt re-uploaded the entire base. Success was
    // p^N and never improved.
    test(
      'rides out a burst of transport errors within the attempt budget',
      () async {
        var calls = 0;
        final mock = MockClient((_) async {
          calls++;
          if (calls < 4) throw const SocketException('network unreachable');
          return http.Response('', 200);
        });
        await clientWith(
          minioConfig(),
          mock,
        ).putObject('k', Uint8List.fromList([1]));
        expect(calls, 4);
      },
    );

    test('gives up after maxAttempts rather than retrying forever', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        throw http.ClientException('refused');
      });
      final client = S3ApiClient(
        minioConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 9, 12),
        retryDelay: Duration.zero,
        maxAttempts: 3,
      );

      await expectLater(
        client.getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
      expect(calls, 3);
    });

    test('retries a 5xx across the whole attempt budget', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return http.Response('oops', calls < 4 ? 503 : 200);
      });
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('k', Uint8List.fromList([1]));
      expect(calls, 4);
    });

    // 503 SlowDown is the AWS throttle signal and was already retried as a
    // 5xx; R2/B2/MinIO use 429 for the same condition and it was not.
    test('retries a 429 throttle response', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return http.Response('slow down', calls == 1 ? 429 : 200);
      });
      await clientWith(
        minioConfig(),
        mock,
      ).putObject('k', Uint8List.fromList([1]));
      expect(calls, 2);
    });

    test('backoff grows exponentially and is capped', () {
      const base = Duration(milliseconds: 500);
      const cap = Duration(seconds: 8);
      Duration at(int attempt) =>
          S3ApiClient.backoffCeilingFor(base, attempt, cap);

      expect(at(1), const Duration(milliseconds: 500));
      expect(at(2), const Duration(seconds: 1));
      expect(at(3), const Duration(seconds: 2));
      expect(at(4), const Duration(seconds: 4));
      expect(at(5), cap);
      expect(at(9), cap, reason: 'must not overflow past the cap');
    });

    test('a zero base delay stays zero at every attempt', () {
      for (var attempt = 1; attempt <= 6; attempt++) {
        expect(
          S3ApiClient.backoffCeilingFor(
            Duration.zero,
            attempt,
            const Duration(seconds: 8),
          ),
          Duration.zero,
        );
      }
    });

    // A negative delay survives backoffCeilingFor (it is below the cap, so it
    // is returned as-is) and reaches Random.nextInt with a non-positive max,
    // which throws RangeError deep inside a retry. Fail at construction
    // instead, where the misconfiguration is visible.
    test('rejects a retry configuration that cannot produce a delay', () {
      S3ApiClient build({
        int maxAttempts = 6,
        Duration retryDelay = const Duration(milliseconds: 500),
        Duration maxRetryDelay = const Duration(seconds: 16),
      }) => S3ApiClient(
        minioConfig(),
        httpClient: MockClient((_) async => http.Response('', 200)),
        maxAttempts: maxAttempts,
        retryDelay: retryDelay,
        maxRetryDelay: maxRetryDelay,
      );

      expect(() => build(maxAttempts: 0), throwsA(isA<AssertionError>()));
      expect(
        () => build(retryDelay: const Duration(milliseconds: -1)),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => build(maxRetryDelay: const Duration(seconds: -1)),
        throwsA(isA<AssertionError>()),
      );
      expect(build, returnsNormally);
    });

    // Equal jitter, not full jitter: the floor is the point. A run of
    // near-zero waits would spend the whole budget inside the dropout the
    // backoff exists to outlast.
    test('the jittered wait never drops below half the ceiling', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        throw http.ClientException('refused');
      });
      final client = S3ApiClient(
        minioConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 9, 12),
        retryDelay: const Duration(milliseconds: 40),
        maxAttempts: 3,
        maxRetryDelay: const Duration(seconds: 8),
        random: _MinJitter(),
      );

      final stopwatch = Stopwatch()..start();
      await expectLater(
        client.getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
      stopwatch.stop();

      expect(calls, 3);
      // Ceilings 40ms then 80ms; the floor is half of each. Asserted as a
      // lower bound only, so a loaded machine cannot flake it.
      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(60));
    });
  });

  group('headObject', () {
    test('parses key, last-modified, and size from headers', () async {
      final mock = MockClient(
        (_) async => http.Response(
          '',
          200,
          headers: {
            'last-modified': 'Wed, 03 Jun 2026 10:15:30 GMT',
            'content-length': '2048',
          },
        ),
      );
      final info = await clientWith(minioConfig(), mock).headObject('k.json');
      expect(info, isNotNull);
      expect(info!.key, 'k.json');
      expect(info.lastModified, DateTime.utc(2026, 6, 3, 10, 15, 30));
      expect(info.size, 2048);
    });

    test('returns null on 404', () async {
      final mock = MockClient((_) async => http.Response('', 404));
      expect(await clientWith(minioConfig(), mock).headObject('k'), isNull);
    });
  });

  group('deleteObject', () {
    test('204 and 404 both complete without throwing', () async {
      for (final status in [204, 404]) {
        final mock = MockClient((_) async => http.Response('', status));
        await clientWith(minioConfig(), mock).deleteObject('k');
      }
    });
  });

  group('listObjects', () {
    const pageOne = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <Name>dive-sync</Name>
  <Prefix>submersion-sync/</Prefix>
  <IsTruncated>true</IsTruncated>
  <NextContinuationToken>token-1</NextContinuationToken>
  <Contents>
    <Key>submersion-sync/submersion_sync_device-a.json</Key>
    <LastModified>2026-06-01T10:00:00.000Z</LastModified>
    <Size>2048</Size>
  </Contents>
  <Contents>
    <Key>submersion-sync/submersion_sync_device-b.json</Key>
    <LastModified>2026-06-02T11:30:00.000Z</LastModified>
    <Size>4096</Size>
  </Contents>
</ListBucketResult>''';

    const pageTwo = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <Name>dive-sync</Name>
  <Prefix>submersion-sync/</Prefix>
  <IsTruncated>false</IsTruncated>
  <Contents>
    <Key>submersion-sync/submersion_sync_device-c.json</Key>
    <LastModified>2026-06-03T09:00:00.000Z</LastModified>
    <Size>1024</Size>
  </Contents>
</ListBucketResult>''';

    test('follows continuation tokens across pages', () async {
      final seenUrls = <Uri>[];
      final mock = MockClient((request) async {
        seenUrls.add(request.url);
        final isSecondPage =
            request.url.queryParameters['continuation-token'] == 'token-1';
        return http.Response(isSecondPage ? pageTwo : pageOne, 200);
      });

      final objects = await clientWith(
        minioConfig(),
        mock,
      ).listObjects(prefix: 'submersion-sync/');

      expect(objects, hasLength(3));
      expect(objects[0].key, 'submersion-sync/submersion_sync_device-a.json');
      expect(objects[0].lastModified, DateTime.utc(2026, 6, 1, 10));
      expect(objects[0].size, 2048);
      expect(objects[2].key, 'submersion-sync/submersion_sync_device-c.json');

      expect(seenUrls, hasLength(2));
      expect(seenUrls[0].queryParameters['list-type'], '2');
      expect(seenUrls[0].queryParameters['prefix'], 'submersion-sync/');
      expect(seenUrls[1].queryParameters['continuation-token'], 'token-1');
    });

    test('list URL targets the bucket root, not an object', () async {
      late Uri seen;
      final mock = MockClient((request) async {
        seen = request.url;
        return http.Response(pageTwo, 200);
      });
      await clientWith(minioConfig(), mock).listObjects(prefix: 'p/');
      expect(seen.path, '/dive-sync/');
    });

    test('maxKeys caps the listing to a single page', () async {
      final seenUrls = <Uri>[];
      final mock = MockClient((request) async {
        seenUrls.add(request.url);
        return http.Response(pageOne, 200); // IsTruncated=true + token
      });
      final objects = await clientWith(
        minioConfig(),
        mock,
      ).listObjects(prefix: 'submersion-sync/', maxKeys: 1);
      expect(seenUrls, hasLength(1));
      expect(seenUrls.single.queryParameters['max-keys'], '1');
      expect(objects, hasLength(2)); // page contents returned as-is
    });
  });

  group('error code mapping', () {
    test('RequestTimeTooSkewed surfaces a clock message', () async {
      const skewBody = '''
<?xml version="1.0" encoding="UTF-8"?>
<Error>
  <Code>RequestTimeTooSkewed</Code>
  <Message>The difference between the request time and the current time is too large.</Message>
</Error>''';
      final mock = MockClient((_) async => http.Response(skewBody, 403));
      expect(
        () => clientWith(minioConfig(), mock).getObject('k'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('clock'),
          ),
        ),
      );
    });

    test('NoSuchBucket surfaces the bucket name', () async {
      const noBucketBody = '''
<?xml version="1.0" encoding="UTF-8"?>
<Error>
  <Code>NoSuchBucket</Code>
  <Message>The specified bucket does not exist</Message>
</Error>''';
      final mock = MockClient((_) async => http.Response(noBucketBody, 404));
      expect(
        () => clientWith(minioConfig(), mock).listObjects(prefix: 'p/'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('dive-sync'),
          ),
        ),
      );
    });

    test('error messages never contain the secret key', () async {
      final mock = MockClient((_) async => http.Response('x', 403));
      try {
        await clientWith(minioConfig(), mock).getObject('k');
        fail('expected CloudStorageException');
      } on CloudStorageException catch (e) {
        expect(e.toString(), isNot(contains('sk')));
      }
    });
  });

  group('retry and decoding hardening', () {
    test(
      'second 5xx surfaces as CloudStorageException with the status',
      () async {
        final mock = MockClient((_) async => http.Response('oops', 503));
        expect(
          () => clientWith(minioConfig(), mock).getObject('k'),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.message,
              'message',
              contains('503'),
            ),
          ),
        );
      },
    );

    test('5xx followed by a transport error is wrapped, not leaked', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        if (calls == 1) return http.Response('oops', 500);
        throw http.ClientException('connection reset');
      });
      expect(
        () => clientWith(minioConfig(), mock).getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('TLS handshake failures are wrapped, not leaked', () async {
      final mock = MockClient((_) async {
        throw const HandshakeException('self-signed certificate');
      });
      expect(
        () => clientWith(minioConfig(), mock).getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('list decodes keys as UTF-8 regardless of charset header', () async {
      const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <IsTruncated>false</IsTruncated>
  <Contents>
    <Key>submersion-sync/sync_ā.json</Key>
    <LastModified>2026-06-01T10:00:00.000Z</LastModified>
    <Size>1</Size>
  </Contents>
</ListBucketResult>''';
      final mock = MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(xml),
          200,
          headers: {'content-type': 'application/xml'},
        ),
      );
      final objects = await clientWith(
        minioConfig(),
        mock,
      ).listObjects(prefix: 'submersion-sync/');
      expect(objects.single.key, 'submersion-sync/sync_ā.json');
    });

    test(
      'IsTruncated without a token terminates with partial results',
      () async {
        const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <IsTruncated>true</IsTruncated>
  <Contents>
    <Key>p/a.json</Key>
    <LastModified>2026-06-01T10:00:00.000Z</LastModified>
    <Size>1</Size>
  </Contents>
</ListBucketResult>''';
        var calls = 0;
        final mock = MockClient((_) async {
          calls++;
          return http.Response(xml, 200);
        });
        final objects = await clientWith(
          minioConfig(),
          mock,
        ).listObjects(prefix: 'p/');
        expect(objects, hasLength(1));
        expect(calls, 1);
      },
    );

    test('4xx is never retried', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return http.Response('denied', 403);
      });
      await expectLater(
        clientWith(minioConfig(), mock).getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
      expect(calls, 1);
    });

    test(
      'an unparseable stored endpoint maps to CloudStorageException',
      () async {
        final config = minioConfig().copyWith(endpoint: 'http://[bad');
        final mock = MockClient((_) async => http.Response('', 200));
        expect(
          () => clientWith(config, mock).getObject('k'),
          throwsA(isA<CloudStorageException>()),
        );
      },
    );

    test('garbage error bodies still map to CloudStorageException', () async {
      final mock = MockClient(
        (_) async => http.Response.bytes([0xC3, 0x28], 500),
      );
      expect(
        () => clientWith(minioConfig(), mock).getObject('k'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('unreadable list bodies map to CloudStorageException', () async {
      final mock = MockClient(
        (_) async => http.Response.bytes([0xC3, 0x28], 200),
      );
      expect(
        () => clientWith(minioConfig(), mock).listObjects(prefix: 'p/'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test(
      'malformed last-modified header falls back to the injected clock',
      () async {
        final mock = MockClient(
          (_) async => http.Response(
            '',
            200,
            headers: {'last-modified': 'not-a-date', 'content-length': '1'},
          ),
        );
        final info = await clientWith(minioConfig(), mock).headObject('k');
        expect(info!.lastModified, DateTime.utc(2026, 6, 9, 12));
      },
    );
  });

  group('region correction', () {
    test('adopts x-amz-bucket-region hint, replays on the corrected AWS host, '
        'and reports the correction', () async {
      final urls = <String>[];
      final mock = MockClient((request) async {
        urls.add(request.url.toString());
        if (urls.length == 1) {
          return http.Response(
            '',
            301,
            headers: {'x-amz-bucket-region': 'us-west-2'},
          );
        }
        expect(
          request.headers['authorization'],
          contains('/us-west-2/s3/aws4_request'),
        );
        return http.Response('', 200);
      });
      String? corrected;
      final client = S3ApiClient(
        awsConfig(), // configured region: eu-west-1
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
        onRegionCorrected: (region) => corrected = region,
      );

      await client.putObject('k.json', Uint8List.fromList([1]));

      expect(urls, hasLength(2));
      expect(
        urls[0],
        startsWith('https://dive-sync.s3.eu-west-1.amazonaws.com/'),
      );
      expect(
        urls[1],
        startsWith('https://dive-sync.s3.us-west-2.amazonaws.com/'),
      );
      expect(corrected, 'us-west-2');
    });

    test('adopts the Region element of an AuthorizationHeaderMalformed body '
        '(R2-style custom endpoint)', () async {
      var requests = 0;
      final mock = MockClient((request) async {
        requests++;
        if (requests == 1) {
          return http.Response(malformedAuthBody('auto'), 400);
        }
        expect(
          request.headers['authorization'],
          contains('/auto/s3/aws4_request'),
        );
        return http.Response('', 200);
      });
      String? corrected;
      final client = S3ApiClient(
        minioConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
        onRegionCorrected: (region) => corrected = region,
      );

      await client.putObject('k.json', Uint8List.fromList([1]));

      expect(requests, 2);
      expect(corrected, 'auto');
    });

    test('a failed replay throws and does not report a correction', () async {
      var requests = 0;
      final mock = MockClient((_) async {
        requests++;
        return http.Response(malformedAuthBody('auto'), 400);
      });
      String? corrected;
      final client = S3ApiClient(
        minioConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
        onRegionCorrected: (region) => corrected = region,
      );

      await expectLater(
        client.putObject('k.json', Uint8List.fromList([1])),
        throwsA(isA<CloudStorageException>()),
      );
      expect(requests, 2); // one correction replay, then give up
      expect(corrected, isNull);
    });

    test('a hint equal to the effective region is not replayed', () async {
      var requests = 0;
      final mock = MockClient((_) async {
        requests++;
        return http.Response(malformedAuthBody('eu-west-1'), 400);
      });
      final client = S3ApiClient(
        awsConfig(), // already eu-west-1
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
      );

      await expectLater(
        client.getObject('k.json'),
        throwsA(isA<CloudStorageException>()),
      );
      expect(requests, 1);
    });

    test('the corrected region sticks for later requests', () async {
      var requests = 0;
      final mock = MockClient((request) async {
        requests++;
        if (requests == 1) {
          return http.Response(
            '',
            301,
            headers: {'x-amz-bucket-region': 'us-west-2'},
          );
        }
        expect(
          request.headers['authorization'],
          contains('/us-west-2/s3/aws4_request'),
        );
        return http.Response('', 200);
      });
      final client = S3ApiClient(
        awsConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
      );

      await client.putObject('a.json', Uint8List.fromList([1]));
      await client.putObject('b.json', Uint8List.fromList([2]));
      expect(requests, 3); // 1 hinted failure + replay, then 1 clean send
    });

    test('a 5xx replay still falls through to the normal retry', () async {
      var requests = 0;
      final mock = MockClient((request) async {
        requests++;
        if (requests == 1) {
          return http.Response(
            '',
            301,
            headers: {'x-amz-bucket-region': 'us-west-2'},
          );
        }
        expect(
          request.headers['authorization'],
          contains('/us-west-2/s3/aws4_request'),
        );
        if (requests == 2) return http.Response('oops', 500);
        return http.Response('', 200);
      });
      String? corrected;
      final client = S3ApiClient(
        awsConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
        onRegionCorrected: (region) => corrected = region,
      );

      await client.putObject('k.json', Uint8List.fromList([1]));

      expect(requests, 3); // hinted 301, 5xx replay, successful retry
      expect(corrected, isNull); // the replay itself did not succeed
    });

    test('a wrong regional AWS endpoint moves to the corrected host', () async {
      final urls = <String>[];
      final mock = MockClient((request) async {
        urls.add(request.url.toString());
        if (urls.length == 1) {
          return http.Response(
            '',
            301,
            headers: {'x-amz-bucket-region': 'us-west-2'},
          );
        }
        expect(
          request.headers['authorization'],
          contains('/us-west-2/s3/aws4_request'),
        );
        return http.Response('', 200);
      });
      String? corrected;
      final config = S3Config(
        endpoint: 'https://s3.eu-west-1.amazonaws.com',
        region: 'eu-west-1',
        bucket: 'dive-sync',
        pathStyle: false,
        accessKeyId: 'ak',
        secretAccessKey: 'sk',
      );
      final client = S3ApiClient(
        config,
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
        onRegionCorrected: (region) => corrected = region,
      );

      await client.putObject('k.json', Uint8List.fromList([1]));

      expect(urls, hasLength(2));
      expect(
        urls[0],
        startsWith('https://dive-sync.s3.eu-west-1.amazonaws.com/'),
      );
      expect(
        urls[1],
        startsWith('https://dive-sync.s3.us-west-2.amazonaws.com/'),
      );
      expect(corrected, 'us-west-2');
    });

    test(
      'region correction preserves the dualstack variant of the host',
      () async {
        final urls = <String>[];
        final mock = MockClient((request) async {
          urls.add(request.url.toString());
          if (urls.length == 1) {
            return http.Response(
              '',
              301,
              headers: {'x-amz-bucket-region': 'us-west-2'},
            );
          }
          return http.Response('', 200);
        });
        final config = S3Config(
          endpoint: 'https://s3.dualstack.eu-west-1.amazonaws.com',
          region: 'eu-west-1',
          bucket: 'dive-sync',
          pathStyle: false,
          accessKeyId: 'ak',
          secretAccessKey: 'sk',
        );
        final client = S3ApiClient(
          config,
          httpClient: mock,
          now: () => DateTime.utc(2026, 6, 12),
          retryDelay: Duration.zero,
        );

        await client.putObject('k.json', Uint8List.fromList([1]));

        expect(urls, hasLength(2));
        expect(
          urls[1],
          startsWith('https://dive-sync.s3.dualstack.us-west-2.amazonaws.com/'),
          reason:
              'rebuilding the corrected host must keep dualstack, or the replay '
              'silently regresses IPv6/dualstack connectivity',
        );
      },
    );

    test('non-AWS custom endpoint hosts never get rewritten', () async {
      var requests = 0;
      final mock = MockClient((request) async {
        requests++;
        expect(request.url.host, 'nas.local');
        if (requests == 1) {
          return http.Response(malformedAuthBody('auto'), 400);
        }
        return http.Response('', 200);
      });
      final client = S3ApiClient(
        minioConfig(),
        httpClient: mock,
        now: () => DateTime.utc(2026, 6, 12),
        retryDelay: Duration.zero,
      );

      await client.putObject('k.json', Uint8List.fromList([1]));
      expect(requests, 2);
    });

    test('AuthorizationHeaderMalformed without a usable hint explains the '
        'region problem', () async {
      final mock = MockClient(
        (_) async => http.Response(
          '<?xml version="1.0" encoding="UTF-8"?>'
          '<Error><Code>AuthorizationHeaderMalformed</Code>'
          '<Message>the region is wrong</Message></Error>',
          400,
        ),
      );
      final client = clientWith(minioConfig(), mock);

      await expectLater(
        client.putObject('k.json', Uint8List.fromList([1])),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('signature region'),
          ),
        ),
      );
    });
  });

  group('presignGet', () {
    test('uses path-style addressing on a custom endpoint', () {
      final url = clientWith(
        minioConfig(),
        MockClient((_) async => http.Response('', 200)),
      ).presignGet('media/a b.mp4', expiresIn: const Duration(hours: 6));
      expect(url.scheme, 'http');
      expect(url.host, 'nas.local');
      expect(url.port, 9000);
      expect(url.path, '/dive-sync/media/a%20b.mp4');
      expect(url.queryParameters['X-Amz-Expires'], '21600');
      expect(
        url.queryParameters['X-Amz-Credential'],
        'ak/20260609/us-east-1/s3/aws4_request',
      );
      // Recomputed independently for these inputs.
      expect(
        url.queryParameters['X-Amz-Signature'],
        'fad506f1cbc00f2cd2c2c3df52a2e25661b474579bb37588d04dd35f906fd1b9',
      );
    });

    test('signs for the region the server corrected', () async {
      var requests = 0;
      final client = clientWith(
        awsConfig(),
        MockClient((request) async {
          requests++;
          if (requests == 1) {
            return http.Response(malformedAuthBody('eu-central-1'), 400);
          }
          return http.Response('', 200);
        }),
      );
      await client.headObject('media/probe');
      final url = client.presignGet(
        'media/a b.mp4',
        expiresIn: const Duration(hours: 6),
      );
      expect(url.host, 'dive-sync.s3.eu-central-1.amazonaws.com');
      expect(url.path, '/media/a%20b.mp4');
      expect(
        url.queryParameters['X-Amz-Signature'],
        '8235eca27d47e4135e58b8313f5479de088a15076687ecef83310c4f9cea375b',
      );
    });

    test('names the download when asked to', () {
      final client = clientWith(
        minioConfig(),
        MockClient((_) async => http.Response('', 200)),
      );
      Uri link({String? downloadName}) => client.presignGet(
        'media/abc.mp4',
        expiresIn: const Duration(hours: 6),
        downloadName: downloadName,
      );
      expect(
        link(
          downloadName: 'GOPR 0012.MP4',
        ).queryParameters['response-content-disposition'],
        'attachment; filename="GOPR 0012.MP4"; '
        "filename*=UTF-8''GOPR%200012.MP4",
      );
      expect(
        link().queryParameters,
        isNot(contains('response-content-disposition')),
      );
    });
  });
}
