import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/lightroom/adobe_ims_auth_manager.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/resolvers/connector_media_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// Records the renditions asked of Lightroom.
class _FakeLightroom extends LightroomApiClient {
  _FakeLightroom() : super(auth: AdobeImsAuthManager());

  final sizes = <String>[];

  @override
  Future<Uint8List> getRendition({
    required String catalogId,
    required String assetId,
    required String size,
  }) async {
    sizes.add(size);
    return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 9]);
  }
}

void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore cache;
  late _FakeLightroom lightroom;

  final preview = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
  final small = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 4]);
  final original = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 7, 7, 7, 7]);

  /// Immich requests, as `path?size`; [status] answers each.
  late List<String> requests;
  late int status;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('cmr_immich_test');
    cache = MediaCacheStore(database: db, root: root);
    lightroom = _FakeLightroom();
    requests = [];
    status = 200;
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  ImmichApiClient immichClient() => ImmichApiClient(
    'https://photos.example.com',
    'test-key',
    client: MockClient((request) async {
      final size = request.url.queryParameters['size'];
      requests.add('${request.url.path}?$size');
      if (status != 200) return http.Response('', status);
      if (request.url.path.endsWith('/original')) {
        return http.Response.bytes(original, 200);
      }
      return http.Response.bytes(size == 'preview' ? preview : small, 200);
    }),
  );

  ConnectorMediaResolver resolver({
    Set<String> signedIn = const {'immich1'},
    MediaCacheStore? withCache,
  }) => ConnectorMediaResolver(
    lightroomAccountId: 'lr1',
    apiClient: () async => lightroom,
    catalogId: () async => 'cat1',
    cache: () async => withCache,
    immichAccountIds: const {'immich1'},
    immichSignedInIds: signedIn,
    immichClient: (id) async => id == 'immich1' ? immichClient() : null,
  );

  MediaItem row({
    String? accountId = 'immich1',
    MediaType mediaType = MediaType.photo,
    String? contentHash,
  }) => MediaItem(
    id: 'm1',
    mediaType: mediaType,
    sourceType: MediaSourceType.serviceConnector,
    connectorAccountId: accountId,
    remoteAssetId: 'asset1',
    contentHash: contentHash,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('a legacy row with no account reads Lightroom', () async {
    final r = resolver(signedIn: const {});
    final legacy = row(accountId: null);
    expect(r.canResolveOnThisDevice(legacy), isTrue);
    expect(await r.resolve(legacy), isA<BytesData>());
    expect(lightroom.sizes, ['2048']);
    expect(requests, isEmpty);
  });

  test('a row of the Lightroom account reads Lightroom', () async {
    await resolver().resolve(row(accountId: 'lr1'));
    expect(lightroom.sizes, ['2048']);
    expect(requests, isEmpty);
  });

  test('a row of an unknown account (an Immich account removed, or not '
      'loaded yet) is not read, and never from Lightroom', () async {
    final r = resolver();
    final unknown = row(accountId: 'gone1');
    expect(r.canResolveOnThisDevice(unknown), isFalse);
    final data = await r.resolve(unknown);
    expect((data as UnavailableData).kind, UnavailableKind.signInRequired);
    final tile = await r.resolveTileThumbnail(
      unknown,
      target: const Size(200, 200),
    );
    expect((tile as UnavailableData).kind, UnavailableKind.signInRequired);
    expect(await r.verify(unknown), VerifyResult.unauthenticated);
    expect(lightroom.sizes, isEmpty);
    expect(requests, isEmpty);
  });

  test('an Immich row declines on a device without its key', () async {
    final r = resolver(signedIn: const {});
    expect(r.canResolveOnThisDevice(row()), isFalse);
    final data = await r.resolve(row());
    expect((data as UnavailableData).kind, UnavailableKind.signInRequired);
    expect(await r.verify(row()), VerifyResult.unauthenticated);
    expect(requests, isEmpty);
    expect(lightroom.sizes, isEmpty);
  });

  test('an Immich row resolves to the preview bytes', () async {
    final r = resolver();
    expect(r.canResolveOnThisDevice(row()), isTrue);
    final data = await r.resolve(row());
    expect((data as BytesData).bytes, preview);
    expect(data.isPoster, isFalse);
    expect(requests, ['/api/assets/asset1/thumbnail?preview']);
    expect(lightroom.sizes, isEmpty);
  });

  test('the upload thumbnail is the preview, the grid tile the small '
      'thumbnail', () async {
    final r = resolver();
    final thumb = await r.resolveThumbnail(row(), target: const Size(512, 512));
    expect((thumb as BytesData).bytes, preview);
    final tile = await r.resolveTileThumbnail(
      row(),
      target: const Size(200, 200),
    );
    expect((tile as BytesData).bytes, small);
    expect(requests, [
      '/api/assets/asset1/thumbnail?preview',
      '/api/assets/asset1/thumbnail?thumbnail',
    ]);
  });

  test(
    'the grid thumbnail never enters the cache under the row\'s hash',
    () async {
      // The hash is the preview's: the store thumb is derived from it.
      final staged = File(p.join(root.path, 'probe'))
        ..writeAsBytesSync(preview);
      final hash = (await sha256OfFile(staged)).hash;
      final r = resolver(withCache: cache);

      final tile = await r.resolveTileThumbnail(
        row(contentHash: hash),
        target: const Size(200, 200),
      );
      expect((tile as BytesData).bytes, small);
      expect(await cache.peekThumb(hash), isNull);
      expect(await cache.get(hash, MediaCacheKind.thumb), isNull);
    },
  );

  test('a video preview is its poster', () async {
    final data = await resolver().resolve(row(mediaType: MediaType.video));
    expect((data as BytesData).isPoster, isTrue);
  });

  test('a preview matching contentHash is cached and served again from '
      'the cache', () async {
    final staged = File(p.join(root.path, 'probe'))..writeAsBytesSync(preview);
    final hash = (await sha256OfFile(staged)).hash;
    final r = resolver(withCache: cache);

    expect(await r.resolve(row(contentHash: hash)), isA<FileData>());
    final again = await r.resolve(row(contentHash: hash));
    expect((again as FileData).servedFrom, ServedFrom.connectorCache);
    expect(requests, hasLength(1));
  });

  test('a rejected key asks for sign-in, other failures are network '
      'errors', () async {
    status = 401;
    final rejected = await resolver().resolve(row());
    expect((rejected as UnavailableData).kind, UnavailableKind.signInRequired);

    status = 500;
    final failed = await resolver().resolve(row());
    expect((failed as UnavailableData).kind, UnavailableKind.networkError);
  });

  group('resolveOriginal', () {
    test(
      'an Immich photo fetches its original, past a cached preview',
      () async {
        final staged = File(p.join(root.path, 'probe'))
          ..writeAsBytesSync(preview);
        final hash = (await sha256OfFile(staged)).hash;
        final r = resolver(withCache: cache);
        // The preview is in the cache under the row's hash.
        expect(await r.resolve(row(contentHash: hash)), isA<FileData>());

        final data = await r.resolveOriginal(row(contentHash: hash));

        expect((data as BytesData).bytes, original);
        expect(data.isPoster, isFalse);
        expect(requests.last, '/api/assets/asset1/original?null');
        // The original never enters the cache, which keys the preview.
        final again = await r.resolve(row(contentHash: hash));
        expect((again as FileData).servedFrom, ServedFrom.connectorCache);
      },
    );

    test('an Immich video keeps its poster', () async {
      final data = await resolver().resolveOriginal(
        row(mediaType: MediaType.video),
      );

      expect((data as BytesData).isPoster, isTrue);
      expect(requests.single, '/api/assets/asset1/thumbnail?preview');
    });

    test('a Lightroom row gets its rendition', () async {
      final data = await resolver().resolveOriginal(row(accountId: 'lr1'));

      expect(data, isA<BytesData>());
      expect(lightroom.sizes, ['2048']);
      expect(requests, isEmpty);
    });

    test('without the key here it asks for sign-in', () async {
      final data = await resolver(signedIn: const {}).resolveOriginal(row());

      expect((data as UnavailableData).kind, UnavailableKind.signInRequired);
    });
  });
}
