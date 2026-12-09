import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/data/resolvers/connector_media_resolver.dart';
import 'package:submersion/features/media/data/resolvers/immich_media_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

void main() {
  final api = ImmichApi(
    client: MockClient((_) async => http.Response('', 404)),
    settings: const ImmichSettings(
      serverUrl: 'https://immich.example',
      apiKey: 'REPLACE_ME',
    ),
  );
  final item = immichMediaItem(
    ImmichAsset(id: 'a1', takenAt: DateTime.utc(2026, 5, 1), isVideo: false),
    api,
  );

  ConnectorMediaResolver connector({ImmichApi? immich}) =>
      ConnectorMediaResolver(
        hasLightroomAccount: false,
        apiClient: () async => null,
        catalogId: () async => null,
        cache: () async => null,
        immich: ImmichMediaResolver(() => immich),
      );

  test('an Immich item resolves through Immich with the key header', () async {
    final resolver = connector(immich: api);

    expect(resolver.canResolveOnThisDevice(item), isTrue);
    final thumb = await resolver.resolveThumbnail(
      item,
      target: const Size.square(200),
    );
    expect(thumb, isA<NetworkData>());
    thumb as NetworkData;
    expect(
      thumb.url.toString(),
      contains('/assets/a1/thumbnail?size=thumbnail'),
    );
    expect(thumb.headers['x-api-key'], 'REPLACE_ME');

    final large =
        await resolver.resolveThumbnail(item, target: const Size.square(600))
            as NetworkData;
    expect(large.url.queryParameters['size'], 'preview');
  });

  test('without a server an Immich item is unavailable', () async {
    final resolver = connector();

    expect(resolver.canResolveOnThisDevice(item), isFalse);
    expect(await resolver.resolve(item), isA<UnavailableData>());
  });
}
