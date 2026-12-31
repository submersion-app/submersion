import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../media_store/support/fake_local_file_resolver.dart';

class _NoCredentials implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What species ID reads for a photo: a file here, the viewer's bytes, or
/// a photo on the network fetched for it (issue #5147).
void main() {
  late List<Uri> fetched;

  final manifestPhoto = MediaItem(
    id: 'm1',
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.manifestEntry,
    url: 'https://nas.example/photo.jpg',
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  final probe = FutureProvider.family<IdentificationImage?, MediaItem>(
    (ref, item) => identificationImageOf(ref, item),
  );

  ProviderContainer container({
    ResolvedAssetResult viewer = const ResolvedAssetResult(
      status: ResolutionStatus.unavailable,
    ),
    http.Response? answer,
  }) {
    final c = ProviderContainer(
      overrides: [
        mediaBytesProvider.overrideWith((ref, item) async => viewer),
        networkUrlResolverProvider.overrideWithValue(
          NetworkUrlResolver(
            client: MockClient((request) async {
              fetched.add(request.url);
              return answer ??
                  http.Response.bytes(
                    const [7, 7, 7],
                    200,
                    headers: {'content-type': 'image/jpeg'},
                  );
            }),
            credentials: _NoCredentials(),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() => fetched = []);

  test('a manifest photo the viewer has no bytes for is fetched from its '
      'URL', () async {
    final image = await container().read(probe(manifestPhoto).future);

    expect(image!.bytes, [7, 7, 7]);
    expect(fetched, [Uri.parse('https://nas.example/photo.jpg')]);
  });

  test('bytes the viewer already holds are used, nothing fetched', () async {
    final image = await container(
      viewer: ResolvedAssetResult(
        bytes: Uint8List.fromList(const [1, 2]),
        status: ResolutionStatus.resolved,
      ),
    ).read(probe(manifestPhoto).future);

    expect(image!.bytes, [1, 2]);
    expect(fetched, isEmpty);
  });

  group('a photo read for a run over many', () {
    final photo = MediaItem(
      id: 'p1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.localFile,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final runProbe = FutureProvider.family<IdentificationImage?, MediaItem>(
      (ref, item) => identificationImageOf(ref, item, keepBytes: false),
    );

    ProviderContainer reading() {
      final c = ProviderContainer(
        overrides: [
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              MediaSourceType.localFile: FakeLocalFileResolver()
                ..data = BytesData(bytes: Uint8List.fromList(const [3, 4])),
            }),
          ),
          mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    // The viewer's reader holds each file for half a minute, which over a
    // run is every photo of that half minute at once.
    test('is not kept in memory by the viewer\'s reader', () async {
      final c = reading();
      final image = await c.read(runProbe(photo).future);
      expect(image!.bytes, [3, 4]);
      expect(c.exists(mediaBytesProvider(photo)), isFalse);
    });

    test('uses the bytes the viewer holds already', () async {
      final c = reading();
      final held = await c.read(mediaBytesProvider(photo).future);
      final image = await c.read(runProbe(photo).future);
      expect(image!.bytes, same(held.bytes));
    });
  });

  test('a fetch the server refuses reads as nothing to read', () async {
    final image = await container(
      answer: http.Response('', 404),
    ).read(probe(manifestPhoto).future);

    expect(image, isNull);
  });

  test('a photo with nothing here and no URL reads as nothing', () async {
    final image = await container().read(
      probe(
        MediaItem(
          id: 'p1',
          mediaType: MediaType.photo,
          localPath: '/nowhere/gone.jpg',
          takenAt: DateTime.utc(2026),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ).future,
    );

    expect(image, isNull);
    expect(fetched, isEmpty);
  });
}
