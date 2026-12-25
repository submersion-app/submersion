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

/// Which copy of a lake answers for it, in whatever revision, and what is
/// cleaned up of the others.
final _oldBytes = File(
  p.join('test', 'fixtures', 'lake_map', 'tiny.pmtiles'),
).readAsBytesSync();
final _newBytes = Uint8List.fromList([..._oldBytes, 0]);

LakeWater _water(Uint8List bytes, {int maxZoom = 2}) => LakeWater(
  id: 'ch-tiny',
  name: 'Tiny',
  country: 'CH',
  sourceId: 'src',
  bbox: const LakeBbox(west: 9, south: 47, east: 9.4, north: 47.2),
  waterLevelM: 400,
  minZoom: 0,
  maxZoom: maxZoom,
  asset: LakePackAsset(
    url: Uri.parse('https://example.org/tiny-${bytes.length}.pmtiles'),
    size: bytes.length,
    sha256: sha256.convert(bytes).toString(),
  ),
);

LakePackManifest _manifestFor(LakeWater water, {String survey = 'Survey'}) =>
    LakePackManifest(
      schemaVersion: 0,
      release: 'v0',
      prototype: true,
      sources: [
        LakeSource(
          id: water.sourceId,
          name: survey,
          attribution: survey,
          license: 'OGD',
          url: Uri.parse('https://example.org/source'),
        ),
      ],
      waters: [water],
    );

