import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/lake_offline_metadata.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

final _archive = File(
  p.join('test', 'fixtures', 'lake_map', 'tiny.pmtiles'),
).readAsBytesSync();

/// The tiny lake, revision [revision] holding [bytes].
LakeWater _water([Uint8List? bytes, String revision = 'r1']) {
  final data = bytes ?? _archive;
  return LakeWater(
    id: 'ch-tiny',
    name: 'Tiny',
    country: 'CH',
    sourceId: 'src',
    bbox: const LakeBbox(west: 9, south: 47, east: 9.4, north: 47.2),
    waterLevelM: 400,
    minZoom: 0,
    maxZoom: 2,
    asset: LakePackAsset(
      url: Uri.parse('https://example.org/v0/ch-tiny-$revision.pmtiles'),
      size: data.length,
      sha256: sha256.convert(data).toString(),
    ),
  );
}

LakePackManifest _manifestFor(LakeWater water) => LakePackManifest(
  schemaVersion: 0,
  release: 'v0',
  prototype: true,
  sources: [
    LakeSource(
      id: water.sourceId,
      name: 'Source',
      attribution: 'Source',
      license: 'OGD',
      url: Uri.parse('https://example.org/source'),
    ),
  ],
  waters: [water],
);

File _partOf(Directory root, LakeWater water) => File(
  p.join(
    root.path,
    '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles.part',
  ),
);

File _archiveOf(Directory root, LakeWater water) => File(
  p.join(
    root.path,
    '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles',
  ),
);

String _text(Uint8List? bytes) => String.fromCharCodes(bytes!);

