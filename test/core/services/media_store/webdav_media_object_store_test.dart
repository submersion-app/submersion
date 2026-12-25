import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/cloud_storage/webdav/chunked_upload.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_errors.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/webdav_media_object_store.dart';

import '../../../helpers/fake_webdav_server.dart';

void main() {
  late FakeWebDavServer server;
  late WebDavMediaObjectStore store;
  late Directory tmp;

  WebDavMediaObjectStore build({String serverUrl = 'https://dav.test/dav'}) =>
      WebDavMediaObjectStore(
        client: WebDavClient(
          WebDavConfig(
            serverUrl: serverUrl,
            username: 'alice',
            password: 'secret',
            folder: kDefaultWebDavMediaFolder,
          ),
          httpClient: server.client,
          backoff: (_) => Duration.zero,
        ),
      );

  setUp(() async {
    server = FakeWebDavServer();
    store = build();
    tmp = await Directory.systemTemp.createTemp('webdav_media_test');
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<File> fileWith(List<int> bytes) async {
    final f = File(p.join(tmp.path, 'src_${bytes.length}'));
    await f.writeAsBytes(bytes);
    return f;
  }

  test(
    'putFile creates nested collections and head reports the object',
    () async {
      await store.putFile(
        'smv1/objects/ab/abcd.jpg',
        await fileWith([1, 2, 3]),
        contentType: 'image/jpeg',
      );
      expect(server.files['/dav/Submersion Media/smv1/objects/ab/abcd.jpg'], [
        1,
        2,
        3,
      ]);
      final info = await store.head('smv1/objects/ab/abcd.jpg');
      expect(info!.key, 'smv1/objects/ab/abcd.jpg');
      expect(info.sizeBytes, 3);
      expect(await store.head('smv1/objects/ab/none.jpg'), isNull);
    },
  );

  test('putFile reaches a fresh shard on a server that answers 405 for a '
      'missing parent (#6078)', () async {
    // A UGREEN NAS: the media folder exists, nothing under it does, and a
    // MKCOL or PUT whose parent is missing answers 405, not 409.
    server
      ..seedCollection('/dav/Submersion Media')
      ..missingParentStatus = 405;
    await store.putFile(
      'smv1/objects/ba/bacd.jpg',
      await fileWith([4, 5]),
      contentType: 'image/jpeg',
    );
    expect(server.files['/dav/Submersion Media/smv1/objects/ba/bacd.jpg'], [
      4,
      5,
    ]);
    final put = server.captured.lastWhere((r) => r.method == 'PUT');
    expect(
      put.url.path,
      '/dav/Submersion%20Media/smv1/objects/ba/bacd.jpg',
      reason: 'the folder name is percent-encoded once',
    );
  });

  test('getBytes hands an object back in memory, and a missing one is '
      'notFound', () async {
    await store.putFile(
      'smv1/objects/ab/m.jpg',
      await fileWith([7, 8, 9]),
      contentType: 'image/jpeg',
    );

    expect(await store.getBytes('smv1/objects/ab/m.jpg'), [7, 8, 9]);
    await expectLater(
      store.getBytes('smv1/objects/zz/none.jpg'),
      throwsA(
        isA<MediaStoreException>().having(
          (e) => e.kind,
          'kind',
          MediaStoreErrorKind.notFound,
        ),
      ),
    );
  });

  test('getFile of a missing key is notFound', () async {
    await expectLater(
      store.getFile('smv1/objects/zz/none.jpg', File(p.join(tmp.path, 'out'))),
      throwsA(
        isA<MediaStoreException>().having(
          (e) => e.kind,
          'kind',
          MediaStoreErrorKind.notFound,
        ),
      ),
    );
  });

  test(
    'list filters by name prefix in a directory and recurses for a slash prefix',
    () async {
      server
        ..seedFile('/dav/Submersion Media/smv1/objects/ab/abcd.jpg', [1])
        ..seedFile('/dav/Submersion Media/smv1/objects/ab/abcd.png', [2])
        ..seedFile('/dav/Submersion Media/smv1/objects/ab/abzz.jpg', [3])
        ..seedFile('/dav/Submersion Media/smv1/thumbs/ab/abcd.jpg', [4]);
      final variants = await store
          .list('smv1/objects/ab/abcd.')
          .map((o) => o.key)
          .toList();
      expect(
        variants,
        unorderedEquals([
          'smv1/objects/ab/abcd.jpg',
          'smv1/objects/ab/abcd.png',
        ]),
      );
      final all = await store.list('smv1/').map((o) => o.key).toList();
      expect(all, hasLength(4));
    },
  );

  test('list under a directory that does not exist yields nothing', () async {
    expect(await store.list('smv1/objects/cd/cdef.').toList(), isEmpty);
  });

  test('delete is idempotent', () async {
    await store.delete('smv1/objects/ab/none.jpg');
  });

  test('errors map to media kinds', () {
    expect(
      mediaStoreKindFor(WebDavErrorCode.unauthorized),
      MediaStoreErrorKind.auth,
    );
    expect(
      mediaStoreKindFor(WebDavErrorCode.untrustedCertificate),
      MediaStoreErrorKind.auth,
    );
    expect(
      mediaStoreKindFor(WebDavErrorCode.notFound),
      MediaStoreErrorKind.notFound,
    );
    expect(
      mediaStoreKindFor(WebDavErrorCode.unreachable),
      MediaStoreErrorKind.transient,
    );
    expect(
      mediaStoreKindFor(WebDavErrorCode.server),
      MediaStoreErrorKind.transient,
    );
    expect(
      mediaStoreKindFor(WebDavErrorCode.tooLarge),
      MediaStoreErrorKind.fatal,
    );
  });

  test(
    'a large upload to a per-user files address is chunked and reports resume state',
    () async {
      server = FakeWebDavServer(
        seedCollections: const [
          '/remote.php/dav/files/alice',
          '/remote.php/dav/uploads/alice',
        ],
      );
      store = build(serverUrl: 'https://dav.test/remote.php/dav/files/alice');
      final big = await fileWith(Uint8List(ChunkedUpload.chunkBytes + 1));
      String? state;
      await store.putFile(
        'smv1/objects/ab/big.mp4',
        big,
        contentType: 'video/mp4',
        onResumeStateChanged: (s) => state = s,
      );
      expect(state, isNotNull);
      expect(
        server
            .files['/remote.php/dav/files/alice/Submersion Media/smv1/objects/ab/big.mp4']!
            .length,
        ChunkedUpload.chunkBytes + 1,
      );
      expect(
        await store.reapStaleUploadSessions(olderThan: DateTime.utc(2030)),
        0,
      );
    },
  );

  test('abandoning a chunked upload removes its upload directory', () async {
    const dir = '/remote.php/dav/uploads/alice/submersion-t1';
    server = FakeWebDavServer(
      seedCollections: const [
        '/remote.php/dav/files/alice',
        '/remote.php/dav/uploads/alice',
        dir,
      ],
    );
    store = build(serverUrl: 'https://dav.test/remote.php/dav/files/alice');
    const state = ChunkedUploadState(
      transferId: 'submersion-t1',
      chunkSize: ChunkedUpload.chunkBytes,
      total: ChunkedUpload.chunkBytes + 1,
      dest: 'https://dav.test/remote.php/dav/files/alice/x.mp4',
    );
    await store.abandonResume('k', state.toJsonString());
    expect(server.collections, isNot(contains(dir)));
  });

  test('stores without chunked uploads have no sessions to reap', () async {
    expect(
      await store.reapStaleUploadSessions(olderThan: DateTime.utc(2030)),
      0,
    );
    await store.abandonResume('k', 'garbage');
  });

  test(
    'putFile into a new shard creates the folder first and sends the body once',
    () async {
      await store.putFile(
        'smv1/objects/cd/cdef.jpg',
        await fileWith([7, 7]),
        contentType: 'image/jpeg',
      );
      expect(server.count('PUT'), 1);
      expect(server.files['/dav/Submersion Media/smv1/objects/cd/cdef.jpg'], [
        7,
        7,
      ]);
    },
  );

  test(
    'a server that echoes paths in another case does not loop the walk',
    () async {
      server
        ..seedFile('/dav/Submersion Media/smv1/objects/ab/abcd.jpg', [1])
        ..hrefPath = ((p) =>
            p.replaceFirst('/dav/Submersion Media', '/dav/SUBMERSION MEDIA'))
        ..maxRequests = 100;
      final keys = await store
          .list('smv1/')
          .map((o) => o.key)
          .toList()
          .timeout(const Duration(seconds: 5));
      expect(keys, ['smv1/objects/ab/abcd.jpg']);
    },
  );

  group('readRange', () {
    const key = 'smv1/objects/ab/abc.mp4';
    Future<void> putVideo() async {
      final src = File(p.join(tmp.path, 'v.mp4'))
        ..writeAsBytesSync(List<int>.generate(100, (i) => i));
      await store.putFile(key, src, contentType: 'video/mp4');
    }

    test('sends the Range header and returns the 206 body', () async {
      await putVideo();
      server.honorsRange = true;
      final bytes = await store.readRange(key, start: 10, endInclusive: 19);
      expect(bytes, List<int>.generate(10, (i) => 10 + i));
      expect(
        server.captured.last.headers['range'] ??
            server.captured.last.headers['Range'],
        'bytes=10-19',
      );
    });

    test('slices a 200 answer to the requested range', () async {
      await putVideo();
      final bytes = await store.readRange(key, start: 95, endInclusive: 120);
      expect(bytes, [95, 96, 97, 98, 99]);
    });

    test('readHonouredRange tells a whole answer from a range', () async {
      await putVideo();
      await expectLater(
        store.readHonouredRange(key, start: 10, endInclusive: 19),
        throwsA(isA<RangeIgnored>()),
      );
      server.honorsRange = true;
      expect(
        await store.readHonouredRange(key, start: 10, endInclusive: 19),
        List<int>.generate(10, (i) => 10 + i),
      );
    });

    test('readWhole gives the object as it comes', () async {
      await putVideo();
      final chunks = await store.readWhole(key).toList();
      expect(chunks.expand((c) => c), List<int>.generate(100, (i) => i));
      await expectLater(
        store.readWhole('smv1/objects/zz/none.mp4').toList(),
        throwsA(isA<MediaStoreException>()),
      );
    });

    test('missing key throws notFound', () async {
      await expectLater(
        store.readRange('smv1/objects/zz/none.mp4', start: 0, endInclusive: 9),
        throwsA(
          isA<MediaStoreException>().having(
            (e) => e.kind,
            'kind',
            MediaStoreErrorKind.notFound,
          ),
        ),
      );
    });
  });

  test(
    'readRange stops reading a whole-file answer once it has the range',
    () async {
      // A server that ignores Range sends the whole video for every piece;
      // only the bytes up to the range's end may be read.
      var served = 0;
      Stream<List<int>> body() async* {
        for (var i = 0; i < 100; i++) {
          served++;
          yield List<int>.filled(10, i);
        }
      }

      final streamingStore = WebDavMediaObjectStore(
        client: WebDavClient(
          WebDavConfig(
            serverUrl: 'https://dav.test/dav',
            username: 'alice',
            password: 'secret',
            folder: kDefaultWebDavMediaFolder,
          ),
          httpClient: MockClient.streaming(
            (request, _) async => http.StreamedResponse(body(), 200),
          ),
          backoff: (_) => Duration.zero,
        ),
      );
      final bytes = await streamingStore.readRange(
        'smv1/objects/ab/abc.mp4',
        start: 12,
        endInclusive: 24,
      );
      expect(bytes, [1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2]);
      expect(served, lessThan(10));
    },
  );

  test('readRange cuts a 206 that runs past the range', () async {
    final overServing = WebDavMediaObjectStore(
      client: WebDavClient(
        WebDavConfig(
          serverUrl: 'https://dav.test/dav',
          username: 'alice',
          password: 'secret',
          folder: kDefaultWebDavMediaFolder,
        ),
        httpClient: MockClient(
          (request) async => http.Response.bytes(
            List<int>.generate(50, (i) => 10 + i),
            206,
            headers: {'content-range': 'bytes 10-59/100'},
          ),
        ),
        backoff: (_) => Duration.zero,
      ),
    );
    final bytes = await overServing.readRange(
      'smv1/objects/ab/abc.mp4',
      start: 10,
      endInclusive: 19,
    );
    expect(bytes, List<int>.generate(10, (i) => 10 + i));
  });
}
