import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/changeset_log/publish_state_store.dart';
import 'package:submersion/core/services/sync/established_provider_store.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/synced_google_project.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/providers/synced_google_project_provider.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../../../support/fake_keychain_storage.dart';

/// Drive, as far as the sync bookkeeping is concerned.
class _DriveFake extends FakeCloudStorageProvider {
  @override
  String get providerId => 'googledrive';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  Future<ProviderContainer> makeContainer() async {
    final prefs = await SharedPreferences.getInstance();
    final cloud = FakeCloudStorageProvider();
    final container = ProviderContainer(
      overrides: [
        localeProvider.overrideWithValue('en'),
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(cloud),
      ],
    );
    addTearDown(container.dispose);
    // Trigger notifier construction and wait for _initialize() ->
    // refreshState() to complete, so its async DB reads do not race with
    // performSync state assertions.
    container.read(syncStateProvider);
    await container.read(syncStateProvider.notifier).refreshState();
    return container;
  }

  Future<void> seedLocalDive(String id) async {
    await DiveRepository().createDive(createTestDiveWithBottomTime(id: id));
  }

  group('first-contact merge guard', () {
    test('firstSyncMergeInfo reports peers and local dives', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-1');
      await seedPeerManifest(cloud, 'peer-device');

      final info = await container
          .read(syncStateProvider.notifier)
          .firstSyncMergeInfo();

      expect(info, isNotNull);
      expect(info!.peerFileCount, 1);
      expect(info.localDiveCount, 1);
    });

    test('returns null once a baseline exists', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-2');
      await seedPeerManifest(cloud, 'peer-device');
      await SyncRepository().updateLastSyncTime(DateTime(2026, 1, 1));

      final info = await container
          .read(syncStateProvider.notifier)
          .firstSyncMergeInfo();

      expect(info, isNull, reason: 'the guard protects only the FIRST contact');
    });

