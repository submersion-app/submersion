import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

final _archive = File(
  p.join('test', 'fixtures', 'lake_map', 'tiny.pmtiles'),
).readAsBytesSync();

LakeWater _water({String id = 'ch-tiny', Uint8List? bytes}) {
  final data = bytes ?? _archive;
  return LakeWater(
    id: id,
    name: 'Tiny',
    country: 'CH',
    sourceId: 'src',
    bbox: const LakeBbox(west: 9, south: 47, east: 9.4, north: 47.2),
    waterLevelM: 400,
    minZoom: 0,
    maxZoom: 2,
    asset: LakePackAsset(
      url: Uri.parse('https://example.org/v0/$id-r1.pmtiles'),
      size: data.length,
      sha256: sha256.convert(data).toString(),
    ),
  );
}

/// A manifest listing [water], with the source it credits.
LakePackManifest _manifestFor(LakeWater water) => LakePackManifest(
  schemaVersion: 0,
  release: 'v0',
  prototype: true,
  sources: [
    LakeSource(
      id: water.sourceId,
      name: 'Source',
      attribution: '© Source',
      license: 'OGD',
      url: Uri.parse('https://example.org/source'),
    ),
  ],
  waters: [water],
);

/// Another revision of the tiny lake, published at its own URL.
LakeWater _revision(Uint8List bytes) {
  final water = _water(bytes: bytes);
  return water.copyWith(
    asset: water.asset.copyWith(
      url: Uri.parse('https://example.org/v1/ch-tiny-r2.pmtiles'),
    ),
  );
}

/// The partial file of a download of [water] under [root].
File _partOf(Directory root, LakeWater water) => File(
  p.join(
    root.path,
    '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles.part',
  ),
);

