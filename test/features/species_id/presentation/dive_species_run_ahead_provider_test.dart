import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/data/repositories/dive_place_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/transient_download_journal.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../helpers/in_memory_media_object_store.dart';
import '../../../helpers/temp_dir.dart';
import '../../media_store/support/fake_local_file_resolver.dart';
import '../data/fake_vision_engine.dart';
import '../data/media_identification_service_fixtures.dart';

class _Media implements MediaRepository {
  _Media(this.items);
  final List<MediaItem> items;

  @override
  Future<List<MediaItem>> getMediaForDive(String diveId) async => items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Place extends DivePlaceRepository {
  @override
  Future<({bool exists, GeoPoint? site, GeoPoint? entry})> placeOf(
    String diveId,
  ) async => (exists: true, site: null, entry: null);
}

/// A file that notes when it is looked for with the call that holds up the
/// whole app until the disk or network share answers.
class _WatchedFile implements File {
  _WatchedFile(this._file, this.lookedForSync, {this.refuses = false});

  final File _file;

  /// Whether it is there but not for this app to open, as in a sandbox.
  final bool refuses;
  final List<String> lookedForSync;

  @override
  String get path => _file.path;

  @override
  bool existsSync() {
    lookedForSync.add(p.basename(path));
    return _file.existsSync();
  }

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      _file.open(mode: mode);

  @override
  Stream<List<int>> openRead([int? start, int? end]) => refuses
      ? Stream.error(FileSystemException('refused', path))
      : _file.openRead(start, end);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The app's own Find species run prepares each next photo while the one
/// before it is analysed (issue #6264).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late FakeAheadEngine engine;

  /// The app's providers over a dive holding [items].
  Future<ProviderContainer> containerOver(
    List<MediaItem> Function(Directory support) items, {
    MediaStoreRuntime? store,
    MediaSourceData? linkedFile,
  }) async {
    final library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(library.close);
    final local = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(local.close);
    support = await Directory.systemTemp.createTemp('run_ahead');
    addTearDown(() => deleteTempDir(support));
    engine = FakeAheadEngine();
    var ids = 0;
    final service = MediaIdentificationService(
      engine: engine,
      loadPack: () async => pack(),
      identifications: MediaIdentificationRepository(database: library),
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      resolveImage: (_) async => null,
      taggedSpecies: (_) async => const [],
      enabled: () => true,
      newId: () => 'id-${ids++}',
    );
    addTearDown(service.dispose);
    final container = ProviderContainer(
      overrides: [
        mediaIdentificationServiceProvider.overrideWithValue(service),
        mediaRepositoryProvider.overrideWithValue(_Media(items(support))),
        divePlaceRepositoryProvider.overrideWithValue(_Place()),
        transientDownloadJournalProvider.overrideWithValue(
          TransientDownloadJournal(() async => support),
        ),
        // The photo library's originals, read as bytes.
        libraryOriginalHereProvider.overrideWithValue((_) async => true),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: FakeLocalFileResolver(
              linkedFile ??
                  BytesData(bytes: Uint8List.fromList(const [0xFF, 0xD8])),
            ),
          }),
        ),
        mediaStoreRuntimeProvider.overrideWith((ref) async => store),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a dive\'s photos on this device are each prepared ahead', () async {
    late final List<String> paths;
    final container = await containerOver((support) {
      paths = [
        for (final name in ['a', 'b', 'c']) p.join(support.path, '$name.jpg'),
      ];
      return [
        for (final path in paths)
          photo(p.basename(path)).copyWith(localPath: path),
      ];
    });
    for (final path in paths) {
      await File(path).writeAsBytes([0xFF, 0xD8]);
    }

    // From the start, so nothing is tagged after it.
    await container
        .read(diveSpeciesRunProvider.notifier)
        .start('d1', fresh: true);

    expect(engine.events, [
      'load',
      'analyze:${paths[0]}',
      'prepare 1:${paths[1]}',
      'ticket 1',
      'analyze:${paths[1]}',
      'prepare 2:${paths[2]}',
      'ticket 2',
      'analyze:${paths[2]}',
    ]);
  });

  test('a photo read as bytes is not kept once it was looked at', () async {
    final items = [
      for (final id in ['a', 'b', 'c'])
        photo(id).copyWith(
          sourceType: MediaSourceType.localFile,
          platformAssetId: 'asset-$id',
        ),
    ];
    final container = await containerOver((_) => items);

    for (final fresh in [false, true]) {
      await container
          .read(diveSpeciesRunProvider.notifier)
          .start('d1', fresh: fresh);
      expect(
        engine.events.where((e) => RegExp(r'^prepare \d+:bytes$').hasMatch(e)),
        hasLength(2),
      );
      engine.events.clear();
      for (final item in items) {
        expect(
          container.exists(mediaBytesProvider(item)),
          isFalse,
          reason: '${item.id} is still in memory, fresh: $fresh',
        );
      }
    }
  });

