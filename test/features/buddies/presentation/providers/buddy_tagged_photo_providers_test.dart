import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_sweep_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/in_memory_media_object_store.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

class _NoCredentials implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server that needs forty seconds to send a photo, and is hung up on by a
/// fetch that gives it less.
class _SlowServer implements NetworkUrlResolver {
  _SlowServer(this.photo);

  final Uint8List photo;

  @override
  Future<NetworkBytesResult> fetch(
    Uri uri, {
    Map<String, String>? extraHeaders,
    int? maxBytes,
    Duration? timeout,
  }) async => timeout != null && timeout < const Duration(seconds: 40)
      ? const NetworkBytesError('timed out')
      : NetworkBytesOk(
          bytes: photo,
          contentType: 'image/jpeg',
          finalUrl: uri.toString(),
          lastModified: null,
        );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tags that cannot be read.
class _BrokenPeople extends MediaPeopleRepository {
  @override
  Future<List<MediaPersonTag>> getTagsForMedia(
    String mediaId, {
    required String? diverId,
  }) async => throw StateError('no tags');
}

/// A media store that holds a photo whose row carries no upload stamps.
class _UnstampedStore implements MediaStoreResolver {
  _UnstampedStore(this.held);

  final MediaSourceData held;

  @override
  Future<MediaSourceData?> tryResolveProbed(
    MediaItem item, {
    required bool thumbnail,
  }) async => thumbnail ? null : held;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A store that holds only the thumbnail of a photo library item.
class _ThumbnailStore extends MediaStoreResolver {
  _ThumbnailStore(this.thumb)
    : super.inMemory(store: InMemoryMediaObjectStore());

  final Uint8List thumb;
  int served = 0;

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async {
    if (!thumbnail) return null;
    served++;
    return BytesData(bytes: thumb, isPoster: true);
  }

