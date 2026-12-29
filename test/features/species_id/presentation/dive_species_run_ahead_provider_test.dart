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
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/data/repositories/dive_place_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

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

/// The app's own Find species run prepares each next photo while the one
/// before it is analysed (issue #6264).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late FakeAheadEngine engine;

  /// The app's providers over a dive holding [items].
  Future<ProviderContainer> containerOver(
    List<MediaItem> Function(Directory support) items,
  ) async {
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
        // The photo library's originals, read as bytes.
        libraryOriginalHereProvider.overrideWithValue((_) async => true),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: FakeLocalFileResolver(
              BytesData(bytes: Uint8List.fromList(const [0xFF, 0xD8])),
            ),
          }),
        ),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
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
}
