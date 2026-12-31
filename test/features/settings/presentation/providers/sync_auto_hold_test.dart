import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/test_database.dart';

/// Counts the syncs auto sync asks for, without running one.
class _CountingSyncNotifier extends SyncNotifier {
  _CountingSyncNotifier(super.repository, super.ref);

  final autoRuns = <bool>[];

  @override
  Future<void> performSync({bool auto = false}) async => autoRuns.add(auto);
}

/// Issue #5406: a logbook-wide species run changes something every second
/// or two, and auto sync ran a sync after each of those changes for the
/// whole run. A hold defers them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(tearDownTestDatabase);

  Future<(ProviderContainer, _CountingSyncNotifier)> makeContainer() async {
    late _CountingSyncNotifier notifier;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(
          FakeCloudStorageProvider(),
        ),
        syncStateProvider.overrideWith((ref) {
          return notifier = _CountingSyncNotifier(
            ref.watch(syncRepositoryProvider),
            ref,
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(syncStateProvider);
    await container
        .read(syncBehaviorProvider.notifier)
        .setAutoSyncEnabled(true);
    await notifier.refreshState();
    notifier.autoRuns.clear();
    return (container, notifier);
  }

  /// Past auto sync's 5 s debounce.
  Future<void> pastDebounce() =>
      Future<void>.delayed(const Duration(milliseconds: 5600));

  test('a change syncs after the debounce while nothing holds', () async {
    final (_, notifier) = await makeContainer();

    SyncEventBus.notifyLocalChange();
    await pastDebounce();

    expect(notifier.autoRuns, [true]);
  });

  test('a held change waits, and syncs once the hold is released', () async {
    final (container, notifier) = await makeContainer();
    final hold = container.read(autoSyncHoldsProvider).hold();

    SyncEventBus.notifyLocalChange();
    SyncEventBus.notifyLocalChange();
    await pastDebounce();
    expect(notifier.autoRuns, isEmpty);

    hold.release();
    await pastDebounce();
    expect(notifier.autoRuns, [true]);
  });

  test('a change whose sync waited out its debounce when the hold was taken '
      'waits too', () async {
    final (container, notifier) = await makeContainer();

    SyncEventBus.notifyLocalChange();
    await Future<void>.delayed(const Duration(seconds: 1));
    final hold = container.read(autoSyncHoldsProvider).hold();
    await pastDebounce();
    expect(notifier.autoRuns, isEmpty);

    hold.release();
    await pastDebounce();
    expect(notifier.autoRuns, [true]);
  });

  test('a sync asked for while held, such as on coming back to the app, '
      'waits for the hold', () async {
    final (container, notifier) = await makeContainer();
    final hold = container.read(autoSyncHoldsProvider).hold();

    notifier.requestAutoSync();
    await pastDebounce();
    expect(notifier.autoRuns, isEmpty);

    hold.release();
    await pastDebounce();
    expect(notifier.autoRuns, [true]);
  });

  test('an auto sync queued behind the one in flight when the hold is taken '
      'waits too', () async {
    final (container, notifier) = await makeContainer();
    notifier.debugQueueSync(auto: true);

    final hold = container.read(autoSyncHoldsProvider).hold();
    expect(notifier.debugQueuedSyncAuto, isNull);
    await pastDebounce();
    expect(notifier.autoRuns, isEmpty);

    hold.release();
    await pastDebounce();
    expect(notifier.autoRuns, [true]);
  });

  test('a queued run with a manual press among its requests is left to run '
      'when the hold is taken', () async {
    final (container, notifier) = await makeContainer();
    notifier.debugQueueSync(auto: false);

    final hold = container.read(autoSyncHoldsProvider).hold();
    addTearDown(hold.release);
    expect(notifier.debugQueuedSyncAuto, isFalse);
  });

  test('releasing a hold with nothing changed syncs nothing', () async {
    final (container, notifier) = await makeContainer();
    final hold = container.read(autoSyncHoldsProvider).hold();
    hold.release();
    await pastDebounce();
    expect(notifier.autoRuns, isEmpty);
  });
}