Matcher _fails(LakeDownloadFailure reason) => throwsA(
  isA<LakeDownloadException>().having((e) => e.reason, 'reason', reason),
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

/// A storage host answering byte ranges with their Content-Range, as GitHub's
/// does. [files] maps a URL path to its bytes; replacing an entry stands for
/// an archive uploaded again in place.
class _RangeServer {
  _RangeServer(this.files);

  final Map<String, Uint8List> files;
  int requests = 0;

  Future<http.StreamedResponse> handle(http.BaseRequest req) async {
    requests++;
    final data = files[req.url.path]!;
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(req.headers['Range']!)!;
    final start = int.parse(m[1]!);
    if (start >= data.length) {
      return http.StreamedResponse(
        const Stream.empty(),
        416,
        headers: {'content-range': 'bytes */${data.length}'},
      );
    }
    final end = m[2]!.isEmpty
        ? data.length
        : (int.parse(m[2]!) + 1).clamp(0, data.length);
    return http.StreamedResponse(
      Stream.value(data.sublist(start, end)),
      206,
      contentLength: end - start,
      headers: {'content-range': 'bytes $start-${end - 1}/${data.length}'},
    );
  }
}

/// A file that is listed, or said to exist, and is gone when its length is
/// asked for: a rename or a removal running at the same moment.
class _VanishingFile implements File {
  _VanishingFile(this.path);

  @override
  final String path;

  @override
  Future<bool> exists() async => true;

  @override
  Future<int> length() async =>
      throw PathNotFoundException(path, const OSError('gone', 2));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A directory that lists [entries], whatever is on disk.
class _ListedDirectory implements Directory {
  _ListedDirectory(this.path, this.entries);

  @override
  final String path;
  final List<FileSystemEntity> entries;

  @override
  Future<bool> exists() async => true;

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.fromIterable(entries);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory temp;
  late Directory root;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_offline_');
    root = Directory(p.join(temp.path, 'offline'));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  group('LakeOfflineStore refuses another file', () {
    final water = _water();

    Future<File> keptPart() async {
      final part = _partOf(root, water);
      await part.parent.create(recursive: true);
      return part..writeAsBytesSync(_archive.sublist(0, 100));
    }

    test('a resume past the end of the file there drops the part', () async {
      final part = await keptPart();
      final server = _RangeServer({
        water.asset.url.path: Uint8List.fromList(_archive.sublist(0, 80)),
      });
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        _fails(LakeDownloadFailure.checksumMismatch),
      );
      expect(await part.exists(), isFalse);
    });

    test('a range of a file of another size drops the part unread', () async {
      final part = await keptPart();
      // Shorter than the lake, so the answer fits in what is missing.
      final server = _RangeServer({
        water.asset.url.path: _archive.sublist(0, _archive.length - 3),
      });
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming((req, _) => server.handle(req)),
      );
      var written = false;
      await expectLater(
        store.download(
          water,
          manifest: _manifestFor(water),
          onProgress: (_, _) => written = true,
        ),
        _fails(LakeDownloadFailure.checksumMismatch),
      );
      expect(written, isFalse);
      expect(await part.exists(), isFalse);
    });

    test('an answer from another offset drops the part unread', () async {
      final part = await keptPart();
      final size = _archive.length;
      // The start of the file, as long as what is missing.
      final body = _archive.sublist(0, size - 100);
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            Stream.value(body),
            206,
            headers: {'content-range': 'bytes 0-${body.length - 1}/$size'},
          ),
        ),
      );
      var written = false;
      await expectLater(
        store.download(
          water,
          manifest: _manifestFor(water),
          onProgress: (_, _) => written = true,
        ),
        _fails(LakeDownloadFailure.checksumMismatch),
      );
      expect(written, isFalse);
      expect(await part.exists(), isFalse);
    });

    test('a whole answer shorter than the lake is refused unread', () async {
      final short = _archive.sublist(0, _archive.length - 10);
      final store = LakeOfflineStore(
        root,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            Stream.value(short),
            200,
            contentLength: short.length,
          ),
        ),
      );
      await expectLater(
        store.download(water, manifest: _manifestFor(water)),
        _fails(LakeDownloadFailure.checksumMismatch),
      );
      expect(await _partOf(root, water).exists(), isFalse);
    });
  });

  group('LakeOfflineStore stops a stalled download', () {
    final water = _water();
    const slow = Duration(seconds: 20);
    const soon = Duration(seconds: 5);

    LakeOfflineStore stalling(StreamController<List<int>> body) =>
        LakeOfflineStore(
          root,
          timeout: slow,
          client: MockClient.streaming((req, _) async {
            body.add(_archive.sublist(0, 50));
            return http.StreamedResponse(body.stream, 206);
          }),
        );

    test('at once when the lake is removed', () async {
      final body = StreamController<List<int>>();
      final store = stalling(body);
      final failed = expectLater(
        store.download(water, manifest: _manifestFor(water)),
        _fails(LakeDownloadFailure.cancelled),
      );
      await _until(() => _partOf(root, water).exists());
      final watch = Stopwatch()..start();
      await store.remove(water);
      expect(watch.elapsed, lessThan(soon));
      await failed;
      expect(await _partOf(root, water).exists(), isFalse);
      await body.close();
    });

    test('when its caller cancels, with no chunk to notice it on', () async {
      final body = StreamController<List<int>>();
      final store = stalling(body);
      var cancel = false;
      final download = store.download(
        water,
        manifest: _manifestFor(water),
        cancelled: () => cancel,
      );
      await _until(() => _partOf(root, water).exists());
      cancel = true;
      final watch = Stopwatch()..start();
      await expectLater(download, _fails(LakeDownloadFailure.cancelled));
      expect(watch.elapsed, lessThan(soon));
      await body.close();
    });

    test('while its request still waits for an answer', () async {
      var sent = false;
      final store = LakeOfflineStore(
        root,
        timeout: slow,
        client: MockClient.streaming((req, _) {
          sent = true;
          return Completer<http.StreamedResponse>().future; // never answers
        }),
      );
      final failed = expectLater(
        store.download(water, manifest: _manifestFor(water)),
        _fails(LakeDownloadFailure.cancelled),
      );
      await _until(() async => sent);
      final watch = Stopwatch()..start();
      await store.remove(water);
      expect(watch.elapsed, lessThan(soon));
      await failed;
    });
  });

  test('a cancel while the archive is verified keeps the lake unpublished, '
      'and the next download only verifies it', () async {
    final temp = await Directory.systemTemp.createTemp('lake_verify_');
    addTearDown(() => temp.delete(recursive: true));
    final water = _water();
    // Everything is on disk already, so only the verification is left.
    final part = _partOf(temp, water);
    await part.writeAsBytes(_archive);
    final server = _RangeServer({water.asset.url.path: _archive});
    final store = LakeOfflineStore(
      temp,
      client: MockClient.streaming((req, _) => server.handle(req)),
    );
    // Not cancelled when asked before the hashing, cancelled from then on.
    var cancel = false;
    await expectLater(
      store.download(
        water,
        manifest: _manifestFor(water),
        cancelled: () {
          final now = cancel;
          cancel = true;
          return now;
        },
      ),
      _fails(LakeDownloadFailure.cancelled),
    );
    expect(await _archiveOf(temp, water).exists(), isFalse);
    expect(await part.exists(), isTrue);

    await store.download(water, manifest: _manifestFor(water));
    expect(await _archiveOf(temp, water).exists(), isTrue);
    expect(server.requests, 0);
  });

  test('a cancel on the last progress keeps the lake unpublished', () async {
    final water = _water();
    final server = _RangeServer({water.asset.url.path: _archive});
    final store = LakeOfflineStore(
      root,
      client: MockClient.streaming((req, _) => server.handle(req)),
    );
    var cancel = false;
    await expectLater(
      store.download(
        water,
        manifest: _manifestFor(water),
        onProgress: (received, total) => cancel = received == total,
        cancelled: () => cancel,
      ),
      _fails(LakeDownloadFailure.cancelled),
    );
    expect(await store.fileFor(water), isNull);
  });

  test(
    'a download asked for during a removal starts afresh after it',
    () async {
      final water = _water();
      final body = StreamController<List<int>>();
      final server = _RangeServer({water.asset.url.path: _archive});
      var calls = 0;
      final store = LakeOfflineStore(
        root,
        timeout: const Duration(seconds: 5),
        client: MockClient.streaming((req, _) async {
          if (calls++ > 0) return server.handle(req);
          body.add(_archive.sublist(0, 50));
          return http.StreamedResponse(body.stream, 206);
        }),
      );
      final first = expectLater(
        store.download(water, manifest: _manifestFor(water)),
        _fails(LakeDownloadFailure.cancelled),
      );
      await _until(() => _partOf(root, water).exists());
      final removal = store.remove(water);
      final again = await store.download(water, manifest: _manifestFor(water));
      expect(await again.readAsBytes(), _archive);
      await removal;
      await first;
      expect(await store.fileFor(water), isNotNull);
      await body.close();
    },
  );

  test('a lake of a loopback test pack is listed in a debug build', () async {
    // What a debug build downloads from the pipeline's local test server.
    final base = _water();
    final water = base.copyWith(
      asset: base.asset.copyWith(
        url: Uri.parse('http://127.0.0.1:8765/v0/ch-tiny-r1.pmtiles'),
      ),
    );
    await root.create(recursive: true);
    final archive = _archiveOf(root, water);
    await archive.writeAsBytes(_archive);
    await File(
      '${archive.path.substring(0, archive.path.length - 8)}.json',
    ).writeAsString(encodeLakeOfflineMetadata(_manifestFor(water), water));
    final offline = await LakeOfflineStore(root).offlineManifest();
    expect(offline?.waters.single.asset.url, water.asset.url);
  });

  test('the copy of one lake is found without reading the others', () async {
    final other = _water().copyWith(id: 'ch-tiny-ober');
    await root.create(recursive: true);
    for (final water in [_water(), other]) {
      final archive = _archiveOf(root, water);
      await archive.writeAsBytes(_archive);
      await File(
        '${archive.path.substring(0, archive.path.length - 8)}.json',
      ).writeAsString(encodeLakeOfflineMetadata(_manifestFor(water), water));
    }
    // Damaged, which only a check of the whole archive finds: it is deleted
    // then, so a file still there was not read.
    final damaged = _archiveOf(root, other);
    await damaged.writeAsBytes(Uint8List(_archive.length));

    final store = LakeOfflineStore(root);
    expect(await store.copyOf('ch-tiny'), _water());
    expect(await damaged.exists(), isTrue);
    expect(await store.copyOf('ch-tiny-ober'), isNull);
    expect(await damaged.exists(), isFalse);
  });

  test('a file that vanishes while it is read counts as absent', () async {
    final water = _water();
    await root.create(recursive: true);
    final archive = _archiveOf(root, water);
    await archive.writeAsBytes(_archive);
    await File(
      '${archive.path.substring(0, archive.path.length - 8)}.json',
    ).writeAsString(encodeLakeOfflineMetadata(_manifestFor(water), water));
    final store = LakeOfflineStore(root);
    await IOOverrides.runZoned(() async {
      expect(await store.fileFor(water), isNull);
      expect(await store.offlineManifest(), isNull);
    }, createFile: _VanishingFile.new);
    // A listing builds its entries without IOOverrides: list one directly.
    final listed = LakeOfflineStore(
      _ListedDirectory(root.path, [_VanishingFile(archive.path)]),
    );
    expect(await listed.sizeBytes(), 0);
  });

  group('LakeTileRepository', () {
    test(
      'an archive replaced under its reader is read from the new one',
      () async {
        final water = _water();
        final server = _RangeServer({water.asset.url.path: _archive});
        var opens = 0;
        final repo = LakeTileRepository(
          cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
          remote: (url) {
            opens++;
            return HttpRangeSource(
              url,
              client: MockClient.streaming((req, _) => server.handle(req)),
            );
          },
        );
        expect(_text(await repo.tile(water, 0, 0, 0)), 'tile 0/0/0');
        // Uploaded again in place: the same tiles, one byte longer.
        server.files[water.asset.url.path] = Uint8List.fromList([
          ..._archive,
          0,
        ]);
        expect(_text(await repo.tile(water, 1, 0, 0)), 'tile 1/0/0');
        expect(opens, 2);
        await repo.cache.sizeBytes(); // queued cache writes done
        await repo.close();
      },
    );

    test(
      'a download moves reading to the copy and frees the old one',
      () async {
        final old = _water();
        final newerBytes = Uint8List.fromList([..._archive, 0]);
        final newer = _water(newerBytes, 'r2');
        final server = _RangeServer({
          old.asset.url.path: _archive,
          newer.asset.url.path: newerBytes,
        });
        final client = MockClient.streaming((req, _) => server.handle(req));
        final store = LakeOfflineStore(root, client: client);
        await store.download(old, manifest: _manifestFor(old));
        var opens = 0;
        final repo = LakeTileRepository(
          cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
          offline: store,
          remote: (url) {
            opens++;
            return HttpRangeSource(url, client: client);
          },
        );
        // Both from the old copy: an older revision still beats the network
        // until the lake is updated, and says which revision it is.
        expect(_text(await repo.tile(old, 0, 0, 0)), 'tile 0/0/0');
        final early = await repo.tileWithRevision(newer, 0, 0, 0);
        expect(_text(early.bytes), 'tile 0/0/0');
        expect(early.revision, old.asset.revision);
        expect(opens, 0);

        final file = await repo.downloadOffline(
          newer,
          manifest: _manifestFor(newer),
        );
        expect(file!.path, _archiveOf(root, newer).path);
        expect(await _archiveOf(root, old).exists(), isFalse);

        // The new revision is read from its own copy now, not the old file
        // its reader had open.
        final requests = server.requests;
        final read = await repo.tileWithRevision(newer, 1, 0, 0);
        expect(_text(read.bytes), 'tile 1/0/0');
        expect(read.revision, newer.asset.revision);
        expect(server.requests, requests);
        // The old revision's reader was closed with its file; it opens again
        // on the lake's copy there is now.
        final stale = await repo.tileWithRevision(old, 1, 1, 0);
        expect(_text(stale.bytes), 'tile 1/1/0');
        expect(stale.revision, newer.asset.revision);
        expect(opens, 0);
        await repo.cache.sizeBytes();
        await repo.close();
        store.close();
      },
    );

    test('a read waiting on the cache at close opens nothing', () async {
      var opens = 0;
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
        remote: (url) {
          opens++;
          return HttpRangeSource(url);
        },
      );
      final read = repo.tile(_water(), 0, 0, 0);
      await repo.close();
      await expectLater(read, throwsA(isA<RangeReadException>()));
      expect(opens, 0);
    });

    test('without offline storage a download is null', () async {
      final repo = LakeTileRepository(
        cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
      );
      final water = _water();
      expect(
        await repo.downloadOffline(water, manifest: _manifestFor(water)),
        isNull,
      );
      await repo.close();
    });
  });
}
