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

class _FailingSource implements RangeSource {
  _FailingSource({required this.onClose});

  final void Function() onClose;

  @override
  Future<Uint8List> read(int offset, int length) async =>
      throw const RangeReadException('offline');

  @override
  Future<void> close() async => onClose();
}
