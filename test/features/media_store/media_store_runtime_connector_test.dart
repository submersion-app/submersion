import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/core/services/media_store/store_marker.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/connector_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/pdf_thumb_refresh_sweep.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/fake_path_provider.dart';
import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/test_database.dart';
import '../../support/fake_keychain_storage.dart';

/// Issue #6292: Immich uploads through the real runtime, whose worker is
/// built over the connector resolver of the moment.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final jpeg = img.encodeJpg(img.Image(width: 8, height: 8));
  final account = ConnectedAccount(
    id: 'im1',
    kind: AccountKind.immich,
    label: 'Immich',
    accountIdentifier: 'https://immich.example.com',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  late Directory support;
  late LocalCacheDatabase cacheDb;
  late InMemoryMediaObjectStore store;
  late MediaTransferQueueRepository queue;
  late MediaRepository mediaRepository;
  late ProviderContainer container;

  /// What the server was asked for, and the answer it holds back.
  late List<String> asked;
  Completer<void>? serverHold;

  /// The accounts, held back until a test lets them load, or failing.
  Completer<void>? accountsHold;
  late bool accountsFail;
  late bool lightroomFails;

  setUp(() async {
    await setUpTestDatabase();
    support = await Directory.systemTemp.createTemp('runtime_connector');
    useFakePathProvider(_FakePathProvider(support.path));
    resetCacheLocationForTesting();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    LocalCacheDatabaseService.instance.setTestDatabase(cacheDb);
    SharedPreferences.setMockInitialValues({
      MediaStoreAttachState.storeIdKey: 'store-1',
      PdfThumbRefreshSweep.doneFlagKey: true,
    });
    final prefs = await SharedPreferences.getInstance();
    store = InMemoryMediaObjectStore();
    store.objects[StoreKeys.markerKey] = utf8.encode(
      jsonEncode(
        const StoreMarker(
          storeId: 'store-1',
          formatVersion: 1,
          createdAt: '',
        ).toJson(),
      ),
    );
    asked = [];
    serverHold = null;
    accountsHold = null;
    accountsFail = false;
    lightroomFails = false;
    final adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient((request) async {
        asked.add(request.url.path);
        await serverHold?.future;
        return http.Response.bytes(jpeg, 200);
      }),
    );
    await adapter.saveApiKey('im1', 'key');
    queue = MediaTransferQueueRepository();
    mediaRepository = MediaRepository();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        mediaStoreAttachStateProvider.overrideWithValue(
          MediaStoreAttachState(prefs: prefs),
        ),
        attachedMediaObjectStoreProvider.overrideWith((ref) async => store),
        networkStatusServiceProvider.overrideWithValue(_Online()),
        connectorAccountsWaitProvider.overrideWithValue(
          const Duration(milliseconds: 500),
        ),
        lightroomAccountProvider.overrideWith((ref) async {
          if (lightroomFails) throw StateError('locked');
          return null;
        }),
        immichAccountsProvider.overrideWith((ref) async {
          await accountsHold?.future;
          if (accountsFail) throw StateError('locked');
          return [account];
        }),
        immichAccountAdapterProvider.overrideWithValue(adapter),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await pumpEventQueue();
    await cacheDb.close();
    LocalCacheDatabaseService.instance.resetForTesting();
    resetCacheLocationForTesting();
    await deleteTempDir(support);
    await tearDownTestDatabase();
  });

  Future<void> enqueue(String id) async {
    await mediaRepository.createMedia(
      MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.serviceConnector,
        connectorAccountId: 'im1',
        remoteAssetId: 'a$id',
        takenAt: DateTime.utc(2026),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await queue.enqueueUpload(mediaId: id);
  }

  Future<void> enqueueLocal(String id) async {
    final file = File(p.join(support.path, '$id.jpg'));
    await file.writeAsBytes(jpeg);
    await mediaRepository.createMedia(
      MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        localPath: file.path,
        originalFilename: '$id.jpg',
        takenAt: DateTime.utc(2026),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await queue.enqueueUpload(mediaId: id);
  }

  Future<String> stateOf(String id) async =>
      (await queue.allForTesting()).singleWhere((r) => r.mediaId == id).state;

  Future<void> waitUntil(FutureOr<bool> Function() condition) async {
    for (var i = 0; i < 400; i++) {
      if (await condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail(
      'timed out; rows: ${[for (final r in await queue.allForTesting()) '${r.mediaId} ${r.state} ${r.attempts} ${r.errorMessage}']}',
    );
  }

  Future<void> expectAllBackedUp(List<String> ids) async {
    await waitUntil(
      () async =>
          (await queue.allForTesting()).every((row) => row.state == 'done'),
    );
    for (final row in await queue.allForTesting()) {
      expect(row.attempts, 0, reason: '${row.mediaId} failed an attempt');
    }
    for (final id in ids) {
      final item = await mediaRepository.getMediaById(id);
      expect(item!.remoteThumbUploadedAt, isNotNull, reason: '$id backed up');
    }
  }

  test('uploads carry on when the accounts refresh mid-drain', () async {
    final ids = [for (var i = 1; i <= 5; i++) 'm$i'];
    for (final id in ids) {
      await enqueue(id);
    }
    await container.read(immichSignedInIdsProvider.future);
    await container.read(lightroomAccountProvider.future);
    serverHold = Completer<void>();
    // A page showing the store keeps the runtime listened to, so an account
    // refresh rebuilds it on the spot.
    final sub = container.listen(mediaStoreRuntimeProvider, (_, _) {});
    addTearDown(sub.close);
    await waitUntil(() => asked.isNotEmpty);

    // A sync that touched the accounts.
    container.invalidate(immichAccountsProvider);
    await container.read(immichSignedInIdsProvider.future);
    await container.pump();
    serverHold!.complete();

    await expectAllBackedUp(ids);
  });

  // The launch resume only reads the runtime. Riverpod then disposes it when
  // the accounts change and builds no other until someone asks, so a worker
  // that stops there needs the queue resumed for it.
  test('uploads carry on when nothing listens to the runtime', () async {
    final ids = [for (var i = 1; i <= 5; i++) 'm$i'];
    for (final id in ids) {
      await enqueue(id);
    }
    serverHold = Completer<void>();
    await container.read(mediaTransferResumeProvider)();
    await waitUntil(() => asked.isNotEmpty);

    container.invalidate(immichAccountsProvider);
    await container.pump();
    serverHold!.complete();

    await expectAllBackedUp(ids);
  });

  // At launch the queue resumes before anything has read the accounts, and
  // a worker built over a resolver that knows none calls every connector
  // row ineligible and finishes it unsent.
  test('a queue resumed before the accounts load loses no photo', () async {
    await enqueue('m1');
    accountsHold = Completer<void>();

    final resumed = container.read(mediaTransferResumeProvider)();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    accountsHold!.complete();
    await resumed;

    await expectAllBackedUp(['m1']);
  });

  // Accounts that cannot be read (a keychain still locked) say nothing about
  // the photo, so it waits without spending an attempt.
  test('a photo waits while the accounts cannot be read', () async {
    await enqueue('m1');
    accountsFail = true;

    await container.read(mediaTransferResumeProvider)();
    await waitUntil(
      () async => (await queue.allForTesting()).single.nextAttemptAt != null,
    );

    final row = (await queue.allForTesting()).single;
    expect(row.state, 'pending');
    expect(row.attempts, 0);
    expect(asked, isEmpty);
  });

  // Only the connector rows need the accounts.
  test('other photos still go out while the accounts cannot be read', () async {
    await enqueue('m1');
    await enqueueLocal('local');
    accountsFail = true;

    await container.read(mediaTransferResumeProvider)();

    await waitUntil(() async => await stateOf('local') == 'done');
    final item = await mediaRepository.getMediaById('local');
    expect(item!.remoteUploadedAt, isNotNull);
    expect(await stateOf('m1'), 'pending');
  });

  // The drain takes one row at a time, so a wait per connector row adds up:
  // a dozen here outlast [waitUntil], where one wait does not.
  test('accounts that never load hold a drain up once', () async {
    for (var i = 1; i <= 12; i++) {
      await enqueue('m$i');
    }
    await enqueueLocal('local');
    accountsHold = Completer<void>();

    await container.read(mediaTransferResumeProvider)();

    await waitUntil(() async => await stateOf('local') == 'done');
    expect(await stateOf('m1'), 'pending');
    accountsHold!.complete();
  });

  /// Waits for the only row to be deferred, then makes it due again: its
  /// ten minutes are up.
  Future<void> deferredThenDue() async {
    await waitUntil(
      () async => (await queue.allForTesting()).single.nextAttemptAt != null,
    );
    await queue.retry((await queue.allForTesting()).single.id);
  }

  // Nothing listens to the runtime, so accounts that load later rebuild
  // nothing: the worker has to ask again.
  test('a waiting photo is sent once the accounts can be read', () async {
    await enqueue('m1');
    accountsFail = true;
    await container.read(mediaTransferResumeProvider)();
    final runtime = await container.read(mediaStoreRuntimeProvider.future);
    await deferredThenDue();

    accountsFail = false;
    container.invalidate(immichAccountsProvider);
    await runtime!.worker!.drain();

    await expectAllBackedUp(['m1']);
  });

  // Riverpod gives up on a failing provider after some tries, and then
  // nothing reads the accounts again: a keychain that stayed locked that long.
  test('a waiting photo is sent after the retries ran out', () async {
    await enqueue('m1');
    accountsFail = true;
    await container.read(mediaTransferResumeProvider)();
    final runtime = await container.read(mediaStoreRuntimeProvider.future);
    await deferredThenDue();

    accountsFail = false;
    await runtime!.worker!.drain();

    await expectAllBackedUp(['m1']);
  });

  // No Lightroom account reads as null both before and after it loads, so
  // the resolver, and the runtime over it, see no change.
  test('a photo goes out once a missing Lightroom account loads', () async {
    await enqueue('m1');
    lightroomFails = true;
    final sub = container.listen(mediaStoreRuntimeProvider, (_, _) {});
    addTearDown(sub.close);
    final runtime = await container.read(mediaStoreRuntimeProvider.future);
    await deferredThenDue();

    lightroomFails = false;
    container.invalidate(lightroomAccountProvider);
    await container.read(lightroomAccountProvider.future);
    await runtime!.worker!.drain();

    await expectAllBackedUp(['m1']);
  });
}

class _Online implements NetworkStatusService {
  @override
  Future<NetworkKind> current() async => NetworkKind.unmetered;

  @override
  Stream<NetworkKind> get changes => const Stream.empty();
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationCachePath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}