void main() {
  final older = _water(_oldBytes);
  final newer = _water(_newBytes, maxZoom: 3);
  late Directory temp;
  late Directory root;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lake_copies_');
    root = Directory(p.join(temp.path, 'offline'));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<http.StreamedResponse> serve(http.BaseRequest req) async {
    final bytes = req.url == newer.asset.url ? _newBytes : _oldBytes;
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(req.headers['Range']!)!;
    final start = int.parse(m[1]!);
    final end = m[2]!.isEmpty ? bytes.length : int.parse(m[2]!) + 1;
    final body = bytes.sublist(start, end.clamp(0, bytes.length));
    return http.StreamedResponse(
      Stream.value(body),
      206,
      headers: {
        'content-range':
            'bytes $start-${start + body.length - 1}/${bytes.length}',
      },
    );
  }

  /// A store as a new session opens it: nothing verified yet.
  LakeOfflineStore open() => LakeOfflineStore(
    root,
    client: MockClient.streaming((req, _) => serve(req)),
  );

  File fileOf(LakeWater water, [String suffix = '.pmtiles']) =>
      File(p.join(root.path, '${water.id}-${water.asset.revision}$suffix'));

  LakeTileRepository repositoryOn(
    LakeOfflineStore store, {
    void Function()? onRemote,
  }) => LakeTileRepository(
    cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
    offline: store,
    remote: (url) {
      onRemote?.call();
      return HttpRangeSource(
        url,
        client: MockClient.streaming((req, _) => serve(req)),
      );
    },
  );

  Future<void> cutShort(File file) async {
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
  }

  test('the kept entry follows a level corrected for its archive', () async {
    await open().download(older, manifest: _manifestFor(older));
    final corrected = older.copyWith(waterLevelM: 401);
    await open().refreshEntry(corrected, manifest: _manifestFor(corrected));
    expect(await open().copyOf(older.id), corrected);
    // Another archive's level says nothing about this copy.
    await open().refreshEntry(newer, manifest: _manifestFor(newer));
    expect(await open().copyOf(older.id), corrected);
    expect(await fileOf(newer, '.json').exists(), isFalse);
  });

  test('a wrong published size does not cost the diver a good copy', () async {
    await open().download(older, manifest: _manifestFor(older));
    final wrongSize = older.copyWith(
      asset: older.asset.copyWith(size: older.asset.size + 1),
    );
    final store = open();
    await store.refreshEntry(wrongSize, manifest: _manifestFor(wrongSize));
    expect(await fileOf(older).exists(), isTrue);
    expect(await store.copyOf(older.id), wrongSize);
    // The view reads the published water: from the copy, not the network.
    var remote = 0;
    final repo = repositoryOn(store, onRemote: () => remote++);
    final tile = await repo.tile(wrongSize, 1, 1, 0);
    expect(String.fromCharCodes(tile!), 'tile 1/1/0');
    expect(remote, 0);
    await repo.close();
  });

  test('a copy cut short after it was checked is still dropped', () async {
    final store = open();
    await store.download(older, manifest: _manifestFor(older));
    expect(await store.fileFor(older), isNotNull);
    await cutShort(fileOf(older));
    expect(await store.fileFor(older), isNull);
    expect(await fileOf(older).exists(), isFalse);
  });

  test('a lake removed while its entry is corrected stays removed', () async {
    final corrected = older.copyWith(waterLevelM: 401);
    // The removal starts at a different step of the correction each time.
    for (var steps = 0; steps < 40; steps++) {
      final store = open();
      await store.download(older, manifest: _manifestFor(older));
      final correcting = store.refreshEntry(
        corrected,
        manifest: _manifestFor(corrected),
      );
      for (var i = 0; i < steps; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await store.remove(older);
      await correcting;
      expect(await root.list().toList(), isEmpty, reason: 'after $steps steps');
    }
  });

  test('a copy cut short is dropped, and the lake read over the network '
      'again', () async {
    await open().download(older, manifest: _manifestFor(older));
    await cutShort(fileOf(older));
    final store = open();
    var remote = 0;
    final repo = repositoryOn(store, onRemote: () => remote++);
    final tile = await repo.tile(older, 1, 1, 0);
    expect(String.fromCharCodes(tile!), 'tile 1/1/0');
    expect(remote, 1);
    // Gone, so the settings offer the download again.
    expect(await fileOf(older).exists(), isFalse);
    expect(await store.hasArchive(older), isFalse);
    await repo.cache.sizeBytes(); // queued cache writes done
    await repo.close();
  });

  test(
    'a damaged older copy does not answer for the current release',
    () async {
      await open().download(older, manifest: _manifestFor(older));
      await cutShort(fileOf(older));
      expect(await open().copyFor(newer), isNull);
    },
  );

  test('an older archive without its entry is not read, but still counts as '
      'here, so it can be removed', () async {
    await root.create(recursive: true);
    await fileOf(older).writeAsBytes(_oldBytes);
    await File(
      p.join(root.path, 'ch-tiny-ober-${'c' * 12}.pmtiles'),
    ).writeAsBytes([1]);
    final store = open();
    expect(await store.copyFor(newer), isNull);
    expect(await store.hasArchive(newer), isTrue);
    await store.remove(newer);
    expect(await store.hasArchive(newer), isFalse);
  });

  test('the water read is the older copy until the lake is updated', () async {
    final store = open();
    final repo = repositoryOn(store);
    expect(await repo.servedAs(newer), newer, reason: 'nothing downloaded');
    await store.download(older, manifest: _manifestFor(older));
    // With its own zoom range: the older archive has no zoom 3.
    expect(await repo.servedAs(newer), older);
    await repo.downloadOffline(newer, manifest: _manifestFor(newer));
    expect(await repo.servedAs(newer), newer);
    await repo.close();
  });

  test('without offline storage every lake is read as published', () async {
    final repo = LakeTileRepository(
      cache: LakeTileCache(Directory(p.join(temp.path, 'cache'))),
    );
    expect(await repo.servedAs(newer), newer);
  });

  test('a copy keeps the entry it was downloaded with', () async {
    await open().download(
      older,
      manifest: _manifestFor(older, survey: 'Old survey'),
    );
    final entry = await open().copyEntryOf(older.id);
    expect(entry!.waters, [older]);
    expect(entry.sources.single.attribution, 'Old survey');
    expect(await open().copyEntryOf('ch-other'), isNull);
  });

  test('the stopped download of a replaced release is cleaned up', () async {
    await root.create(recursive: true);
    // A finished older copy still serves the lake: it stays.
    final finished = fileOf(older);
    final current = fileOf(newer, '.pmtiles.part');
    final replaced = File(
      p.join(root.path, '${newer.id}-${'d' * 12}.pmtiles.part'),
    );
    for (final f in [finished, current, replaced]) {
      await f.writeAsBytes([1, 2, 3]);
    }
    await open().removeUnknown([newer]);
    expect(await replaced.exists(), isFalse);
    expect(await current.exists(), isTrue, reason: 'it can be resumed');
    expect(await finished.exists(), isTrue);
  });

  test('the clean-up leaves a running download alone', () async {
    final body = StreamController<List<int>>();
    final store = LakeOfflineStore(
      root,
      client: MockClient.streaming(
        (req, _) async => http.StreamedResponse(body.stream, 206),
      ),
    );
    final download = store.download(older, manifest: _manifestFor(older));
    final part = fileOf(older, '.pmtiles.part');
    for (var i = 0; i < 400 && !await part.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // A new release came out while the lake downloads.
    await store.removeUnknown([newer]);
    body.add(_oldBytes);
    await body.close();
    expect(await (await download).readAsBytes(), _oldBytes);
  });
}