  @override
  Future<MediaSourceData?> tryResolveProbed(
    MediaItem item, {
    required bool thumbnail,
  }) async => null;
}

/// A photo still downloading when first asked for, and here the next time.
class _SlowResolver extends FakeLocalFileResolver {
  _SlowResolver(super.arrives);

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    final answer = await super.resolve(item);
    return resolvedFullSize.length == 1
        ? const UnavailableData(kind: UnavailableKind.stillFetching)
        : answer;
  }
}

MediaItem _item(String id, {MediaType type = MediaType.photo}) => MediaItem(
  id: id,
  mediaType: type,
  sourceType: MediaSourceType.localFile,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  final jpeg = img.encodeJpg(img.Image(width: 8, height: 8));

  /// A photo that cannot be had here.
  const gone = (photo: null, stillLoading: false);
  late FakeLocalFileResolver resolver;
  late List<Uri> downloads;

  /// What the app's image cache holds, by address.
  late Map<Uri, Uint8List> cached;

  /// Starts the media store; there is none unless a test sets one up.
  late Future<MediaStoreRuntime?> Function() startStore;

  /// The media store as it is when its credentials cannot be read: Riverpod
  /// starts it over and over, and never answers whoever waits for it.
  Future<MediaStoreRuntime?> cannotStart() async =>
      throw Exception('no credentials');

  /// What downloads web photos, when not the app's own.
  NetworkUrlResolver? server;

  Future<ProviderContainer> container([
    List<dynamic> overrides = const [],
  ]) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final diver = MockCurrentDiverIdNotifier();
    await diver.setCurrentDiver('A');
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentDiverIdProvider.overrideWith((ref) => diver),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: resolver,
            MediaSourceType.platformGallery: resolver,
            MediaSourceType.networkUrl: resolver,
            MediaSourceType.manifestEntry: resolver,
          }),
        ),
        mediaStoreRuntimeProvider.overrideWith((ref) => startStore()),
        mediaStoreRuntimeWaitProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
        cachedNetworkImageBytesProvider.overrideWithValue(
          (url) async => cached[url],
        ),
        networkUrlResolverProvider.overrideWithValue(
          server ??
              NetworkUrlResolver(
                client: MockClient((request) async {
                  downloads.add(request.url);
                  return http.Response.bytes(jpeg, 200);
                }),
                credentials: _NoCredentials(),
              ),
        ),
        ...overrides.cast(),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() async {
    resolver = FakeLocalFileResolver();
    downloads = [];
    cached = {};
    startStore = () async => null;
    server = null;
    await setUpTestDatabase();
    await insertTestDiver('A');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), diverId: 'A');
    await insertTestBuddy(id: 'alex', name: 'Alex', diverId: 'A');
    await insertTestBuddy(id: 'bea', name: 'Bea', diverId: 'A');
    await insertTestMedia(id: 'p1', diveId: 'd1');
  });
  tearDown(tearDownTestDatabase);

  test('only photos are offered, in the order they are listed', () async {
    final c = await container([
      mediaForBuddyProvider('alex').overrideWith(
        (ref) async => [
          _item('newest'),
          _item('clip', type: MediaType.video),
          _item('scan', type: MediaType.document),
          _item('oldest'),
        ],
      ),
    ]);
    final sub = c.listen(buddyTaggedPhotosProvider('alex'), (_, _) {});
    addTearDown(sub.close);
    await c.read(mediaForBuddyProvider('alex').future);

    expect(sub.read().value!.map((m) => m.id), ['newest', 'oldest']);
  });

  test("a photo comes with the buddy's own box, not another's", () async {
    resolver.data = BytesData(bytes: jpeg);
    final people = MediaPeopleRepository();
    await people.addTag(
      mediaId: 'p1',
      buddyId: 'bea',
      box: const FaceBox(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
    );
    await people.addTag(
      mediaId: 'p1',
      buddyId: 'alex',
      box: const FaceBox(x: 0.5, y: 0.4, width: 0.2, height: 0.3),
    );
    final c = await container();

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo!.bytes, jpeg);
    expect(photo.startFrame, const Rect.fromLTWH(0.5, 0.4, 0.2, 0.3));
  });

  test('a tag without a box gives no frame', () async {
    resolver.data = BytesData(bytes: jpeg);
    await MediaPeopleRepository().addTag(mediaId: 'p1', buddyId: 'alex');
    final c = await container();

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo!.bytes, jpeg);
    expect(photo.startFrame, isNull);
  });

  test('a photo linked by web address is downloaded', () async {
    final url = Uri.parse('https://example.com/sam.jpg');
    resolver.data = NetworkData(url: url);
    final c = await container();

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo!.bytes, jpeg);
    expect(downloads, [url]);
  });

  for (final source in [
    MediaSourceType.networkUrl,
    MediaSourceType.manifestEntry,
  ]) {
    test('a web photo (${source.name}) does not wait for the media store, '
        'which never holds one', () async {
      resolver.data = NetworkData(url: Uri.parse('https://example.com/s.jpg'));
      var asked = 0;
      startStore = () {
        asked++;
        return cannotStart();
      };
      final c = await container();

      final read = await c
          .read(buddyTaggedPhotoReaderProvider)(
            'alex',
            _item('p1').copyWith(sourceType: source),
          )
          .timeout(const Duration(seconds: 5));

      expect(read.photo?.bytes, jpeg);
      expect(asked, 0);
    });
  }

  test("another device's photo is gone when the media store cannot "
      'start', () async {
    resolver.data = const UnavailableData(
      kind: UnavailableKind.fromOtherDevice,
    );
    startStore = cannotStart;
    final c = await container([
      // Built from the same credentials, so it does not answer either.
      mediaStoreProbeResolverProvider.overrideWith(
        (ref) async => throw Exception('no credentials'),
      ),
    ]);

    expect(
      await c
          .read(buddyTaggedPhotoReaderProvider)(
            'alex',
            _item('p1').copyWith(contentHash: 'abc'),
          )
          .timeout(const Duration(seconds: 5)),
      gone,
    );
  });

  test('a web photo that needs most of a minute to arrive is waited '
      'for', () async {
    resolver.data = NetworkData(url: Uri.parse('https://example.com/s.jpg'));
    server = _SlowServer(jpeg);
    final c = await container();

    final read = await c.read(buddyTaggedPhotoReaderProvider)(
      'alex',
      _item('p1').copyWith(sourceType: MediaSourceType.networkUrl),
    );

    expect(read.photo?.bytes, jpeg);
  });

  for (final (what, bytes) in [
    ('that is no image', Uint8List.fromList([1, 2, 3])),
    ('cut short in its header', Uint8List.sublistView(jpeg, 0, 40)),
  ]) {
    test('a photo $what is gone, rather than handed over to a crop that '
        'cannot open it', () async {
      resolver.data = BytesData(bytes: bytes);
      final c = await container();

      expect(
        await c.read(buddyTaggedPhotoReaderProvider)('alex', _item('p1')),
        gone,
      );
    });
  }

  test('a photo that is not here is gone, and nothing is fetched', () async {
    resolver.data = const UnavailableData(kind: UnavailableKind.notFound);
    final c = await container();

    expect(
      await c.read(buddyTaggedPhotoReaderProvider)('alex', _item('p1')),
      gone,
    );
    expect(downloads, isEmpty);
  });

  test('a photo that arrives while it is waited for is used', () async {
    resolver = _SlowResolver(BytesData(bytes: jpeg));
    final c = await container();

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo?.bytes, jpeg);
  });

  test('a photo still downloading after both waits says so', () async {
    resolver.data = const UnavailableData(kind: UnavailableKind.stillFetching);
    final c = await container();

    expect(await c.read(buddyTaggedPhotoReaderProvider)('alex', _item('p1')), (
      photo: null,
      stillLoading: true,
    ));
  });

  test('so does one still on its way from the media store', () async {
    resolver.data = const UnavailableData(
      kind: UnavailableKind.fromOtherDevice,
    );
    final c = await container([
      mediaStoreProbeResolverProvider.overrideWith(
        (ref) async => _UnstampedStore(
          const UnavailableData(kind: UnavailableKind.stillFetching),
        ),
      ),
    ]);

    expect(
      await c.read(buddyTaggedPhotoReaderProvider)(
        'alex',
        _item('p1').copyWith(contentHash: 'abc'),
      ),
      (photo: null, stillLoading: true),
    );
  });

  test('a photo linked by web address comes from the copy its tile is drawn '
      'from, with no download', () async {
    final url = Uri.parse('https://example.com/sam.jpg');
    resolver.data = NetworkData(url: url);
    final held = Uint8List.fromList([...jpeg, 4]);
    cached[url] = held;
    final c = await container();

    final read = await c.read(buddyTaggedPhotoReaderProvider)(
      'alex',
      _item('p1'),
    );

    expect(read.photo?.bytes, held);
    expect(downloads, isEmpty);
  });

  test('a photo whose tags cannot be read comes without a frame', () async {
    resolver.data = BytesData(bytes: jpeg);
    final c = await container([
      mediaPeopleRepositoryProvider.overrideWithValue(_BrokenPeople()),
    ]);

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo?.bytes, jpeg);
    expect(photo?.startFrame, isNull);
  });

  test("another device's photo is found in the store as its tile finds it, "
      'before its upload stamps have synced', () async {
    resolver.data = const UnavailableData(
      kind: UnavailableKind.fromOtherDevice,
    );
    final c = await container([
      mediaStoreProbeResolverProvider.overrideWith(
        (ref) async => _UnstampedStore(BytesData(bytes: jpeg)),
      ),
    ]);

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1').copyWith(contentHash: 'abc'));

    expect(photo?.bytes, jpeg);
  });

  // Its crop would be a few dozen pixels, saved and synced (issue #5815).
  test('a library photo of which only a thumbnail is kept is gone', () async {
    resolver.data = const UnavailableData(
      kind: UnavailableKind.fromOtherDevice,
    );
    final store = _ThumbnailStore(jpeg);
    addTearDown(store.dispose);
    startStore = () async => MediaStoreRuntime(
      storeId: 's1',
      store: InMemoryMediaObjectStore(),
      resolver: store,
    );
    final c = await container();

    expect(
      await c.read(buddyTaggedPhotoReaderProvider)(
        'alex',
        _item('p1').copyWith(
          sourceType: MediaSourceType.platformGallery,
          contentHash: 'abc',
          remoteThumbUploadedAt: DateTime(2026),
        ),
      ),
      gone,
    );
    expect(store.served, 1);
  });

  test('a file that arrives while it is waited for is read', () async {
    final folder = await Directory.systemTemp.createTemp('tagged_photo');
    addTearDown(() => folder.delete(recursive: true));
    final file = File(p.join(folder.path, 'sam.jpg'));
    await file.writeAsBytes(jpeg);
    resolver = _SlowResolver(FileData(file: file));
    final c = await container();

    final (:photo, stillLoading: _) = await c.read(
      buddyTaggedPhotoReaderProvider,
    )('alex', _item('p1'));

    expect(photo?.bytes, jpeg);
  });

  test('an uploaded photo is gone where no media store is set up', () async {
    final c = await container();

    expect(
      await c.read(buddyTaggedPhotoReaderProvider)(
        'alex',
        _item(
          'p1',
        ).copyWith(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
      ),
      gone,
    );
  });

  test('a photo from a source this build cannot read is gone', () async {
    final c = await container();

    expect(
      await c.read(buddyTaggedPhotoReaderProvider)(
        'alex',
        _item('p1').copyWith(sourceType: MediaSourceType.platformGallery),
      ),
      gone,
    );
  });
}
