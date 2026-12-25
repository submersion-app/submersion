import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_moved.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_service.dart'
    show ViewOnlyBehind;
import 'package:submersion/features/media/presentation/providers/gallery_origin_backfill_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/view_only_fleet.dart';

/// Issue #4165: updating a view-only browser asks nothing, starts no job that
/// writes, and says when part of the logbook could not be read.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ViewOnlyFleet fleet;
  late FleetDevice phone;
  late FleetDevice browser;
  late ProviderContainer container;
  var stampJobs = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fleet = ViewOnlyFleet();
    phone = await fleet.device();
    browser = await fleet.browser();
    await phone.addDive('a');
    await phone.sync();
    stampJobs = 0;
    final prefs = await SharedPreferences.getInstance();
    browser.enter();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(fleet.store),
        galleryOriginBackfillProvider.overrideWithValue(
          () async => stampJobs++,
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await fleet.close();
  });

  SyncNotifier notifier() => container.read(syncStateProvider.notifier);
  SyncState state() => container.read(syncStateProvider);

  /// Something of this browser's own, so that another device would be asked
  /// before two libraries are combined or one replaces the other.
  Future<void> holdADive() async {
    await browser.leaveStrayDive();
    browser.enter();
  }

  test('an automatic first update runs without asking', () async {
    await holdADive();

    await notifier().performSync(auto: true);

    expect(state().firstSyncAwaitingConfirmation, isFalse);
    expect(await browser.dives(), contains('a'));
    expect(state().lastSync, isNotNull);
    expect(state().behind, isNull);
  });

  test('nothing counts as waiting to be sent, and no job that stamps rows '
      'runs', () async {
    await phone.deleteDive('a');
    await phone.sync();
    browser.enter();

    await notifier().performSync();

    expect(stampJobs, 0);
    expect(state().pendingChanges, 0);
  });

  test('a replaced library asks nothing', () async {
    await notifier().performSync();
    await phone.run(
      () => phone.service.writeLibraryEpochMarker(
        fleet.store,
        const LibraryEpochMarker(epochId: 'e1', replacedAt: 1, deviceId: 'x'),
      ),
    );
    browser.enter();

    expect(await notifier().libraryReplaceInfo(), isNull);
    await notifier().performSync();

    expect(state().replaceAwaitingAdoption, isFalse);
    expect(state().behind, ViewOnlyBehind.incomplete);
  });

  test('says it is not up to date, and keeps the time of the last complete '
      'update', () async {
    await notifier().performSync();
    final last = state().lastSync;
    expect(last, isNotNull);
    fleet.store.failDownloadsWhere = (id) => id.contains('.base.');
    await phone.publishFullCopy();
    browser.enter();

    await notifier().performSync();

    expect(state().behind, ViewOnlyBehind.incomplete);
    expect(state().lastSync, last);

    fleet.store.failDownloadsWhere = null;
    await notifier().performSync();
    expect(state().behind, isNull);
  });

  test('says so when the library moved to another account', () async {
    await notifier().performSync();
    expect(state().movedMarker, isNull);
    await phone.run(
      () => phone.service.writeLibraryMovedMarker(
        fleet.store,
        const LibraryMovedMarker(
          movedAt: 1,
          toProviderId: 'googledrive',
          deviceId: 'phone',
        ),
      ),
    );
    browser.enter();

    await notifier().performSync();

    expect(state().movedMarker?.toProviderId, 'googledrive');
  });

  test('asked for by hand, reads files again that were found damaged; by '
      'itself, it waits', () async {
    final memory = container.read(libraryEpochStoreProvider);
    final refused = (at: DateTime.now(), files: {'part': '1/2'});
    await memory.setRefusedRead(refused);

    await notifier().performSync(auto: true);
    expect(memory.refusedRead?.files, refused.files);

    await notifier().performSync();
    expect(memory.refusedRead, isNull);
  });

  test('a result saved here starts no update', () async {
    await container
        .read(syncBehaviorProvider.notifier)
        .setAutoSyncEnabled(true);
    await notifier().performSync();
    fleet.store.resetDownloadLog();

    SyncEventBus.notifyLocalChange();
    await Future<void>.delayed(const Duration(seconds: 6));

    expect(fleet.store.downloadedNames, isEmpty);
  });
}