  test('a photo here is looked for without holding up the app', () async {
    final container = await containerOver(
      (support) => [
        for (final name in ['a.jpg', 'b.jpg'])
          photo(name).copyWith(localPath: p.join(support.path, name)),
      ],
    );
    for (final name in ['a.jpg', 'b.jpg']) {
      await File(p.join(support.path, name)).writeAsBytes([0xFF, 0xD8]);
    }

    final lookedForSync = <String>[];
    final zone = Zone.current;
    await IOOverrides.runZoned(
      () => container
          .read(diveSpeciesRunProvider.notifier)
          .start('d1', fresh: true),
      createFile: (path) {
        final file = zone.run(() => File(path));
        return p.isWithin(support.path, path)
            ? _WatchedFile(file, lookedForSync)
            : file;
      },
    );

    expect(engine.events, contains(startsWith('prepare 1:')));
    expect(lookedForSync, isEmpty);
  });

  group('a photo in the media store', () {
    const hash =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final uploaded = DateTime.utc(2026, 7);
    late InMemoryMediaObjectStore objects;
    late MediaCacheStore cache;
    late MediaStoreRuntime store;

    /// Only a rendition of it was uploaded.
    final stored = photo('b').copyWith(
      sourceType: MediaSourceType.mediaStore,
      contentHash: hash,
      remoteCompressedUploadedAt: uploaded,
    );

    setUp(() async {
      final db = LocalCacheDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      final root = await Directory.systemTemp.createTemp('run_ahead_cache');
      addTearDown(() => deleteTempDir(root));
      objects = InMemoryMediaObjectStore();
      cache = MediaCacheStore(database: db, root: root);
      final resolver = MediaStoreResolver(store: objects, cache: cache);
      addTearDown(resolver.dispose);
      store = MediaStoreRuntime(
        storeId: 's1',
        store: objects,
        cache: cache,
        resolver: resolver,
      );
    });

    Future<void> cacheRendition(DateTime version) async {
      final staging = await cache.stagingFile();
      await staging.writeAsBytes([1, 2]);
      await cache.put(
        hash,
        MediaCacheKind.rendition,
        staging,
        sourceVersion: version.millisecondsSinceEpoch,
        extension: 'jpg',
      );
    }

    /// Runs over a photo and [stored], and says what had been read from the
    /// store when the first was analysed and the second about to be.
    Future<int> fetchedAheadOf(
      MediaItem next, {
      bool discardDownloads = false,
      MediaSourceData? linkedFile,
    }) async {
      final container = await containerOver(
        (support) => [
          photo('a').copyWith(localPath: p.join(support.path, 'a.jpg')),
          next,
        ],
        store: store,
        linkedFile: linkedFile,
      );
      await File(p.join(support.path, 'a.jpg')).writeAsBytes([0xFF, 0xD8]);
      final gate = engine.gate = Completer<void>();
      final run = container
          .read(diveSpeciesRunProvider.notifier)
          .start('d1', fresh: true, discardDownloads: discardDownloads);
      // Real files are read meanwhile, so wait for them and not for turns.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final fetched = objects.getFileKeys.length;
      gate.complete();
      await run;
      return fetched;
    }

    test('is not downloaded early when the copy here is out of date', () async {
      await cacheRendition(uploaded.subtract(const Duration(days: 1)));
      objects.objects[StoreKeys.renditionKey(hash, ext: 'jpg')] = [3, 4];

      expect(await fetchedAheadOf(stored), 0);
      expect(engine.events, isNot(contains(startsWith('prepare'))));
      // Its own turn does.
      expect(objects.getFileKeys.length, 1);
      expect(engine.events.last, 'analyze:bytes');
    });

    // Deleted early, it would be missing from what the run notes as here,
    // and the copy that replaces it would go with the run's downloads.
    test('keeps its copy here in a run that deletes its downloads, out of '
        'date or not', () async {
      await cacheRendition(uploaded.subtract(const Duration(days: 1)));
      objects.objects[StoreKeys.renditionKey(hash, ext: 'jpg')] = [3, 4];

      await fetchedAheadOf(stored, discardDownloads: true);
      expect(await cache.contains(hash, MediaCacheKind.rendition), isTrue);
    });

    test('is prepared from a copy here that is up to date', () async {
      await cacheRendition(uploaded);

      expect(await fetchedAheadOf(stored, discardDownloads: true), 0);
      expect(engine.events, contains('prepare 1:bytes'));
      expect(objects.getFileKeys.length, 0);
    });

    test('is not downloaded early when its own file is here and does not '
        'open', () async {
      objects.objects[StoreKeys.renditionKey(hash, ext: 'jpg')] = [3, 4];
      final own = File(
        p.join(Directory.systemTemp.path, 'run_ahead_refused.jpg'),
      );
      await own.writeAsBytes([0xFF, 0xD8]);
      addTearDown(() => own.delete());

      final zone = Zone.current;
      final fetched = await IOOverrides.runZoned(
        () => fetchedAheadOf(
          stored.copyWith(
            sourceType: MediaSourceType.localFile,
            localPath: own.path,
          ),
          linkedFile: const UnavailableData(kind: UnavailableKind.accessDenied),
        ),
        createFile: (path) {
          final file = zone.run(() => File(path));
          return path == own.path
              ? _WatchedFile(file, [], refuses: true)
              : file;
        },
      );
      expect(fetched, 0);
      expect(objects.getFileKeys, hasLength(1));
    });
  });
}
