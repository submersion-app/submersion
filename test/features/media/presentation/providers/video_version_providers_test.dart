import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';

import '../../../../support/fake_keychain_storage.dart';

const _server = 'https://immich.example.test';
final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;

class _Credentials extends Fake implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => {'Cookie': 'sid=1'};
}

MediaItem _immich({MediaType type = MediaType.video, String account = 'im1'}) =>
    MediaItem(
      id: 'm1',
      mediaType: type,
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: account,
      remoteAssetId: 'asset-1',
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

MediaItem _network(String url, {String? localPath}) => MediaItem(
  id: 'm2',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.manifestEntry,
  url: url,
  localPath: localPath,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// Gives [serverVideoOf] and [playVersionOf] a [Ref] to read with.
final _serverVideo = FutureProvider.family<ServerVideo?, MediaItem>(
  serverVideoOf,
);
final _version = FutureProvider.family<VideoVersion, MediaItem>(playVersionOf);

/// Both versions of a server video, how long they are and which plays
/// (issue #6158).
void main() {
  late ImmichAccountAdapter adapter;
  late List<http.BaseRequest> requests;
  late Map<String, http.Response Function()> answers;
  var networkChecks = 0;

  final stream = _link.streamUri(id: 7, cacheKey: '7_1').toString();

  setUp(() async {
    requests = [];
    answers = {};
    networkChecks = 0;
    adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient((request) async {
        requests.add(request);
        for (final MapEntry(:key, :value) in answers.entries) {
          if (request.url.path.endsWith(key)) return value();
        }
        return http.Response('', 500);
      }),
    );
    await adapter.saveApiKey('im1', 'key');
  });

  http.Response sized(int length) => http.Response.bytes(
    [0],
    206,
    headers: {'content-range': 'bytes 0-0/$length'},
  );

  ProviderContainer container({
    PlayOriginals setting = PlayOriginals.never,
    NetworkKind network = NetworkKind.unmetered,
    DeviceCapabilities? capabilities,
  }) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(
          capabilities ?? currentDeviceCapabilities(),
        ),
        immichAccountsProvider.overrideWith(
          (ref) async => [
            for (final id in ['im1', 'locked'])
              ConnectedAccount(
                id: id,
                kind: AccountKind.immich,
                label: 'Immich',
                accountIdentifier: _server,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              ),
          ],
        ),
        immichAccountAdapterProvider.overrideWithValue(adapter),
        networkCredentialsServiceProvider.overrideWithValue(_Credentials()),
        httpClientProvider.overrideWithValue(
          MockClient((request) async {
            requests.add(request);
            return sized(
              request.url.queryParameters['api'] == 'SYNO.Foto.Streaming'
                  ? 10
                  : 30,
            );
          }),
        ),
        playOriginalsProvider.overrideWith(
          (ref) => PlayOriginalsNotifier.unstored(setting),
        ),
        networkStatusProvider.overrideWithValue(() async {
          networkChecks++;
          return network;
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('serverVideoOf', () {
    test('gives both addresses of an Immich video, with its key', () async {
      final video = await container().read(_serverVideo(_immich()).future);
      expect(
        video!.smaller,
        Uri.parse('$_server/api/assets/asset-1/video/playback'),
      );
      expect(video.original, Uri.parse('$_server/api/assets/asset-1/original'));
      expect(await video.headersFor(video.original), {'x-api-key': 'key'});
    });

    test('gives both of a Synology conversion, with its cookie', () async {
      final video = await container().read(
        _serverVideo(_network(stream)).future,
      );
      expect(video!.smaller, Uri.parse(stream));
      expect(video.original, _link.originalUri(id: 7, cacheKey: '7_1'));
      expect(await video.headersFor(video.original), {'Cookie': 'sid=1'});
    });

    test('is null where there is nothing to choose', () async {
      final c = container();
      final viewOnly = _link
          .streamUri(id: 7, cacheKey: '7_1', downloadsAllowed: false)
          .toString();
      for (final (item, why) in [
        (_immich(type: MediaType.photo), 'a photo'),
        (_immich(account: 'locked'), 'no key here'),
        (_immich(account: 'lightroom'), 'another service'),
        (_network('https://example.com/a.mp4'), 'a plain link'),
        (_network(viewOnly), 'downloads off'),
        (_network(stream, localPath: '/v.mp4'), 'linked to a file here'),
      ]) {
        expect(await c.read(_serverVideo(item).future), isNull, reason: why);
      }
    });

    test('is null in a browser', () async {
      final c = container(capabilities: DeviceCapabilities.web);
      expect(await c.read(_serverVideo(_immich()).future), isNull);
      expect(await c.read(_serverVideo(_network(stream)).future), isNull);
    });
  });

  group('the sizes', () {
    test('are asked once a session, over many openings', () async {
      answers = {'/playback': () => sized(10), '/original': () => sized(30)};
      final c = container();
      for (var i = 0; i < 2; i++) {
        final open = c.listen(videoVersionSizesProvider(_immich()), (_, _) {});
        expect(
          await c.read(videoVersionSizesProvider(_immich()).future),
          const VideoVersionSizes(smaller: 10, original: 30),
        );
        open.close();
        await Future<void>.delayed(Duration.zero);
      }
      expect(requests, hasLength(2));
    });

    test('that were not given are asked again', () async {
      answers = {'/playback': () => sized(10)};
      final c = container();
      Future<VideoVersionSizes?> once() async {
        final open = c.listen(videoVersionSizesProvider(_immich()), (_, _) {});
        final sizes = await c.read(videoVersionSizesProvider(_immich()).future);
        open.close();
        await Future<void>.delayed(Duration.zero);
        return sizes;
      }

      expect(await once(), const VideoVersionSizes(smaller: 10));
      answers['/original'] = () => sized(30);
      expect(await once(), const VideoVersionSizes(smaller: 10, original: 30));
      expect(requests, hasLength(3));
    });

    test('say when the key may not download the original', () async {
      answers = {
        '/playback': () => sized(10),
        '/original': () => http.Response('', 403),
      };
      final sizes = await container().read(
        videoVersionSizesProvider(_immich()).future,
      );
      expect(sizes!.offersChoice, isFalse);
    });

    test('are read from a share too, and not for other videos', () async {
      final c = container();
      expect(
        await c.read(videoVersionSizesProvider(_network(stream)).future),
        const VideoVersionSizes(smaller: 10, original: 30),
      );
      requests.clear();
      expect(
        await c.read(
          videoVersionSizesProvider(
            _network('https://example.com/a.mp4'),
          ).future,
        ),
        isNull,
      );
      expect(requests, isEmpty);
    });
  });

  group('the version that plays', () {
    test('at "Never" asks neither the network nor the server', () async {
      final c = container();
      expect(await c.read(_version(_immich()).future), VideoVersion.smaller);
      expect(networkChecks, 0);
      expect(requests, isEmpty);
    });

    test('follows the network at "On Wi-Fi"', () async {
      expect(
        await container(
          setting: PlayOriginals.onWifi,
        ).read(_version(_immich()).future),
        VideoVersion.original,
      );
      expect(
        await container(
          setting: PlayOriginals.onWifi,
          network: NetworkKind.cellular,
        ).read(_version(_immich()).future),
        VideoVersion.smaller,
      );
    });

    test('is the one chosen by hand, and follows a new choice', () async {
      final c = container(setting: PlayOriginals.always);
      final item = _immich();
      final watching = c.listen(chosenVideoVersionProvider('m1'), (_, _) {});
      addTearDown(watching.close);
      final open = c.listen(_version(item), (_, _) {});
      addTearDown(open.close);
      expect(await c.read(_version(item).future), VideoVersion.original);
      c.read(chosenVideoVersionProvider('m1').notifier).state =
          VideoVersion.smaller;
      expect(await c.read(_version(item).future), VideoVersion.smaller);
    });
  });

  test('a choice ends with its viewer', () async {
    final c = container();
    final viewer = c.listen(chosenVideoVersionProvider('m1'), (_, _) {});
    c.read(chosenVideoVersionProvider('m1').notifier).state =
        VideoVersion.original;
    expect(c.read(chosenVideoVersionProvider('m1')), VideoVersion.original);

    // The viewer closes: nothing watches the choice any more.
    viewer.close();
    await c.pump();

    expect(c.read(chosenVideoVersionProvider('m1')), isNull);
  });

  // Such a video played before there was a choice, and has to still.
  for (final setting in PlayOriginals.values) {
    test('a lookup of the versions that fails plays the smaller copy, with '
        'the default at ${setting.name}', () async {
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          networkCredentialsServiceProvider.overrideWith(
            (ref) => throw StateError('no logbook'),
          ),
          networkKindProvider.overrideWithValue(
            () async => NetworkKind.unmetered,
          ),
          playOriginalsProvider.overrideWith(
            (ref) => PlayOriginalsNotifier.unstored(setting),
          ),
        ],
      );
      addTearDown(c.dispose);
      expect(
        await c.read(_version(_network(stream)).future),
        VideoVersion.smaller,
      );
    });
  }
}
