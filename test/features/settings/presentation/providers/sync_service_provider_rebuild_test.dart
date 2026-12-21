import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart'
    show SyncRepository;
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_sync_providers.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/media_resolution_hints.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';
import 'package:submersion/features/species_id/data/services/identification_cleanup.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/changeset_test_helpers.dart';
import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

class _RecordingAssetCache extends Fake implements LocalAssetCacheRepository {
  final List<MediaResolutionHints> applied = [];

  @override
  Future<void> applyResolutionHints(MediaResolutionHints hints) async =>
      applied.add(hints);
}

class _RecordingCleanup extends Fake implements IdentificationCleanup {
  final List<List<DeletedIdentification>> handed = [];

  @override
  Future<void> onDeletedBySync(List<DeletedIdentification> deleted) async =>
      handed.add(deleted);
}

/// Issue #5971: a sync runs on the service it started with, and the provider
/// rebuilds under it whenever a dependency changes (the cloud provider
/// settling at launch). The service's callbacks must keep working after
/// that, or the first sync after every launch fails with "Cannot use the Ref
/// of `Provider<SyncService>` after it has been disposed".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await SensorSummaryScheduler.instance.idle;
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  test('a service keeps resolving its strings after the provider rebuilt '
      'under it', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    final started = container.read(syncServiceProvider);
    container.invalidate(syncServiceProvider);
    final rebuilt = container.read(syncServiceProvider);
    expect(rebuilt, isNot(same(started)));

    // With no cloud provider the run fails at once, and a replaced service
    // reports that as superseded: both results are worded through the
    // localizations callback of the now-disposed provider.
    final result = await started.performSync();

    expect(result.superseded, isTrue);
    expect(
      result.message,
      l10nForLocaleTag(
        container.read(localeProvider),
      ).settings_cloudSync_message_syncFailed,
    );
  });

  test('a service keeps handing media hints and deleted identifications on '
      'after the provider rebuilt under it', () async {
    final prefs = await SharedPreferences.getInstance();
    final cache = _RecordingAssetCache();
    final cleanup = _RecordingCleanup();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(null),
        localAssetCacheRepositoryProvider.overrideWithValue(cache),
        identificationCleanupProvider.overrideWithValue(cleanup),
      ],
    );
    addTearDown(container.dispose);

    final started = container.read(syncServiceProvider);
    container.invalidate(syncServiceProvider);
    expect(container.read(syncServiceProvider), isNot(same(started)));

    // A run already under way on the old service merges a peer's changes,
    // which hand these on through the callbacks of the disposed provider.
    const hints = MediaResolutionHints(retry: {'m1'}, remap: {});
    const deleted = [(mediaId: 'm1', id: 'i1')];
    await started.debugOnMediaResolutionHints!(hints);
    await started.debugOnIdentificationsDeleted!(deleted);

    expect(cache.applied, [same(hints)]);
    expect(cleanup.handed, [deleted]);
  });

  test('a sync whose service is replaced mid-run runs again on the new '
      'service and completes', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(
          FakeCloudStorageProvider(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(syncStateProvider.notifier);
    await notifier.refreshState();
    final preparing = l10nForLocaleTag(
      container.read(localeProvider),
    ).settings_cloudSync_progress_preparing;
    SyncService? replaced;
    container.listen<SyncState>(syncStateProvider, (_, next) {
      if (replaced == null && next.message == preparing) {
        replaced = container.read(syncServiceProvider);
        // A settings change lands while the run is preparing.
        container.invalidate(syncServiceProvider);
      }
    });

    await notifier.performSync();

    expect(replaced, isNotNull);
    expect(replaced!.isRetired, isTrue);
    expect(container.read(syncServiceProvider), isNot(same(replaced)));
    // Counted only for a run that succeeded: the superseded first attempt
    // alone would leave it at zero.
    expect(container.read(syncRunsProvider), (started: 1, completed: 1));
  });

  test('a superseded sync is not re-run into another backend that still '
      'needs first-contact confirmation', () async {
    final prefs = await SharedPreferences.getInstance();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    // The run starts on an empty backend, so it needs no confirmation.
    final empty = FakeCloudStorageProvider(providerId: 's3');
    // The backend switched to mid-run already holds another library.
    final occupied = FakeCloudStorageProvider(providerId: 'icloud');
    await seedPeerManifest(occupied, 'peer-b');
    final uploadsBefore = occupied.uploadAttempts;
    CloudStorageProvider active = empty;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWith((ref) => active),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(syncStateProvider.notifier);
    await notifier.refreshState();
    final preparing = l10nForLocaleTag(
      container.read(localeProvider),
    ).settings_cloudSync_progress_preparing;
    var switched = false;
    container.listen<SyncState>(syncStateProvider, (_, next) {
      if (!switched && next.message == preparing) {
        switched = true;
        active = occupied;
        container.invalidate(cloudStorageProviderProvider);
      }
    });

    await notifier.performSync();

    expect(switched, isTrue);
    final state = container.read(syncStateProvider);
    expect(state.firstSyncAwaitingConfirmation, isTrue);
    expect(state.status, SyncStatus.idle);
    expect(
      occupied.uploadAttempts,
      uploadsBefore,
      reason: 'nothing may be merged into the other library unconfirmed',
    );
  });

  test('the sync after a silent adopt runs again when its service is '
      'replaced, without asking about the library it adopted', () async {
    final prefs = await SharedPreferences.getInstance();
    final cloud = FakeCloudStorageProvider();
    // The replacer's library, stamped e1; seedPeerLog leaves this device
    // empty, so it adopts silently.
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'restored-dive'),
    );
    await seedPeerLog(cloud, 'replacer-device', epochId: 'e1');
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1764000000000,
      deviceId: 'replacer-device',
    );
    cloud.seedFile(
      libraryEpochFileName,
      Uint8List.fromList(utf8.encode(jsonEncode(marker.toJson()))),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(cloud),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(syncStateProvider.notifier);
    await notifier.refreshState();
    final preparing = l10nForLocaleTag(
      container.read(localeProvider),
    ).settings_cloudSync_progress_preparing;
    var runs = 0;
    // Each run reports preparing once; the halted first run and the sync
    // after the adopt report it back to back.
    container.listen<SyncState>(syncStateProvider, (_, next) {
      if (next.message != preparing) return;
      runs++;
      // The second run is the sync after the adopt: a settings change lands.
      if (runs == 2) container.invalidate(syncServiceProvider);
    });

    await notifier.performSync();

    // The halted first run, the superseded follow-up and its rerun.
    expect(runs, 3);
    final state = container.read(syncStateProvider);
    expect(state.replaceAwaitingAdoption, isFalse);
    expect(state.firstSyncAwaitingConfirmation, isFalse);
    expect(container.read(syncRunsProvider), (started: 1, completed: 1));
    expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
  });

  test('a superseded sync re-runs into the backend its first contact was '
      'confirmed for without asking again', () async {
    final prefs = await SharedPreferences.getInstance();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    // Another library is already there: a manual sync is the diver's
    // confirmation to combine them.
    final occupied = FakeCloudStorageProvider();
    await seedPeerManifest(occupied, 'peer-b');
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(occupied),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(syncStateProvider.notifier);
    await notifier.refreshState();
    final preparing = l10nForLocaleTag(
      container.read(localeProvider),
    ).settings_cloudSync_progress_preparing;
    var replaced = false;
    container.listen<SyncState>(syncStateProvider, (_, next) {
      if (!replaced && next.message == preparing) {
        replaced = true;
        container.invalidate(syncServiceProvider);
      }
    });

    await notifier.performSync();

    expect(replaced, isTrue);
    final state = container.read(syncStateProvider);
    expect(state.firstSyncAwaitingConfirmation, isFalse);
    expect(container.read(syncRunsProvider), (started: 1, completed: 1));
  });

  test('a superseded sync asks again before re-running into another account '
      'on the same kind of backend', () async {
    final prefs = await SharedPreferences.getInstance();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    // Two S3 accounts: the run starts on an empty one, then the diver
    // switches to one that holds another library.
    final empty = FakeCloudStorageProvider(providerId: 's3');
    final occupied = FakeCloudStorageProvider(providerId: 's3');
    await seedPeerManifest(occupied, 'peer-b');
    final uploadsBefore = occupied.uploadAttempts;
    CloudStorageProvider active = empty;
    var account = accountRowReference('account-a', AccountKind.s3);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWith((ref) => active),
        selectedSyncAccountProvider.overrideWith((ref) async => account),
      ],
    );
    addTearDown(container.dispose);
    container.listen(selectedSyncAccountProvider, (_, _) {});
    await container.read(selectedSyncAccountProvider.future);
    final notifier = container.read(syncStateProvider.notifier);
    await notifier.refreshState();
    final preparing = l10nForLocaleTag(
      container.read(localeProvider),
    ).settings_cloudSync_progress_preparing;
    var switched = false;
    container.listen<SyncState>(syncStateProvider, (_, next) {
      if (!switched && next.message == preparing) {
        switched = true;
        active = occupied;
        account = accountRowReference('account-b', AccountKind.s3);
        container.invalidate(selectedSyncAccountProvider);
        container.invalidate(cloudStorageProviderProvider);
      }
    });

    await notifier.performSync();

    expect(switched, isTrue);
    expect(
      container.read(syncStateProvider).firstSyncAwaitingConfirmation,
      isTrue,
    );
    expect(occupied.uploadAttempts, uploadsBefore);
  });

  test(
    'the progress bar does not go back when a superseded sync re-runs',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          cloudStorageProviderProvider.overrideWithValue(
            FakeCloudStorageProvider(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(syncStateProvider.notifier);
      await notifier.refreshState();
      final publishing = l10nForLocaleTag(
        container.read(localeProvider),
      ).settings_cloudSync_progress_publishing;
      var replaced = false;
      final seen = <double>[];
      container.listen<SyncState>(syncStateProvider, (_, next) {
        if (next.status != SyncStatus.syncing) return;
        final progress = next.progress;
        if (progress != null) seen.add(progress);
        // The service is replaced just before the publish, at 80%.
        if (!replaced && next.message == publishing) {
          replaced = true;
          container.invalidate(syncServiceProvider);
        }
      });

      await notifier.performSync();

      expect(replaced, isTrue);
      expect(container.read(syncRunsProvider), (started: 1, completed: 1));
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i], greaterThanOrEqualTo(seen[i - 1]), reason: '$seen');
      }
    },
  );

  test('the sync initializer keeps resolving its strings after its provider '
      'rebuilt', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final started = container.read(syncInitializerProvider);
    container.invalidate(syncInitializerProvider);
    expect(container.read(syncInitializerProvider), isNot(same(started)));

    final result = await started.checkSyncOnLaunch(null);

    expect(
      result.message,
      l10nForLocaleTag(
        container.read(localeProvider),
      ).settings_cloudSync_result_noProvider,
    );
  });
}
