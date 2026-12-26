import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../../support/fake_keychain_storage.dart';

/// Analyse on an Immich video (which streams to the player and is never
/// stored here) downloads Immich's playback copy once for the scan, which
/// reads its frames from that file.
void main() {
  final account = ConnectedAccount(
    id: 'im1',
    kind: AccountKind.immich,
    label: 'Immich',
    accountIdentifier: 'https://immich.example.com',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  MediaItem video({String accountId = 'im1', String? name = 'GX015683.MP4'}) =>
      MediaItem(
        id: 'm1',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.serviceConnector,
        connectorAccountId: accountId,
        remoteAssetId: 'asset1',
        originalFilename: name,
        takenAt: DateTime.utc(2026),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  late Directory root;
  late ProviderContainer container;
  final asked = <Uri>[];

  setUp(() async {
    asked.clear();
    root = await Directory.systemTemp.createTemp('immich_scan_reader_');
    final adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        return http.Response.bytes([1, 2, 3, 4], 200);
      }),
    );
    await adapter.saveApiKey('im1', 'key');
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        immichAccountsProvider.overrideWith((ref) async => [account]),
        immichAccountAdapterProvider.overrideWithValue(adapter),
        deviceCapabilitiesProvider.overrideWithValue(
          currentDeviceCapabilities(),
        ),
        scanVideoDownloadsProvider.overrideWithValue(
          ScanVideoDownloads(root: () async => p.join(root.path, 'videos')),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('an Immich video is read from its playback copy, downloaded once '
      'for every chunk of the scan', () async {
    final reader = await container.read(
      videoFileReaderProvider(video()).future,
    );

    expect(reader, isNotNull);
    final first = await reader!((path) => File(path).readAsBytes());
    final ext = await reader((path) async => p.extension(path));

    expect(first, [1, 2, 3, 4]);
    expect(ext, '.mp4');
    expect(asked, hasLength(1));
    expect(asked.single.path, '/api/assets/asset1/video/playback');
  });

  test('a Lightroom video has no reader: only its poster is kept', () async {
    expect(
      await container.read(
        videoFileReaderProvider(video(accountId: 'lr1')).future,
      ),
      isNull,
    );
    expect(asked, isEmpty);
  });

  group("an original's download (issue #6158)", () {
    ServerVideo server(http.Response Function(http.Request) answer) => (
      smaller: Uri.parse('https://nas.example.com/small'),
      original: Uri.parse('https://nas.example.com/original'),
      headersFor: (url) async => {'Cookie': 'sid=${url.path}'},
      client: MockClient((request) async => answer(request)),
    );

    test('asks for the original with its headers', () async {
      late http.Request sent;
      final source = await serverVideoSourceOf(
        server((request) {
          sent = request;
          return http.Response.bytes(
            [1, 2, 3],
            200,
            headers: {'content-type': 'video/quicktime'},
          );
        }),
        VideoVersion.original,
      );
      expect(await source.bytes.expand((b) => b).toList(), [1, 2, 3]);
      expect(source.length, 3);
      expect(source.type, 'video/quicktime');
      expect(sent.url.path, '/original');
      expect(sent.headers['Cookie'], 'sid=/original');
    });

    for (final (why, response) in [
      ('a refusal', http.Response('', 403)),
      (
        'an error sent as JSON',
        http.Response(
          '{"success":false}',
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    ]) {
      test('takes $why for no video', () async {
        await expectLater(
          serverVideoSourceOf(server((_) => response), VideoVersion.original),
          throwsA(isA<http.ClientException>()),
        );
      });
    }
  });

  test('an original answered too late is let go unread (issue #6158)', () {
    fakeAsync((async) {
      final answer = Completer<http.StreamedResponse>();
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      Object? failure;
      unawaited(
        serverVideoSourceOf((
          smaller: Uri.parse('https://nas.example.com/small'),
          original: Uri.parse('https://nas.example.com/original'),
          headersFor: (_) async => const <String, String>{},
          client: MockClient.streaming((_, _) => answer.future),
        ), VideoVersion.original).then<void>(
          (_) {},
          onError: (Object e) => failure = e,
        ),
      );
      async.elapse(const Duration(minutes: 2));
      expect(failure, isA<TimeoutException>());

      answer.complete(http.StreamedResponse(body.stream, 200));
      async.flushMicrotasks();
      expect(cancelled, isTrue);
    });
  });

  test('a reader says whether it reads an original', () async {
    Future<T?> plain<T>(Future<T> Function(String path) read) => read('/a');
    Future<T?> whole<T>(Future<T> Function(String path) read) => read('/b');
    final marked = markOriginalReader(whole);
    expect(readsOriginal(marked), isTrue);
    expect(readsOriginal(plain), isFalse);
    expect(await marked((path) async => path), '/b');
  });
}
