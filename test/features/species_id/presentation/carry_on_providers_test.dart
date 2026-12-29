import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/repositories/dive_place_repository.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../helpers/temp_dir.dart';
import '../../media/presentation/support/media_widget_harness.dart';

/// Dive places that count their reads, or fail them; a full dive read
/// fails, since the sweep must never hydrate a whole dive for a place.
class _Places extends DivePlaceRepository {
  _Places({this.fail = false});

  final bool fail;
  var reads = 0;

  @override
  Future<({bool exists, GeoPoint? site, GeoPoint? entry})> placeOf(
    String diveId,
  ) async {
    reads++;
    if (fail) throw StateError('no logbook');
    return (exists: true, site: null, entry: const GeoPoint(20.5, -86.9));
  }
}

class _NoFullDives extends Fake implements DiveRepository {
  @override
  Future<Dive?> getDiveById(String id) => throw StateError('a full dive read');
}

class _Assets extends Fake implements AssetResolutionService {
  @override
  Future<ResolutionResult> resolveAssetId(MediaItem item) async =>
      const ResolutionResult(
        localAssetId: 'a1',
        status: ResolutionStatus.resolved,
      );
}

class _Picker extends Fake implements PhotoPickerService {
  _Picker(this.path);

  final String path;

  @override
  Future<String?> getFilePath(String assetId) async => path;
}

class _Cache extends Fake implements MediaCacheStore {
  _Cache(this.file);

  final File file;

  @override
  Future<File?> get(
    String contentHash,
    MediaCacheKind kind, {
    DateTime? freshAfter,
  }) async => kind == MediaCacheKind.original ? file : null;
}

class _Store extends Fake implements MediaObjectStore {}

class _Resolver extends Fake implements MediaStoreResolver {}