    test('fires again when the cursor was minted against a different '
        'backend', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-7');
      await seedPeerManifest(cloud, 'peer-device');
      // The device synced before -- but against the backend it just switched
      // away from. For THIS backend the next sync is still first contact.
      await SyncRepository().updateLastSyncTime(
        DateTime(2026, 1, 1),
        providerId: 'old-backend',
      );

      final info = await container
          .read(syncStateProvider.notifier)
          .firstSyncMergeInfo();

      expect(
        info,
        isNotNull,
        reason:
            'a cursor carried over from another backend must not mask first '
            'contact with this one -- that bypass silently merges whatever '
            'library lives on the new backend',
      );
    });

    test('returns null with no local data', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedPeerManifest(cloud, 'peer-device');

      final info = await container
          .read(syncStateProvider.notifier)
          .firstSyncMergeInfo();

      expect(
        info,
        isNull,
        reason:
            'merging into an empty library is a plain download -- '
            'no confirmation needed',
      );
    });

    test('returns null with no peers', () async {
      final container = await makeContainer();

      await seedLocalDive('local-3');

      final info = await container
          .read(syncStateProvider.notifier)
          .firstSyncMergeInfo();

      expect(info, isNull);
    });

    test('auto sync defers on first contact instead of merging', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-4');
      await seedPeerManifest(cloud, 'peer-device');
      final filesBefore = cloud.fileCount;

      await container.read(syncStateProvider.notifier).performSync(auto: true);

      final state = container.read(syncStateProvider);
      expect(state.firstSyncAwaitingConfirmation, isTrue);
      expect(
        cloud.fileCount,
        filesBefore,
        reason: 'no upload may happen before the user confirms the merge',
      );
    });

    test(
      'demo mode: a timer-driven or manual sync uploads nothing (#3708)',
      () async {
        final container = await makeContainer();
        final cloud =
            container.read(cloudStorageProviderProvider)
                as FakeCloudStorageProvider;
        await seedLocalDive('local-demo');
        final before = cloud.operationLog.length;
        DemoModeGate.instance.debugActive = true;
        addTearDown(applyGlobalTestDefaults);

        final notifier = container.read(syncStateProvider.notifier);
        await notifier.performSync(auto: true);
        await notifier.performSync();

        expect(cloud.operationLog.length, before);
      },
    );

    test('concurrent triggers run exactly one sync', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-6');
      // No peer files: neither trigger defers, both want a real sync.
      final notifier = container.read(syncStateProvider.notifier);

      await Future.wait([
        notifier.performSync(auto: true),
        notifier.performSync(),
      ]);

      final manifestPublishes = cloud.operationLog
          .where((o) => o.startsWith('upload:') && o.contains('.manifest.json'))
          .length;
      expect(
        manifestPublishes,
        1,
        reason:
            'simultaneous triggers must collapse into one sync -- two '
            'concurrent publishes to the same per-device manifest is the '
            'conflicted-copy race the per-device logs exist to prevent',
      );
    });

    test('manual sync proceeds and clears the deferred flag', () async {
      final container = await makeContainer();
      final cloud =
          container.read(cloudStorageProviderProvider)
              as FakeCloudStorageProvider;

      await seedLocalDive('local-5');
      await seedPeerManifest(cloud, 'peer-device');
      await container.read(syncStateProvider.notifier).performSync(auto: true);

      await container.read(syncStateProvider.notifier).performSync();

      final state = container.read(syncStateProvider);
      expect(state.firstSyncAwaitingConfirmation, isFalse);
      final deviceId = await SyncRepository().getDeviceId();
      expect(
        await hasPublishedLog(cloud, deviceId),
        isTrue,
        reason: 'the manual (user-confirmed) path performs the sync',
      );
    });
  });

  // Each Google Cloud project sees a Drive folder of its own, so a client id
  // of another project is another library (issue #4167).
  group('a browser whose Google client id moved to another project', () {
    const inA = '111111111111-abc.apps.googleusercontent.com';
    const alsoInA = '111111111111-other.apps.googleusercontent.com';
    const inB = '222222222222-abc.apps.googleusercontent.com';

    /// A page that starts Google with [id]: a reload, or another tab, is a new
    /// container over the same database and stored preferences, which each
    /// page reads once and then keeps a copy of. While [otherTabSyncs]
    /// answers true, another tab holds the lock a sync runs under. [library]
    /// is the Drive folder of the project, an empty one when left out.
    Future<(ProviderContainer, FakeCloudStorageProvider)> page(
      String? id, {
      bool browser = true,
      String? Function()? readPageId,
      bool Function()? otherTabSyncs,
      FakeCloudStorageProvider? library,
    }) async {
      SharedPreferences.resetStatic();
      final prefs = await SharedPreferences.getInstance();
      final drive = library ?? _DriveFake();
      final container = ProviderContainer(
        overrides: [
          localeProvider.overrideWithValue('en'),
          sharedPreferencesProvider.overrideWithValue(prefs),
          cloudStorageProviderProvider.overrideWithValue(drive),
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
          googleBuiltInWebClientIdProvider.overrideWithValue(null),
          googlePageClientIdProvider.overrideWithValue(readPageId ?? () => id),
          googleWebClientIdStoreProvider.overrideWithValue(
            GoogleWebClientIdStore(storage: InMemoryKeychain()),
          ),
          if (otherTabSyncs != null)
            syncedGoogleProjectProvider.overrideWithValue(
              SyncedGoogleProject(
                prefs: prefs,
                repository: SyncRepository(),
                currentProject: () async =>
                    GoogleWebClientIdStore.projectOf(id!),
                withLockIfAvailable: (_, body) async {
                  if (otherTabSyncs()) return false;
                  await body();
                  return true;
                },
              ),
            ),
        ],
      );
      addTearDown(container.dispose);
      container.read(syncStateProvider);
      await container.read(syncStateProvider.notifier).refreshState();
      // A loading page settles whose the records are in the background, and a
      // browser's lock keeps any other tab out until it is done.
      final project = id == null ? null : GoogleWebClientIdStore.projectOf(id);
      while (browser &&
          project != null &&
          !(otherTabSyncs?.call() ?? false) &&
          prefs.getString('sync_google_project') != project) {
        await Future<void>.delayed(Duration.zero);
      }
      return (container, drive);
    }

    Future<bool> asks(ProviderContainer container) async =>
        await container.read(syncStateProvider.notifier).firstSyncMergeInfo() !=
        null;

    test('is asked before it joins the library found there', () async {
      await seedLocalDive('local-a');
      final (before, _) = await page(inA);
      await before.read(syncStateProvider.notifier).performSync();
      expect(await asks(before), isFalse);

      final (same, inSameProject) = await page(alsoInA);
      await seedPeerManifest(inSameProject, 'peer-device');
      expect(await asks(same), isFalse, reason: 'the same library');

      final (moved, elsewhere) = await page(inB);
      await seedPeerManifest(elsewhere, 'peer-device');
      expect(await asks(moved), isTrue);
      expect(await asks(moved), isTrue, reason: 'until it has synced');

      await moved.read(syncStateProvider.notifier).performSync(auto: true);
      expect(
        moved.read(syncStateProvider).firstSyncAwaitingConfirmation,
        isTrue,
      );
      await moved.read(syncStateProvider.notifier).performSync();
      expect(await asks(moved), isFalse);
    });

    test('uploads its whole library there, even one it took over', () async {
      await seedLocalDive('local-b');
      final (before, _) = await page(inA);
      await before.read(syncStateProvider.notifier).performSync();
      // As after Replace: its library is what other devices published.
      final states = PublishStateStore(DatabaseService.instance.database);
      await states.markAdoptedPendingBase(
        'googledrive',
        await SyncRepository().maxRowHlc(),
      );

      final (moved, elsewhere) = await page(inB);
      await moved.read(syncStateProvider.notifier).performSync();
      final deviceId = await SyncRepository().getDeviceId();
      expect(await hasPublishedLog(elsewhere, deviceId), isTrue);
      expect((await states.get('googledrive'))?.baseSeq, isNotNull);
    });

    // Changing the id reloads only the tab it is changed in, and every tab
    // shares one database.
    test('is asked again after another tab synced with the old '
        'project', () async {
      await seedLocalDive('local-e');
      final (oldTab, inOld) = await page(inA);
      await oldTab.read(syncStateProvider.notifier).performSync();

      final (newTab, inNew) = await page(inB);
      await seedPeerManifest(inNew, 'peer-device');
      expect(await asks(newTab), isTrue);

      await oldTab.read(syncStateProvider.notifier).performSync();
      expect(await asks(newTab), isTrue, reason: 'those records are not its');

      // Now they are, so the old tab asks before it goes on.
      await newTab.read(syncStateProvider.notifier).performSync();
      expect(await asks(newTab), isFalse);
      await seedPeerManifest(inOld, 'peer-device');
      expect(await asks(oldTab), isTrue);
    });

    test('a sync that finds the records are another project\'s asks, even '
        'one the user started', () async {
      await seedLocalDive('local-f');
      final (oldTab, inOld) = await page(inA);
      await oldTab.read(syncStateProvider.notifier).performSync();
      expect(await asks(oldTab), isFalse, reason: 'checked before it moved');
      await seedPeerManifest(inOld, 'peer-device');
      await page(inB);

      final before = inOld.operationLog.length;
      await oldTab.read(syncStateProvider.notifier).performSync();
      expect(
        oldTab.read(syncStateProvider).firstSyncAwaitingConfirmation,
        isTrue,
      );
      expect(
        inOld.operationLog.skip(before).where((o) => o.startsWith('upload:')),
        isEmpty,
      );
    });

    test('a Replace the user confirmed goes ahead all the same', () async {
      await seedLocalDive('local-h');
      final (oldTab, inOld) = await page(inA);
      await oldTab.read(syncStateProvider.notifier).performSync();
      await seedPeerManifest(inOld, 'peer-device');
      await page(inB);

      await oldTab
          .read(syncStateProvider.notifier)
          .replaceCloudLibraryFromThisDevice();
      expect(
        oldTab.read(syncStateProvider).firstSyncAwaitingConfirmation,
        isFalse,
      );
      expect(oldTab.read(libraryEpochStoreProvider).pendingReplace, isNull);
    });

    test('leaves the records alone while another tab syncs, and still '
        'asks', () async {
      await seedLocalDive('local-g');
      final (before, _) = await page(inA);
      await before.read(syncStateProvider.notifier).performSync();

      var syncing = true;
      final (moved, elsewhere) = await page(inB, otherTabSyncs: () => syncing);
      await seedPeerManifest(elsewhere, 'peer-device');
      final states = PublishStateStore(DatabaseService.instance.database);
      expect(
        await states.get('googledrive'),
        isNotNull,
        reason: 'the sync still running would write them back',
      );

      // The run waits for the lock, so it comes after the other tab's.
      syncing = false;
      final notifier = moved.read(syncStateProvider.notifier);
      await notifier.performSync();
      expect(
        moved.read(syncStateProvider).firstSyncAwaitingConfirmation,
        isTrue,
      );
      final deviceId = await SyncRepository().getDeviceId();
      expect(await hasPublishedLog(elsewhere, deviceId), isFalse);

      await notifier.performSync();
      expect(await hasPublishedLog(elsewhere, deviceId), isTrue);
    });

    // A changeset carries only rows newer than what this device last sent
    // there, and dives taken over from another library can be older.
    test('sends the project it returns to what it took over '
        'elsewhere', () async {
      final libraryB = _DriveFake();
      await seedLocalDive('from-b');
      await seedPeerLog(libraryB, 'peer-device');
      await seedLocalDive('local-i');
      final (before, libraryA) = await page(inA);
      await before.read(syncStateProvider.notifier).performSync();

      final (moved, _) = await page(inB, library: libraryB);
      await moved.read(syncStateProvider.notifier).performSync();
      expect(await DiveRepository().getDiveById('from-b'), isNotNull);

      final (back, _) = await page(inA, library: libraryA);
      await back.read(syncStateProvider.notifier).performSync();
      final deviceId = await SyncRepository().getDeviceId();
      final sent = await cloudBasePayload(libraryA, deviceId);
      expect(
        sent!.data.dives.map((dive) => dive['id']),
        containsAll(<String>['local-i', 'from-b']),
      );
    });

    test('a library once replaced in the old project leaves the new one '
        'alone', () async {
      final libraryB = _DriveFake();
      await seedLocalDive('from-b');
      await seedPeerLog(libraryB, 'peer-device');
      await seedLocalDive('local-j');
      final (before, libraryA) = await page(inA);
      await before
          .read(syncStateProvider.notifier)
          .replaceCloudLibraryFromThisDevice();
      final epochInA = await SyncRepository().getLastAcceptedEpochId();
      expect(epochInA, isNotNull);

      final (moved, _) = await page(inB, library: libraryB);
      await moved.read(syncStateProvider.notifier).performSync();
      expect(await DiveRepository().getDiveById('from-b'), isNotNull);
      expect(
        await libraryB.listFiles(namePattern: libraryEpochFileName),
        isEmpty,
      );

      // And the old project's is still known on the way back.
      final (back, _) = await page(inA, library: libraryA);
      await back.read(syncStateProvider.notifier).performSync();
      expect(back.read(syncStateProvider).replaceAwaitingAdoption, isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), epochInA);
    });

    for (final (name, arm)
        in <(String, Future<void> Function(ProviderContainer))>[
          (
            'Replace',
            (page) => page
                .read(libraryEpochStoreProvider)
                .setPendingReplace(
                  const LibraryEpochMarker(
                    epochId: 'waiting',
                    replacedAt: 1,
                    deviceId: 'this-device',
                  ),
                ),
          ),
          (
            'Merge',
            (page) => page.read(postRestoreSyncStoreProvider).setPending(),
          ),
        ]) {
      test('a $name still waiting for the old project is not run on the '
          'new one', () async {
        final libraryB = _DriveFake();
        await seedPeerManifest(libraryB, 'peer-device');
        await seedLocalDive('local-k');
        final (before, _) = await page(inA);
        await before.read(syncStateProvider.notifier).performSync();
        await arm(before);

        final (moved, _) = await page(inB, library: libraryB);
        expect(moved.read(libraryEpochStoreProvider).pendingReplace, isNull);
        expect(moved.read(postRestoreSyncStoreProvider).pending, isFalse);
        expect(await asks(moved), isTrue);
        final deviceId = await SyncRepository().getDeviceId();
        expect(await hasPublishedLog(libraryB, deviceId), isFalse);
        expect(await hasPublishedLog(libraryB, 'peer-device'), isTrue);
      });
    }

    test('Sync now pressed while another sync waits still asks', () async {
      await seedLocalDive('local-l');
      final (before, _) = await page(inA);
      await before.read(syncStateProvider.notifier).performSync();

      var syncing = true;
      final (moved, elsewhere) = await page(inB, otherTabSyncs: () => syncing);
      await seedPeerManifest(elsewhere, 'peer-device');
      final notifier = moved.read(syncStateProvider.notifier);
      expect(await asks(moved), isFalse, reason: 'the old records still stand');
      // The automatic sync is under way, so the pressed one waits for it.
      await Future.wait([
        notifier.performSync(auto: true),
        notifier.performSync(),
      ]);
      final deviceId = await SyncRepository().getDeviceId();
      expect(await hasPublishedLog(elsewhere, deviceId), isFalse);
      expect(
        moved.read(syncStateProvider).firstSyncAwaitingConfirmation,
        isTrue,
      );

      syncing = false;
      expect(await asks(moved), isTrue);
      await notifier.performSync();
      expect(await hasPublishedLog(elsewhere, deviceId), isTrue);
    });

    test('notes the project of a first page load that finds a sync '
        'running', () async {
      await seedLocalDive('local-m');
      // Synced before projects were on record.
      await SyncRepository().updateLastSyncTime(
        DateTime(2026, 1, 1),
        providerId: 'googledrive',
      );
      await EstablishedProviderStore(
        await SharedPreferences.getInstance(),
      ).add('googledrive');
      await page(inA, otherTabSyncs: () => true);

      final (moved, elsewhere) = await page(inB);
      await seedPeerManifest(elsewhere, 'peer-device');
      expect(await asks(moved), isTrue);
    });

    test('an installed app has no such project', () async {
      await seedLocalDive('local-c');
      final (before, _) = await page(inA, browser: false);
      await before.read(syncStateProvider.notifier).performSync();
      final (after, drive) = await page(inB, browser: false);
      await seedPeerManifest(drive, 'peer-device');
      expect(await asks(after), isFalse);
    });

    test('a check that fails leaves the sync working', () async {
      await seedLocalDive('local-d');
      final (container, drive) = await page(
        null,
        readPageId: () => throw StateError('no client id'),
      );
      await container.read(syncStateProvider.notifier).performSync();
      final deviceId = await SyncRepository().getDeviceId();
      expect(await hasPublishedLog(drive, deviceId), isTrue);
    });
  });
}
