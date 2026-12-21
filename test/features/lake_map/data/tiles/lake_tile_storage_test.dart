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

/// Serves [data] from the asset URL via a redirect, with range support.
class _Server {
  _Server(this.data);

  final Uint8List data;
  int requests = 0;
  int? failAfterBytes;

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
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
    final start = int.parse(m[1]!);
    final end = m[2]!.isEmpty ? data.length : int.parse(m[2]!) + 1;
    var body = data.sublist(start, end.clamp(0, data.length));
    final fail = failAfterBytes;
    if (fail != null) {
      failAfterBytes = null;
      body = body.sublist(0, fail);
      return http.StreamedResponse(
        Stream.fromIterable([
          body,
        ]).followedBy(Stream.error(http.ClientException('cut'))),
        206,
      );
    }
    return http.StreamedResponse(Stream.value(body), 206);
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
        onProgress: (r, _) => progress.add(r),
      );
      expect(await file.readAsBytes(), _archive);
      expect(progress.last, _archive.length);
      expect(await store.fileFor(water), isNotNull);
    });

    test('a folder that cannot be listed fails neither a finished download, '
        'a removal nor the look for an older copy', () async {
      if (Platform.isWindows) {
        markTestSkipped('no POSIX permissions on Windows');
        return;
      }
      final root = Directory(p.join(temp.path, 'offline'));
      await root.create(recursive: true);
      // Files can still be written and renamed in it, but not listed.
      await Process.run('chmod', ['300', root.path]);
      try {
        try {
          await root.list().toList();
          markTestSkipped('permissions not enforced for this user');
          return;
        } on FileSystemException {
          // As intended: the cleanups cannot list the folder.
        }
        final server = _Server(_archive);
        final store = LakeOfflineStore(
          root,
          client: MockClient.streaming((req, _) => server.handle(req)),
        );
        final water = _water();
        // No current copy, and the older ones cannot be looked for: none.
        expect(await store.anyFileFor(water), isNull);
        final file = await store.download(water);
        expect(await file.readAsBytes(), _archive);
        await store.remove(water);
        await store.removeOlderRevisions(water);
      } finally {
        await Process.run('chmod', ['755', root.path]);
      }
    });

    test('resumes a cut download', () async {
      final server = _Server(_archive)..failAfterBytes = 100;
      final store = LakeOfflineStore(
        Directory(p.join(temp.path, 'offline')),
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      final water = _water();
      await expectLater(
        store.download(water),
        throwsA(isA<LakeDownloadException>()),
      );
      final file = await store.download(water);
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
        store.download(water),
        store.download(water),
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
        store.download(_water()),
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
      await store.download(_water(id: 'ch-see'));
      await store.download(_water(id: 'ch-see-ober'));
      await store.remove(_water(id: 'ch-see'));
      expect(await store.fileFor(_water(id: 'ch-see')), isNull);
      expect(await store.fileFor(_water(id: 'ch-see-ober')), isNotNull);
    });

    test('older revisions go once they can, the current one stays', () async {
      final root = Directory(p.join(temp.path, 'offline'))..createSync();
      final water = _water();
      final current = File(
        p.join(
          root.path,
          '${water.id}-${LakeTileRepository.revisionOf(water)}.pmtiles',
        ),
      )..writeAsBytesSync(_archive);
      final older = File(p.join(root.path, '${water.id}-${'b' * 12}.pmtiles'))
        ..writeAsBytesSync([1]);
      await LakeOfflineStore(root).removeOlderRevisions(water);
      expect(current.existsSync(), isTrue);
      expect(older.existsSync(), isFalse);
    });

    test('copies of waters no longer in the manifest are removed', () async {
      final root = Directory(p.join(temp.path, 'offline'))..createSync();
      File kept(String name) =>
          File(p.join(root.path, name))..writeAsBytesSync([1]);
      final listed = kept('ch-see-${'a' * 12}.pmtiles');
      final renamed = kept('ch-sea-${'a' * 12}.pmtiles');
      final partial = kept('ch-gone-${'b' * 12}.pmtiles.part');
      final other = kept('notes.txt');
      Directory(p.join(root.path, 'pack')).createSync();
      await LakeOfflineStore(root).removeOrphans({'ch-see'});
      expect(listed.existsSync(), isTrue);
      expect(renamed.existsSync(), isFalse);
      expect(partial.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
      expect(Directory(p.join(root.path, 'pack')).existsSync(), isTrue);
    });
  });

  group('LakeTileRepository', () {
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
      // The write runs in the background; wait for it.
      await repo.cache.sizeBytes();
      expect(
        String.fromCharCodes((await repo.tile(water, 2, 1, 3))!),
        'tile 2/1/3',
      );
      expect(server.requests, requests);
      expect(await repo.tile(water, 3, 0, 0), isNull);
      await repo.close();
    });

    test('a network read does not wait for the cache write', () async {
      final server = _Server(_archive);
      final repo = LakeTileRepository(
        cache: _StuckCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) => HttpRangeSource(
          url,
          client: MockClient.streaming((req, _) => server.handle(req)),
        ),
      );
      final bytes = await repo
          .tile(_water(), 2, 1, 3)
          .timeout(const Duration(seconds: 5));
      expect(String.fromCharCodes(bytes!), 'tile 2/1/3');
      await repo.close();
    });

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

    test('an older offline copy answers with its own revision', () async {
      final water = _water();
      // The manifest moved on to a revision this device has not downloaded.
      final next = water.copyWith(
        asset: water.asset.copyWith(
          sha256: sha256.convert([1, 2, 3]).toString(),
        ),
      );
      final oldRevision = LakeTileRepository.revisionOf(water);
      final file = File(
        p.join(temp.path, 'offline', '${water.id}-$oldRevision.pmtiles'),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_archive);
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        offline: LakeOfflineStore(Directory(p.join(temp.path, 'offline'))),
        remote: (url) => throw StateError('no network'),
      );
      final read = await repo.tileWithRevision(next, 1, 1, 0);
      expect(String.fromCharCodes(read.bytes!), 'tile 1/1/0');
      expect(read.revision, oldRevision);
      expect(read.revision, isNot(LakeTileRepository.revisionOf(next)));
      await repo.close();
    });

    test(
      'a tile from the network or the cache has the current revision',
      () async {
        final server = _Server(_archive);
        final repo = LakeTileRepository(
          cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
          remote: (url) => HttpRangeSource(
            url,
            client: MockClient.streaming((req, _) => server.handle(req)),
          ),
        );
        final water = _water();
        final current = LakeTileRepository.revisionOf(water);
        expect((await repo.tileWithRevision(water, 2, 1, 3)).revision, current);
        // Read again, now from the cache.
        expect((await repo.tileWithRevision(water, 2, 1, 3)).revision, current);
        await repo.close();
      },
    );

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
  });
}

/// A cache whose writes never finish (a long eviction pass).
class _StuckCache extends LakeTileCache {
  _StuckCache(super.root);

  @override
  Future<void> put(LakeWater water, int z, int x, int y, Uint8List bytes) =>
      Completer<void>().future;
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
