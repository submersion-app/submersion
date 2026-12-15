import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/connector_video_share.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';

import '../../../../helpers/fake_path_provider.dart';
import '../../../../helpers/temp_dir.dart';
import '../../../../support/fake_keychain_storage.dart';

/// The temporary folder in [path].
class _TempPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TempPathProvider(this.path);

  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

MediaItem _video(String? name) => MediaItem(
  id: 'm1',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.serviceConnector,
  connectorAccountId: 'immich1',
  remoteAssetId: 'a1',
  originalFilename: name,
  takenAt: DateTime.utc(2026, 7, 1),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

void main() {
  group('connectorVideoShareName', () {
    // The corrected copy is written to the share folder as
    // setExtension(shareFilename, '.mp4'); the download must never be that
    // file, or the encoder would read and write one file.
    for (final name in ['VID_1.mp4', 'GOPR0001.MP4', 'clip.mov', null]) {
      test('keeps the name of $name apart from its corrected copy', () {
        final item = _video(name);
        final download = connectorVideoShareName(item);
        final corrected = p.setExtension(item.shareFilename, '.mp4');

        expect(p.basename(download), item.shareFilename);
        expect(download.toLowerCase(), isNot(corrected.toLowerCase()));
        expect(p.dirname(download), isNot('.'));
      });
    }
  });

  test('isConnectorVideo is a photo service video only', () {
    expect(isConnectorVideo(_video('a.mp4')), isTrue);
    expect(
      isConnectorVideo(
        _video('a.mp4').copyWith(sourceType: MediaSourceType.localFile),
      ),
      isFalse,
    );
  });

  /// The share provider over an Immich server whose every original is
  /// [send]'s answer, and the temporary folder it downloads into.
  Future<({ConnectorVideoShare share, Directory temp})> shareFrom(
    Future<http.StreamedResponse> Function() send,
  ) async {
    final temp = await Directory.systemTemp.createTemp('connector_share_');
    addTearDown(() => deleteTempDir(temp));
    useFakePathProvider(_TempPathProvider(temp.path));
    final adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient.streaming((request, _) => send()),
    );
    await adapter.saveApiKey('immich1', 'test-key');
    final account = ConnectedAccount(
      id: 'immich1',
      kind: AccountKind.immich,
      label: 'immich.example.test',
      accountIdentifier: 'https://immich.example.test',
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 1),
    );
    final container = ProviderContainer(
      overrides: [
        immichAccountsProvider.overrideWith((ref) async => [account]),
        immichAccountAdapterProvider.overrideWithValue(adapter),
      ],
    );
    addTearDown(container.dispose);
    return (share: container.read(connectorVideoShareProvider), temp: temp);
  }

  test('two shares of one video at once each get the whole file', () async {
    // Both downloads are under way before either receives a byte.
    var started = 0;
    final both = Completer<void>();
    final (:share, temp: _) = await shareFrom(() async {
      if (++started == 2) both.complete();
      await both.future;
      return http.StreamedResponse(
        Stream.fromIterable([
          [1, 2, 3],
          [4, 5, 6],
        ]),
        200,
      );
    });
    final item = _video('VID_1.mp4');

    final files = await Future.wait([share(item), share(item)]);

    for (final file in files) {
      expect(await file!.readAsBytes(), [1, 2, 3, 4, 5, 6]);
    }
  });

  // A long clip's original takes minutes: the diver's Cancel stops it.
  test('a download the diver stops answers null and leaves no file', () async {
    final body = StreamController<List<int>>();
    addTearDown(body.close);
    final answered = Completer<void>();
    final (:share, :temp) = await shareFrom(() async {
      answered.complete();
      return http.StreamedResponse(body.stream, 200);
    });
    final stop = Completer<void>();
    body.add([1, 2, 3]);

    final download = share(_video('VID_1.mp4'), cancelled: stop.future);
    await answered.future;
    stop.complete();

    expect(await download, isNull);
    final left = Directory(
      p.join(temp.path, 'share', 'm1'),
    ).listSync(recursive: true).whereType<File>();
    expect(left, isEmpty);
  });

  // Where a rename cannot replace a file (Windows, a target another share
  // holds open), the share that finished second must still go out.
  group('settleShareDownload', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('connector_settle_');
      addTearDown(() => deleteTempDir(temp));
    });

    Future<File> refused(File part, String to) async =>
        throw FileSystemException('Cannot rename over an open file', to);

    test('a rename refused because another share completed the file uses '
        'that file, and drops its own part', () async {
      final target = File(p.join(temp.path, 'VID_1.mp4'))
        ..writeAsBytesSync([1, 2, 3]);
      final part = File(p.join(temp.path, 'VID_1.mp4.x.part'))
        ..writeAsBytesSync([1, 2, 3]);

      final settled = await settleShareDownload(part, target, rename: refused);

      expect(settled.path, target.path);
      expect(part.existsSync(), isFalse);
    });

    test('a rename refused with no complete file there still fails', () async {
      final target = File(p.join(temp.path, 'VID_1.mp4'));
      final part = File(p.join(temp.path, 'VID_1.mp4.x.part'))
        ..writeAsBytesSync([1, 2, 3]);

      await expectLater(
        settleShareDownload(part, target, rename: refused),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('a rename that works moves the part into place', () async {
      final target = File(p.join(temp.path, 'VID_1.mp4'));
      final part = File(p.join(temp.path, 'VID_1.mp4.x.part'))
        ..writeAsBytesSync([4, 5]);

      final settled = await settleShareDownload(part, target);

      expect(await settled.readAsBytes(), [4, 5]);
      expect(part.existsSync(), isFalse);
    });
  });
}
