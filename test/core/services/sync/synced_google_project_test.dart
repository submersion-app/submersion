import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/established_provider_store.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/post_restore_sync_store.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart'
    show syncLastProviderPrefsKey;
import 'package:submersion/core/services/sync/synced_google_project.dart';

import '../../../helpers/test_database.dart';

/// Whose sync records a browser holds once its Google client id changed
/// (issue #4167). What a sync then does is in sync_first_contact_guard_test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const epoch = LibraryEpochMarker(
    epochId: 'epoch',
    replacedAt: 1,
    deviceId: 'this-device',
  );

  late SharedPreferences prefs;
  late String current;
  late bool syncing;
  late SyncedGoogleProject project;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    current = 'project-a';
    syncing = false;
    project = SyncedGoogleProject(
      prefs: prefs,
      repository: SyncRepository(),
      currentProject: () async => current,
      withLockIfAvailable: (_, body) async {
        if (syncing) return false;
        await body();
        return true;
      },
    );
    await project.settle();
    await EstablishedProviderStore(prefs).add('googledrive');
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  bool established() => EstablishedProviderStore(prefs).contains('googledrive');

  test('what belongs to another service sync uses stays', () async {
    await prefs.setString(syncLastProviderPrefsKey, 's3');
    final epochs = LibraryEpochStore(prefs);
    await epochs.setLastAccepted(epoch);
    await SyncRepository().setLastAcceptedEpochId(epoch.epochId);
    await epochs.setPendingReplace(epoch);
    await PostRestoreSyncStore(prefs).setPending();

    current = 'project-b';
    expect(await project.settle(), isTrue);

    expect(established(), isFalse);
    expect(epochs.lastAcceptedEpochId, epoch.epochId);
    expect(await SyncRepository().getLastAcceptedEpochId(), epoch.epochId);
    expect(epochs.pendingReplace, isNotNull);
    expect(PostRestoreSyncStore(prefs).pending, isTrue);
  });

  test('while a sync runs, says whose records they are', () async {
    syncing = true;
    expect(await project.settleBetweenSyncs(), isTrue);

    current = 'project-b';
    expect(await project.settleBetweenSyncs(), isFalse);
    expect(established(), isTrue, reason: 'the running sync still uses them');
  });

  test('a step that cannot go by another project\'s records waits', () async {
    syncing = true;
    current = 'project-b';
    await project.settleWaiting();
    expect(established(), isFalse);
    expect(await project.settleBetweenSyncs(), isTrue);
  });
}