/// Waits until [condition] holds: file work runs on the event loop, so a
/// download reaches its partial file after some real time, not microtasks.
Future<void> _until(Future<bool> Function() condition) async {
  for (var i = 0; i < 400; i++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition not met in time');
}

/// Serves [data] from the asset URL via a redirect, with range support.
class _Server {
  _Server(this.data);

  final Uint8List data;
  int requests = 0;
  int? failAfterBytes;

  /// Ends the next answer cleanly after this many bytes.
  int? endAfterBytes;

  /// The Range headers the storage host was asked for.
  final ranges = <String>[];

  Future<http.StreamedResponse> handle(http.BaseRequest req) async {
    requests++;
    if (req.url.host == 'example.org') {
      return http.StreamedResponse(
        const Stream.empty(),
        302,
        headers: {'location': 'https://storage.example.net/a?sig=1'},
      );
    }
    final range = req.headers['Range']!;
    ranges.add(range);
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
    final start = int.parse(m[1]!);
    final end = m[2]!.isEmpty ? data.length : int.parse(m[2]!) + 1;
    var body = data.sublist(start, end.clamp(0, data.length));
    // As a storage host answers: the range it sends and the file's size.
    final headers = {
      'content-range': 'bytes $start-${start + body.length - 1}/${data.length}',
    };
    final cleanEnd = endAfterBytes;
    if (cleanEnd != null) {
      endAfterBytes = null;
      return http.StreamedResponse(
        Stream.value(body.sublist(0, cleanEnd)),
        206,
        headers: headers,
      );
    }
    final fail = failAfterBytes;
    if (fail != null) {
      failAfterBytes = null;
      body = body.sublist(0, fail);
      return http.StreamedResponse(
        Stream.fromIterable([
          body,
        ]).followedBy(Stream.error(http.ClientException('cut'))),
        206,
        headers: headers,
      );
    }
    return http.StreamedResponse(Stream.value(body), 206, headers: headers);
  }
}

extension on Stream<List<int>> {
  Stream<List<int>> followedBy(Stream<List<int>> other) async* {
    yield* this;
    yield* other;
  }
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_tiles_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  group('LakeTileCache', () {
    test('keeps tiles per water revision', () async {
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      await cache.put(water, 1, 0, 1, Uint8List.fromList([1, 2, 3]));
      expect(await cache.get(water, 1, 0, 1), [1, 2, 3]);
      expect(await cache.get(water, 1, 1, 1), isNull);
      final newRelease = _water(bytes: Uint8List.fromList([9, 9]));
      expect(await cache.get(newRelease, 1, 0, 1), isNull);
    });

    test('removes one tile, written or still being written', () async {
      // A tile that would not decode must be fetched again, not served
      // from the cache for good.
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      await cache.put(water, 1, 0, 1, Uint8List.fromList([1, 2, 3]));
      await cache.put(water, 1, 1, 1, Uint8List.fromList([4, 5]));
      await cache.remove(water, 1, 0, 1);
      expect(await cache.get(water, 1, 0, 1), isNull);
      expect(await cache.get(water, 1, 1, 1), [4, 5]);
      expect(await cache.sizeBytes(), 2);
      final writing = cache.put(water, 2, 0, 0, Uint8List.fromList([7]));
      final removing = cache.remove(water, 2, 0, 0);
      expect(await cache.get(water, 2, 0, 0), isNull);
      await writing;
      await removing;
      expect(await cache.get(water, 2, 0, 0), isNull);
      expect(await cache.sizeBytes(), 2);
    });

    test('a tile being removed is hidden while its file is there', () async {
      // Its deletion waits behind earlier writes; read from the disk
      // meanwhile, the damaged tile failed another resolve.
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      await cache.put(water, 1, 0, 1, Uint8List.fromList([1, 2, 3]));
      final earlier = cache.put(water, 1, 1, 1, Uint8List(100000));
      final removing = cache.remove(water, 1, 0, 1);
      expect(await cache.get(water, 1, 0, 1), isNull);
      await earlier;
      await removing;
      expect(await cache.get(water, 1, 0, 1), isNull);
    });

    test('a newer write replaces a tile being removed', () async {
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      await cache.put(water, 1, 0, 1, Uint8List.fromList([1, 2, 3]));
      final removing = cache.remove(water, 1, 0, 1);
      final writing = cache.put(water, 1, 0, 1, Uint8List.fromList([9]));
      expect(await cache.get(water, 1, 0, 1), [9]);
      await removing;
      await writing;
      expect(await cache.get(water, 1, 0, 1), [9]); // now from the disk
      expect(await cache.sizeBytes(), 1);
      // A removal asked for after that write hides it again, though the
      // write lands first.
      final again = cache.put(water, 1, 0, 1, Uint8List.fromList([8]));
      final last = cache.remove(water, 1, 0, 1);
      await again;
      expect(await cache.get(water, 1, 0, 1), isNull);
      await last;
      expect(await cache.get(water, 1, 0, 1), isNull);
    });

    test('evicts the least recently used tiles beyond the budget', () async {
      final cache = LakeTileCache(
        Directory(p.join(temp.path, 'cache')),
        budgetBytes: 1000,
      );
      final water = _water();
      final tile = Uint8List(300);
      await cache.put(water, 0, 0, 0, tile);
      // File times have a resolution of a second on some file systems.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await cache.put(water, 1, 0, 0, tile);
      await cache.put(water, 1, 0, 1, tile);
      await cache.put(water, 1, 1, 0, tile); // 1200 bytes: over budget
      expect(await cache.sizeBytes(), lessThanOrEqualTo(900));
      expect(await cache.get(water, 0, 0, 0), isNull); // the oldest went
      expect(await cache.get(water, 1, 1, 0), isNotNull);
    });

    test('rewriting a tile does not count it twice', () async {
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      await cache.put(water, 0, 0, 0, Uint8List(100));
      await cache.put(water, 0, 0, 0, Uint8List(100));
      expect(await cache.sizeBytes(), 100);
    });

    test('clear removes everything', () async {
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      await cache.put(_water(), 0, 0, 0, Uint8List(10));
      await cache.clear();
      expect(await cache.sizeBytes(), 0);
    });

    test(
      'a failed clear reaches its caller and leaves the cache usable',
      () async {
        final cache = LakeTileCache(
          _UndeletableDirectory(Directory(p.join(temp.path, 'cache'))),
        );
        final water = _water();
        await cache.put(water, 0, 0, 0, Uint8List(10));
        await expectLater(cache.clear(), throwsA(isA<FileSystemException>()));
        await cache.put(water, 1, 0, 0, Uint8List.fromList([7]));
        expect(await cache.get(water, 1, 0, 0), [7]);
        expect(await cache.sizeBytes(), 11);
      },
    );

    test('a tile is served while its write is still queued', () async {
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      final water = _water();
      final written = cache.put(water, 0, 0, 0, Uint8List.fromList([5]));
      expect(await cache.get(water, 0, 0, 0), [5]);
      await written;
      expect(await cache.get(water, 0, 0, 0), [5]);
    });
  });

  group('LakeOfflineStore', () {
    test('downloads through the redirect and verifies', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final progress = <int>[];
      final file = await store.download(
        water,
        manifest: _manifestFor(water),
        onProgress: (r, _) => progress.add(r),
      );
      expect(await file.readAsBytes(), _archive);
      expect(progress.last, _archive.length);
      expect(await store.fileFor(water), isNotNull);
    });

    test('a copy damaged since its download is not used', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final server = _Server(_archive);
      final water = _water();
      final file = await LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      ).download(water, manifest: _manifestFor(water));
      // The same length, one byte changed, found by the next session.
      final damaged = await file.readAsBytes();
      damaged[damaged.length ~/ 2] ^= 0xff;
      await file.writeAsBytes(damaged);
      final next = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      expect(await next.fileFor(water), isNull);
      expect(await file.exists(), isFalse);
    });

    test('resumes a cut download', () async {
      final server = _Server(_archive)..failAfterBytes = 100;
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(isA<LakeDownloadException>()),
      );
      final file = await store.download(water, manifest: _manifestFor(water));
      expect(await file.readAsBytes(), _archive);
    });

    test('a second download of the same lake joins the first', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final both = await Future.wait([
        store.download(water, manifest: _manifestFor(water)),
        store.download(water, manifest: _manifestFor(water)),
      ]);
      expect(both[0].path, both[1].path);
      expect(await both[0].readAsBytes(), _archive);
      expect(server.requests, 2); // one redirect, one range: not twice
    });

    test('a file that does not match the manifest is rejected', () async {
      final server = _Server(
        Uint8List.fromList(List.filled(_archive.length, 1)),
      );
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      await expectLater(
        store.download(_water(), manifest: _manifestFor(_water())),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.checksumMismatch,
          ),
        ),
      );
      expect(await store.fileFor(_water()), isNull);
    });

    test('removing a lake leaves a lake with a longer id alone', () async {
      final root = Directory(p.join(temp.path, 'offline'))..createSync();
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final see = _water(id: 'ch-see');
      final ober = _water(id: 'ch-see-ober');
      await store.download(see, manifest: _manifestFor(see));
      await store.download(ober, manifest: _manifestFor(ober));
      await store.remove(see);
      expect(await store.fileFor(see), isNull);
      expect(await store.fileFor(ober), isNotNull);
      final left = await store.offlineManifest();
      expect(left!.waters, [ober]);
      expect(await store.copyOf('ch-see'), isNull);
      expect(await store.copyOf('ch-see-ober'), ober);
    });

    test('names the lakes with an archive here, finished or not', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final store = LakeOfflineStore(root);
      expect(await store.lakesHere(), isEmpty, reason: 'no folder yet');
      root.createSync();
      for (final name in [
        'ch-see-${'a' * 12}.pmtiles',
        'ch-see-ober-${'b' * 12}.pmtiles.part',
        'ch-listed-only-${'c' * 12}.json',
        'something else',
      ]) {
        File(p.join(root.path, name)).writeAsBytesSync([1]);
      }
      expect(await store.lakesHere(), {'ch-see', 'ch-see-ober'});
    });

    test('removing a lake stops its running download', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final body = StreamController<List<int>>();
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) async {
          if (req.url.host == 'example.org') {
            return http.StreamedResponse(
              const Stream.empty(),
              302,
              headers: {'location': 'https://storage.example.net/a?sig=1'},
            );
          }
          return http.StreamedResponse(body.stream, 206);
        }),
      );
      final water = _water();
      final download = store.download(water, manifest: _manifestFor(water));
      final removed = store.remove(water);
      body.add(_archive.sublist(0, 10)); // the first chunk sees the removal
      await removed;
      await expectLater(
        download,
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.cancelled,
          ),
        ),
      );
      expect(await root.list().toList(), isEmpty);
      await body.close();
    });

    test('every caller of a joined download gets the progress', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final first = <int>[];
      final second = <int>[];
      await Future.wait([
        store.download(
          water,
          manifest: _manifestFor(water),
          onProgress: (r, _) => first.add(r),
        ),
        store.download(
          water,
          manifest: _manifestFor(water),
          onProgress: (r, _) => second.add(r),
        ),
      ]);
      expect(first.last, _archive.length);
      expect(second.last, _archive.length);
    });

    test('one caller cancelling does not stop a joined download', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final both = await Future.wait([
        store.download(
          water,
          manifest: _manifestFor(water),
          cancelled: () => true,
        ),
        store.download(water, manifest: _manifestFor(water)),
      ]);
      expect(await both[1].readAsBytes(), _archive);
    });

    test('an answer that ends early keeps what arrived', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final server = _Server(_archive)..endAfterBytes = 100;
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.network,
          ),
        ),
      );
      final part = File(
        p.join(
          root.path,
          '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles.part',
        ),
      );
      expect(await part.length(), 100);
      final file = await store.download(water, manifest: _manifestFor(water));
      expect(await file.readAsBytes(), _archive);
      expect(server.ranges.last, 'bytes=100-');
    });

    test('a connection reset mid-download is a network failure', () async {
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            Stream<List<int>>.fromIterable([
              _archive.sublist(0, 50),
            ]).followedBy(Stream.error(const SocketException('reset'))),
            206,
          ),
        ),
      );
      final water = _water();
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.network,
          ),
        ),
      );
    });

    test('an answer longer than the lake is cut off, not written', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      var chunks = 0;
      Stream<List<int>> endless() async* {
        while (true) {
          chunks++;
          yield Uint8List(64 * 1024);
        }
      }

      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(endless(), 200),
        ),
      );
      final water = _water();
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.checksumMismatch,
          ),
        ),
      );
      expect(chunks, lessThanOrEqualTo(2));
      expect(await root.list().toList(), isEmpty);
    });

    test('a declared length past the lake is refused unread', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final water = _water();
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            Stream.value(Uint8List(16)),
            200,
            contentLength: water.asset.size * 100,
          ),
        ),
      );
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.checksumMismatch,
          ),
        ),
      );
      expect(await root.list().toList(), isEmpty);
    });

    test('a finished download leaves another revision running alone', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final server = _Server(_archive);
      final newer = _revision(Uint8List.fromList([..._archive, 0]));
      final newerBody = StreamController<List<int>>();
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) async {
          if (req.url == newer.asset.url) {
            return http.StreamedResponse(newerBody.stream, 206);
          }
          return server.handle(req);
        }),
      );
      final water = _water();
      final updating = store.download(newer, manifest: _manifestFor(newer));
      await _until(_partOf(root, newer).exists);
      await store.download(water, manifest: _manifestFor(water));
      newerBody.add([..._archive, 0]);
      await newerBody.close();
      final file = await updating;
      expect(await file.length(), _archive.length + 1);
    });

    test('downloaded lakes are found with no connection', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final server = _Server(_archive);
      final water = _water();
      await LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      ).download(water, manifest: _manifestFor(water));
      // A cold start with no network: only what is on disk.
      final offline = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => throw http.ClientException('offline'),
        ),
      );
      final manifest = (await offline.offlineManifest())!;
      expect(manifest.waters, [water]);
      expect(manifest.sourceById(water.sourceId)!.attribution, '© Source');
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: offline,
        remote: (url) => throw StateError('no network'),
      );
      expect(
        String.fromCharCodes(
          (await repo.tile(manifest.waters.single, 1, 1, 0))!,
        ),
        'tile 1/1/0',
      );
      await repo.close();
    });
  });

  test('copies of lakes the manifest no longer has are removed, a stopped '
      'download is measured', () async {
    final root = Directory(p.join(temp.path, 'offline'));
    await root.create(recursive: true);
    final store = LakeOfflineStore(root);
    final water = _water();
    final kept = File(
      p.join(root.path, '${water.id}-${water.asset.revision}.pmtiles'),
    );
    final dropped = File(p.join(root.path, 'ch-dropped-${'c' * 12}.pmtiles'));
    final droppedPart = File(
      p.join(root.path, 'ch-dropped-${'d' * 12}.pmtiles.part'),
    );
    for (final f in [kept, dropped, droppedPart]) {
      await f.writeAsBytes([1, 2, 3]);
    }
    expect(await store.partialBytes(water), 0);
    final part = File('${kept.path}.part');
    await part.writeAsBytes([1, 2]);
    expect(await store.partialBytes(water), 2);

    await store.removeUnknown({water.id});
    expect(await kept.exists(), isTrue);
    expect(await part.exists(), isTrue, reason: 'resume data of a known lake');
    expect(await dropped.exists(), isFalse);
    expect(await droppedPart.exists(), isFalse);
  });

  test('a closed file source does not reopen its file', () async {
    final file = File(p.join(temp.path, 'archive.pmtiles'));
    await file.writeAsBytes(_archive);
    final source = FileRangeSource(file);
    expect(await source.read(0, 7), 'PMTiles'.codeUnits);
    await source.close();
    // A read that comes after the close (one in flight on a dropped
    // reader) fails instead of leaving a handle nobody closes.
    await expectLater(source.read(0, 7), throwsA(isA<RangeReadException>()));
    // So the file can go, on Windows too.
    await file.delete();
  });

  group('LakeTileRepository', () {
    test('reads wait while a lake\'s files change, then read afresh', () async {
      final water = _water();
      final file = File(
        p.join(
          temp.path,
          'offline',
          '${water.id}-${water.asset.revision}.pmtiles',
        ),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_archive);
      final server = _Server(_archive);
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: LakeOfflineStore(Directory(p.join(temp.path, 'offline'))),
        remote: (url) => HttpRangeSource(
          url,
          client: MockClient.streaming((req, _) => server.handle(req)),
        ),
      );
      // The offline copy is open.
      await repo.tile(water, 1, 1, 0);
      expect(server.requests, 0);

      final release = Completer<void>();
      final removal = repo.whileClosed(water, () async {
        await release.future;
        await file.delete(); // no reader holds it
      });
      var read = false;
      final pending = repo.tile(water, 1, 0, 0).then((_) => read = true);
      await pumpEventQueue();
      expect(read, isFalse, reason: 'a read waits for the change');

      release.complete();
      await removal;
      await pending;
      // The copy is gone: the read went to the network.
      expect(server.requests, greaterThan(0));
      await repo.close();
    });

    test('a change runs even when a reader of another revision fails to '
        'open while the lake\'s readers close', () async {
      final current = _water();
      final next = _water(bytes: Uint8List.fromList([..._archive, 0]));
      // Another revision of the lake, published under its own file.
      final other = next.copyWith(
        asset: next.asset.copyWith(
          url: Uri.parse('https://example.org/v1/${next.id}-r2.pmtiles'),
        ),
      );
      final failOther = Completer<void>();
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) => url == other.asset.url
            ? _WaitingSource(failOther.future)
            : _MemorySource(
                _archive,
                // While this reader closes, the other one's opening fails
                // and drops its key.
                onClose: () async {
                  failOther.complete();
                  await pumpEventQueue();
                },
              ),
      );
      await repo.tile(current, 1, 1, 0); // the current revision is open
      final failing = repo
          .tile(other, 1, 1, 0)
          .then<Object?>((_) => null, onError: (Object e) => e);
      // Past the cache: its reader is opening, held by the source.
      await pumpEventQueue();
      var changed = false;
      await repo.whileClosed(current, () async => changed = true);
      expect(changed, isTrue);
      expect(await failing, isA<RangeReadException>());
      await repo.close();
    });

    test('reads over the network once, then from the cache', () async {
      final server = _Server(_archive);
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: LakeOfflineStore(Directory(p.join(temp.path, 'offline'))),
        remote: (url) => HttpRangeSource(
          url,
          client: MockClient.streaming((req, _) => server.handle(req)),
        ),
      );
      final water = _water();
      expect(
        String.fromCharCodes((await repo.tile(water, 2, 1, 3))!),
        'tile 2/1/3',
      );
      final requests = server.requests;
      expect(
        String.fromCharCodes((await repo.tile(water, 2, 1, 3))!),
        'tile 2/1/3',
      );
      expect(server.requests, requests);
      expect(await repo.tile(water, 3, 0, 0), isNull);
      await repo.cache.sizeBytes(); // queued cache writes done
      await repo.close();
    });

    test(
      'a tile the archive does not have is remembered, offline too',
      () async {
        final cache = Directory(p.join(temp.path, 'cache'));
        final server = _Server(_archive);
        LakeTileRepository open(
          Future<http.StreamedResponse> Function(http.BaseRequest) handle,
        ) => LakeTileRepository(
          cache: LakeTileCache(cache),
          remote: (url) => HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => handle(req)),
          ),
        );
        final water = _water();
        final online = open(server.handle);
        expect(await online.tile(water, 2, 1, 3), isNotNull);
        expect(await online.tile(water, 3, 0, 0), isNull);
        await online.cache.sizeBytes(); // queued cache writes done
        await online.close();
        // The next session, without the network: the tile it has and the
        // tile the archive lacks both answer from the cache.
        final offline = open(
          (req) async => throw http.ClientException('offline'),
        );
        expect(
          String.fromCharCodes((await offline.tile(water, 2, 1, 3))!),
          'tile 2/1/3',
        );
        expect(await offline.tile(water, 3, 0, 0), isNull);
        await offline.close();
      },
    );

    test('an offline copy is read without the network', () async {
      final offline = LakeOfflineStore(Directory(p.join(temp.path, 'offline')));
      final water = _water();
      final file = File(
        p.join(
          temp.path,
          'offline',
          '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles',
        ),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_archive);
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: offline,
        remote: (url) => throw StateError('no network'),
      );
      expect(
        String.fromCharCodes((await repo.tile(water, 1, 1, 0))!),
        'tile 1/1/0',
      );
      // Local tiles are not copied into the cache.
      final cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
      expect(await cache.get(water, 1, 1, 0), isNull);
      await repo.close();
    });

    test('tiles name the revision of the archive they came from', () async {
      final water = _water();
      // An offline copy of this revision, kept while a newer one is out.
      final file = File(
        p.join(
          temp.path,
          'offline',
          '${water.id}-${water.asset.revision}.pmtiles',
        ),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_archive);
      final newer = water.copyWith(
        asset: water.asset.copyWith(
          sha256: sha256.convert([1, 2, 3]).toString(),
        ),
      );
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: LakeOfflineStore(Directory(p.join(temp.path, 'offline'))),
        remote: (url) => throw StateError('no network'),
      );
      final current = await repo.tileWithRevision(water, 1, 1, 0);
      expect(current.revision, water.asset.revision);
      // The newer revision is still served from the older copy, and says so.
      final outdated = await repo.tileWithRevision(newer, 1, 1, 0);
      expect(String.fromCharCodes(outdated.bytes!), 'tile 1/1/0');
      expect(outdated.revision, water.asset.revision);
      expect(outdated.revision, isNot(newer.asset.revision));
      await repo.close();
    });

    test('a new revision of a lake is not read from the old archive', () async {
      final oldBytes = _archive;
      final server = _Server(oldBytes);
      final opened = <Uri>[];
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) {
          opened.add(url);
          return HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => server.handle(req)),
          );
        },
      );
      final water = _water();
      await repo.tile(water, 0, 0, 0);
      final next = water.copyWith(
        asset: water.asset.copyWith(
          url: Uri.parse('https://example.org/v1/ch-tiny-r2.pmtiles'),
          sha256: sha256.convert([1, 2, 3]).toString(),
        ),
      );
      await repo.tile(next, 1, 0, 0);
      expect(opened, hasLength(2));
      await repo.cache.sizeBytes(); // queued cache writes done
      await repo.close();
    });

    test('a failed open closes its source and is tried again', () async {
      final closed = <int>[];
      var attempts = 0;
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) {
          final n = attempts++;
          return _FailingSource(onClose: () => closed.add(n));
        },
      );
      final water = _water();
      await expectLater(
        repo.tile(water, 0, 0, 0),
        throwsA(isA<RangeReadException>()),
      );
      await expectLater(
        repo.tile(water, 0, 0, 0),
        throwsA(isA<RangeReadException>()),
      );
      expect(attempts, 2);
      expect(closed, [0, 1]);
    });

    test('removing an offline lake drops its reader first', () async {
      final server = _Server(_archive);
      final offline = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      await offline.download(water, manifest: _manifestFor(water));
      var remoteOpens = 0;
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: offline,
        remote: (url) {
          remoteOpens++;
          return HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => server.handle(req)),
          );
        },
      );
      await repo.tile(water, 1, 1, 0); // from the offline copy
      expect(remoteOpens, 0);
      await repo.removeOffline(water);
      expect(await offline.fileFor(water), isNull);
      await repo.tile(water, 1, 0, 0); // the next read goes to the network
      expect(remoteOpens, 1);
      await repo.cache.sizeBytes(); // queued cache writes done
      await repo.close();
    });

    test('a read during a removal does not reopen the archive', () async {
      final root = Directory(p.join(temp.path, 'offline'));
      final server = _Server(_archive);
      final newer = _revision(Uint8List.fromList([..._archive, 0]));
      final newerBody = StreamController<List<int>>();
      final offline = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) async {
          if (req.url == newer.asset.url) {
            return http.StreamedResponse(newerBody.stream, 206);
          }
          return server.handle(req);
        }),
      );
      final water = _water();
      await offline.download(water, manifest: _manifestFor(water));
      var remoteOpens = 0;
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: offline,
        remote: (url) {
          remoteOpens++;
          return HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => server.handle(req)),
          );
        },
      );
      await repo.tile(water, 1, 1, 0); // from the offline copy
      // An update of the lake is downloading, so the removal waits for it.
      final updating = offline.download(newer, manifest: _manifestFor(newer));
      await _until(_partOf(root, newer).exists);
      final removing = repo.removeOffline(water);
      await repo.tile(water, 1, 0, 0); // while the removal waits
      expect(remoteOpens, 1);
      newerBody.add([1]); // the update sees the removal and stops
      await removing;
      await expectLater(updating, throwsA(isA<LakeDownloadException>()));
      expect(await root.list().toList(), isEmpty);
      await newerBody.close();
      await repo.cache.sizeBytes(); // queued cache writes done
      await repo.close();
    });

    test('reading another revision keeps the first one open', () async {
      final server = _Server(_archive);
      final opened = <Uri>[];
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) {
          opened.add(url);
          return HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => server.handle(req)),
          );
        },
      );
      final water = _water();
      final newer = _revision(Uint8List.fromList([..._archive, 0]));
      await repo.tile(water, 0, 0, 0);
      await repo.tile(newer, 0, 0, 0);
      await repo.tile(water, 1, 1, 0); // not cached: read from its archive
      expect(opened, [water.asset.url, newer.asset.url]);
      await repo.cache.sizeBytes(); // queued cache writes done
      await repo.close();
    });
  });

  group('FileRangeSource', () {
    test('a missing file fails as a range read error', () async {
      final source = FileRangeSource(File(p.join(temp.path, 'gone.pmtiles')));
      await expectLater(
        source.read(0, 1),
        throwsA(
          isA<RangeReadException>().having(
            (e) => e.transient,
            'transient',
            isFalse,
          ),
        ),
      );
      await source.close();
    });

    test(
      'a read after close fails instead of opening the file again',
      () async {
        final file = File(p.join(temp.path, 'a.pmtiles'))
          ..writeAsBytesSync([1, 2, 3]);
        final source = FileRangeSource(file);
        expect(await source.read(1, 2), [2, 3]);
        await source.close();
        await expectLater(
          source.read(0, 1),
          throwsA(
            isA<RangeReadException>().having(
              (e) => e.transient,
              'transient',
              isTrue,
            ),
          ),
        );
      },
    );
  });

  // Kept from the terrain core branch's review of the offline store.
  group('LakeOfflineStore races', () {
    test('a clear that fails leaves the cache usable', () async {
      final root = Directory(p.join(temp.path, 'cache'));
      final cache = LakeTileCache(root);
      final water = _water();
      await cache.put(water, 0, 0, 0, Uint8List(10));
      // A folder whose files cannot be removed: clear fails half way.
      final locked = p.join(
        root.path,
        water.id,
        water.asset.sha256.substring(0, 12),
        '0',
        '0',
      );
      Process.runSync('chmod', ['500', locked]);
      addTearDown(() => Process.runSync('chmod', ['700', locked]));
      final failed = await cache.clear().then(
        (_) => false,
        onError: (Object _) => true,
      );
      Process.runSync('chmod', ['700', locked]);
      // Running as root ignores the permission: nothing failed to show.
      if (!failed) return;
      await cache.put(water, 1, 0, 0, Uint8List.fromList([7]));
      expect(await cache.get(water, 1, 0, 0), [7]);
      expect(await cache.sizeBytes(), greaterThan(0));
    }, skip: Platform.isWindows ? 'needs POSIX file permissions' : false);
  });

  group('LakeOfflineStore', () {
    test('downloads through the redirect and verifies', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final progress = <int>[];
      final file = await store.download(
        water,
        manifest: _manifestFor(water),
        onProgress: (r, _) => progress.add(r),
      );
      expect(await file.readAsBytes(), _archive);
      expect(progress.last, _archive.length);
      expect(await store.fileFor(water), isNotNull);
    });

    test('an answer that ends early keeps its part and resumes', () async {
      final server = _Server(_archive)..endAfterBytes = 100;
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.network,
          ),
        ),
      );
      final file = await store.download(water, manifest: _manifestFor(water));
      expect(await file.readAsBytes(), _archive);
      expect(server.ranges.last, 'bytes=100-'); // resumed, not restarted
    });

    test('a caller joining while the others cancel still downloads', () async {
      // It joins after the last caller cancelled but before the download
      // has stopped: failing it with "cancelled" reported a cancel it
      // never asked for.
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      Future<File>? late;
      final quitter = store.download(
        water,
        manifest: _manifestFor(water),
        cancelled: () {
          // Runs right after the abort is decided, before it lands.
          scheduleMicrotask(
            () => late ??= store.download(water, manifest: _manifestFor(water)),
          );
          return true;
        },
      );
      await expectLater(quitter, throwsA(isA<LakeDownloadException>()));
      expect(await (await late!).readAsBytes(), _archive);
    });

    test('a download asked for during a removal starts afresh', () async {
      // Joined to the download being removed, it failed as cancelled
      // although the diver had just asked for the lake again.
      final root = Directory(p.join(temp.path, 'offline'));
      final first = StreamController<List<int>>();
      var requests = 0;
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) async {
          requests++;
          if (requests == 1) return http.StreamedResponse(first.stream, 206);
          return http.StreamedResponse(Stream.value(_archive), 206);
        }),
      );
      final water = _water();
      final removed = store.download(water, manifest: _manifestFor(water));
      final removing = store.remove(water);
      final again = store.download(water, manifest: _manifestFor(water));
      first.add(_archive.sublist(0, 10)); // the first chunk sees the removal
      await expectLater(
        removed,
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.cancelled,
          ),
        ),
      );
      await removing;
      final file = await again;
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), _archive.length);
      await first.close();
    });

    test('a lake removed after its last chunk is not handed out', () async {
      // Removal is seen between chunks only: a download already hashing
      // its last bytes finished and gave its callers a file that the
      // removal deleted a moment later.
      final root = Directory(p.join(temp.path, 'offline'));
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(Stream.value(_archive), 206),
        ),
      );
      final water = _water();
      Future<void>? removing;
      final download = store.download(
        water,
        manifest: _manifestFor(water),
        onProgress: (received, total) {
          if (received == total) removing = store.remove(water);
        },
      );
      await expectLater(
        download,
        throwsA(
          isA<LakeDownloadException>().having(
            (e) => e.reason,
            'reason',
            LakeDownloadFailure.cancelled,
          ),
        ),
      );
      await removing;
      expect(root.listSync(), isEmpty);
    });

    test('the download stops once every joined caller cancels', () async {
      final server = _Server(_archive);
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      final cancelled = throwsA(
        isA<LakeDownloadException>().having(
          (e) => e.reason,
          'reason',
          LakeDownloadFailure.cancelled,
        ),
      );
      final a = store.download(
        water,
        manifest: _manifestFor(water),
        cancelled: () => true,
      );
      final b = store.download(
        water,
        manifest: _manifestFor(water),
        cancelled: () => true,
      );
      await expectLater(a, cancelled);
      await expectLater(b, cancelled);
      expect(await store.fileFor(water), isNull);
    });
  });
}

