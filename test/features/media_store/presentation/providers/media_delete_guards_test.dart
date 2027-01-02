import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/storage/gc/storage_gc_store.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/media_store/data/orphan_delete_policy.dart';
import 'package:submersion/features/media_store/presentation/providers/media_delete_guards.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// What a removal of full copies asks before every delete (issue #5815).
void main() {
  late SharedPreferences prefs;
  late ProviderContainer container;
  late bool caughtUp;
  late Ref ref;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      MediaStoreAttachState.storeIdKey: 's1',
    });
    prefs = await SharedPreferences.getInstance();
    caughtUp = true;
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // Sync on with no pull on record is a device that is not caught up.
        orphanDeletePolicyFactoryProvider.overrideWithValue(
          () => OrphanDeletePolicy(now: DateTime.now(), syncEnabled: !caughtUp),
        ),
      ],
    );
    ref = container.read(Provider((ref) => ref));
  });
  tearDown(() {
    container.dispose();
    SyncCoordinator.reset();
  });

  Future<bool Function()> take({String storeId = 's1'}) => removalDeleteGuard(
    ref,
    storeId,
    syncWait: const Duration(milliseconds: 50),
  );

  test('holds while nothing happens', () async {
    final guard = await take();
    expect(guard(), isTrue);
    expect(guard(), isTrue);
  });

  test('ends with a sync that starts, also once that is over', () async {
    final guard = await take();
    await SyncCoordinator.run(() async {});
    expect(guard(), isFalse);
  });

  test('waits for a sync that is running', () async {
    final hold = Completer<void>();
    unawaited(SyncCoordinator.run(() => hold.future));
    final taken = removalDeleteGuard(ref, 's1');
    hold.complete();
    expect((await taken)(), isTrue);
  });

  test('but not for ever', () async {
    final hold = Completer<void>();
    unawaited(SyncCoordinator.run(() => hold.future));
    expect((await take())(), isFalse);
    hold.complete();
  });

  test('ends with a restore that begins', () async {
    final guard = await take();
    await StorageGcStore.markRestored(prefs, DateTime(2027));
    expect(guard(), isFalse);
  });

  test('ends when this device is no longer caught up', () async {
    final guard = await take();
    caughtUp = false;
    expect(guard(), isFalse);
  });

  test('ends when the store is attached anew', () async {
    final guard = await take();
    await MediaStoreAttachState(
      prefs: prefs,
    ).setAttached('s1', providerType: CloudProviderType.s3);
    expect(guard(), isFalse);
  });

  test('is never given for a store that is not the attached one', () async {
    expect((await take(storeId: 's2'))(), isFalse);
  });

  test('ends with the runtime it was taken for', () async {
    final guard = await take();
    container.dispose();
    expect(guard(), isFalse);
    expect((await take())(), isFalse);
  });
}