/// The app's wiring for scans carried on in the background (issue #5334).
void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('carry_on'));
  tearDown(() => deleteTempDir(dir));

  /// A [Ref] of [container], held while the test runs.
  Ref refOf(ProviderContainer container) {
    final probe = Provider<Ref>((ref) => ref);
    container.listen(probe, (_, _) {});
    return container.read(probe);
  }

  ProviderContainer make({
    DivePlaceRepository? places,
    MediaStoreRuntime? runtime,
    List<Override> overrides = const [],
  }) {
    final container = ProviderContainer(
      overrides: [
        mediaStoreRuntimeProvider.overrideWith((ref) async => runtime),
        diveRepositoryProvider.overrideWithValue(_NoFullDives()),
        divePlaceRepositoryProvider.overrideWithValue(places ?? _Places()),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  MediaItem video({String? localPath, String? diveId}) => testMediaItem(
    id: 'v1',
    diveId: diveId,
    mediaType: MediaType.video,
  ).copyWith(localPath: localPath);

  group('onDeviceVideoPathOf', () {
    test('finds a local file that is here', () async {
      final file = File(p.join(dir.path, 'v1.mp4'))..writeAsStringSync('x');
      final ref = refOf(make());
      expect(
        await onDeviceVideoPathOf(ref, video(localPath: file.path)),
        file.path,
      );
    });

    test('finds a Photos original held here', () async {
      final file = File(p.join(dir.path, 'photos.mov'))..writeAsStringSync('x');
      final ref = refOf(
        make(
          overrides: [
            libraryOriginalHereProvider.overrideWithValue((_) async => true),
            assetResolutionServiceProvider.overrideWithValue(_Assets()),
            photoPickerServiceProvider.overrideWithValue(_Picker(file.path)),
          ],
        ),
      );
      final item = video().copyWith(platformAssetId: 'pa1', localPath: null);
      expect(await onDeviceVideoPathOf(ref, item), file.path);
    });

    test('passes over a Photos original kept only in the cloud', () async {
      final ref = refOf(
        make(
          overrides: [
            libraryOriginalHereProvider.overrideWithValue((_) async => false),
          ],
        ),
      );
      final item = video().copyWith(platformAssetId: 'pa1', localPath: null);
      expect(await onDeviceVideoPathOf(ref, item), isNull);
    });

    test('finds a network video played before', () async {
      final client = http.Client();
      addTearDown(client.close);
      final cache = NetworkVideoCache(
        client: client,
        directory: () async => dir,
        headersFor: (_) async => null,
      );
      final item = video().copyWith(
        localPath: null,
        url: 'https://example.com/v1.mp4',
        sourceType: MediaSourceType.networkUrl,
      );
      final cached = await cache.cachedFileOf(Uri.parse(item.url!));
      cached.writeAsStringSync('x');
      final ref = refOf(
        make(overrides: [networkVideoCacheProvider.overrideWithValue(cache)]),
      );
      expect(await onDeviceVideoPathOf(ref, item), cached.path);
    });

    test('finds a media store original already cached', () async {
      final file = File(p.join(dir.path, 'cached.mp4'))..writeAsStringSync('x');
      final ref = refOf(
        make(
          runtime: MediaStoreRuntime(
            storeId: 's1',
            store: _Store(),
            cache: _Cache(file),
            resolver: _Resolver(),
          ),
        ),
      );
      final item = video().copyWith(localPath: null, contentHash: 'h1');
      expect(await onDeviceVideoPathOf(ref, item), file.path);
    });

    test('finds nothing for a file that is gone and no cached copy', () async {
      final ref = refOf(make());
      expect(
        await onDeviceVideoPathOf(
          ref,
          video(localPath: p.join(dir.path, 'gone.mp4')),
        ),
        isNull,
      );
    });
  });

  test('storedVideoFileOf reads the copy here through the file access, '
      'with its bookmark', () async {
    final file = File(p.join(dir.path, 'v1.mp4'))..writeAsStringSync('x');
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          backgroundVideoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read(path!);
          }),
        ],
      ),
    );
    final item = video(localPath: file.path).copyWith(bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), file.path);
    expect(accessed, [(file.path, 'bm1')]);
  });

  test('storedVideoFileOf reads a bookmark-only video through its '
      'bookmark', () async {
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          videoBookmarksApplyProvider.overrideWithValue(true),
          backgroundVideoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read('/resolved/v1.mp4');
          }),
        ],
      ),
    );
    final item = video().copyWith(localPath: null, bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), '/resolved/v1.mp4');
    expect(accessed, [(null, 'bm1')]);
  });

  test('storedVideoFileOf falls back to the bookmark when the path does not '
      'open', () async {
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          videoBookmarksApplyProvider.overrideWithValue(true),
          backgroundVideoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read('/resolved/v1.mp4');
          }),
        ],
      ),
    );
    final item = video(
      localPath: p.join(dir.path, 'moved.mp4'),
    ).copyWith(bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), '/resolved/v1.mp4');
    expect(accessed.single.$2, 'bm1');
  });

  test('each logbook opened later sweeps its own unfinished scans', () async {
    final changes = StreamController<int>.broadcast(sync: true);
    addTearDown(changes.close);
    var sweeps = 0;
    final subscription = sweepOnEachLogbook(changes.stream, () async {
      sweeps++;
    });
    addTearDown(subscription.cancel);
    changes
      ..add(1)
      ..add(2);
    await Future<void>.delayed(Duration.zero);
    expect(sweeps, 2);
  });

  group('carryOnLocationOf', () {
    test('a video with its own position is placed there', () async {
      final ref = refOf(make());
      final item = video().copyWith(latitude: 10.0, longitude: 20.0);
      expect(await carryOnLocationOf(ref, item), const GeoPoint(10, 20));
    });

    test(
      'reads the place of each dive once per sweep, never the whole dive',
      () async {
        final places = _Places();
        final ref = refOf(make(places: places));
        final shared = <String, Future<DivePlace>>{};
        final first = await carryOnLocationOf(
          ref,
          video(diveId: 'd1'),
          places: shared,
        );
        final second = await carryOnLocationOf(
          ref,
          video(diveId: 'd1'),
          places: shared,
        );
        expect(first, const GeoPoint(20.5, -86.9));
        expect(second, first);
        expect(places.reads, 1);
      },
    );

    test('a dive that cannot be read counts as no place', () async {
      final ref = refOf(make(places: _Places(fail: true)));
      expect(await carryOnLocationOf(ref, video(diveId: 'd1')), isNull);
    });
  });

  group('at launch', () {
    setUp(() {
      marineLifeIdEnabled = true;
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(resetMarineLifeIdEnabled);

    Future<ProviderContainer> launch() async {
      final prefs = await SharedPreferences.getInstance();
      return make(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          installedSpeciesPackProvider.overrideWith((ref) async => null),
        ],
      );
    }

    test('the cutoff is written whether or not scans can carry on', () async {
      final container = await launch();
      await initCarryOnCutoffAtLaunch(container);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(carryOnCutoffKey), isNotNull);
    });

    test('on Linux it looks for ffmpeg before deciding (#5195)', () async {
      final prefs = await SharedPreferences.getInstance();
      var probes = 0;
      final container = make(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          installedSpeciesPackProvider.overrideWith((ref) async => null),
          isLinuxPlatformProvider.overrideWithValue(true),
          ffmpegProbeProvider.overrideWithValue(() async {
            probes++;
            return false;
          }),
        ],
      );
      expect(await container.read(unfinishedScanResumerProvider)(), 0);
      expect(probes, 1);
    });

    test('with no pack installed nothing is carried on', () async {
      final container = await launch();
      expect(await container.read(unfinishedScanResumerProvider)(), 0);
      await resumeUnfinishedScansAtLaunch(container);
    });

    test('videos an earlier run downloaded to scan are cleared', () async {
      final root = await Directory.systemTemp.createTemp('scan_leftovers_');
      addTearDown(() => deleteTempDir(root));
      final left = File(p.join(root.path, 'scans', 'original_v1.mp4'));
      await left.create(recursive: true);
      final downloads = ScanVideoDownloads(
        root: () async => p.join(root.path, 'scans'),
      );
      addTearDown(downloads.dispose);
      final prefs = await SharedPreferences.getInstance();
      final container = make(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          installedSpeciesPackProvider.overrideWith((ref) async => null),
          scanVideoDownloadsProvider.overrideWithValue(downloads),
        ],
      );
      await resumeUnfinishedScansAtLaunch(container);
      expect(left.existsSync(), isFalse);
    });
  });

  testWidgets('appInForeground follows the app lifecycle', (tester) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(appInForeground(), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(appInForeground(), isFalse);
  });
}