/// A cache root whose deletion fails, like one with a file held open.
class _UndeletableDirectory implements Directory {
  _UndeletableDirectory(this._inner);

  final Directory _inner;

  @override
  String get path => _inner.path;

  @override
  Future<bool> exists() => _inner.exists();

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => _inner.list(recursive: recursive, followLinks: followLinks);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async =>
      throw FileSystemException('busy', path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSource implements RangeSource {
  _FailingSource({required this.onClose});

  final void Function() onClose;

  @override
  Future<Uint8List> read(int offset, int length) async =>
      throw const RangeReadException('offline');

  @override
  Future<void> close() async => onClose();
}

/// An archive held in memory; [onClose] runs when the reader closes it.
class _MemorySource implements RangeSource {
  _MemorySource(this.bytes, {required this.onClose});

  final Uint8List bytes;
  final Future<void> Function() onClose;

  @override
  Future<Uint8List> read(int offset, int length) async => Uint8List.sublistView(
    bytes,
    offset,
    (offset + length).clamp(0, bytes.length),
  );

  @override
  Future<void> close() => onClose();
}

/// A source whose reads fail once [fail] completes, so its reader's opening
/// fails at a chosen moment.
class _WaitingSource implements RangeSource {
  _WaitingSource(this.fail);

  final Future<void> fail;

  @override
  Future<Uint8List> read(int offset, int length) async {
    await fail;
    throw const RangeReadException('offline');
  }

  @override
  Future<void> close() async {}
}
