import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drift/drift.dart' show Value;

import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';
import 'package:submersion/features/watch_companion/presentation/providers/watch_link_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../fakes/fake_watch_link_service.dart';

/// The providers that wire the watch link into the app (issue #637).
void main() {
  late AppDatabase db;
  late FakeWatchLinkService link;
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;

  /// A container over the test database. [bound] is the diver the link was
  /// left on for; [linked] false is a device with no watch link (not iOS).
  Future<ProviderContainer> container({
    String? bound,
    bool linked = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      WatchLinkSettingsNotifier.prefsKey: ?bound,
    });
    final prefs = await SharedPreferences.getInstance();
    final drafts = DiveDraftRepository(dives: DiveRepository());
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        watchLinkServiceProvider.overrideWithValue(linked ? link : null),
        // The real one follows the GPS recorder, which this is not about.
        diveMarkServiceProvider.overrideWithValue(
          DiveMarkService(drafts: drafts, recordedPoints: () async => const []),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// One whole run of the sync, as the app's own listener sees it.
  Future<void> sync(ProviderContainer container) async {
    container.listen(watchLinkSyncProvider, (_, _) {});
    await container.read(watchLinkSyncProvider.future);
  }

  WatchMark entered(String id) => WatchMark(
    id: id,
    action: WatchMarkAction.entered,
    at: DateTime(2026, 7, 17, 10).toUtc(),
  );

  Future<int> draftCount(String diverId) async => (await DiveDraftRepository(
    dives: DiveRepository(),
  ).getDrafts(diverId: diverId)).length;

  setUp(() async {
    db = await setUpTestDatabase();
    link = FakeWatchLinkService();
    addTearDown(link.dispose);
    for (final id in ['a', 'b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: created,
              updatedAt: created,
            ),
          );
    }
  });

  tearDown(() => tearDownTestDatabase());

  test('with no watch link there is nothing to run', () async {
    final c = await container(bound: 'a', linked: false);

    expect(c.read(watchLinkCoordinatorProvider), isNull);
    expect(c.read(watchLinkLastPushedProvider), isNull);
    // Listened to, as a page does: an unwatched stream provider is paused.
    c.listen(watchLinkStatusProvider, (_, _) {});
    expect(
      await c.read(watchLinkStatusProvider.future),
      WatchLinkStatus.unsupported,
    );
    await sync(c);
    expect(link.states, isEmpty);
  });

  test('the status follows the paired watch', () async {
    final c = await container(bound: 'a');
    final seen = <WatchLinkStatus>[];
    c.listen(watchLinkStatusProvider, (_, next) {
      final value = next.value;
      if (value != null) seen.add(value);
    }, fireImmediately: true);
    await c.read(watchLinkStatusProvider.future);

    const unpaired = WatchLinkStatus(
      supported: true,
      paired: false,
      appInstalled: false,
    );
    link.changeStatus(unpaired);
    await pumpEventQueue();

    expect(seen.first.paired, isTrue);
    expect(seen.last, unpaired);
  });

  test('a change while the first status is being asked for is not lost, and '
      'is not overwritten by that older answer', () async {
    final c = await container(bound: 'a');
    final gate = Completer<void>();
    link.statusGate = gate;
    final seen = <WatchLinkStatus>[];
    c.listen(watchLinkStatusProvider, (_, next) {
      final value = next.value;
      if (value != null) seen.add(value);
    }, fireImmediately: true);

    // The watch is unpaired before the question has been answered.
    const unpaired = WatchLinkStatus(
      supported: true,
      paired: false,
      appInstalled: false,
    );
    link.changeStatus(unpaired);
    await pumpEventQueue();
    expect(seen, [unpaired]);

    // The answer, from before the change, comes in late.
    gate.complete();
    await pumpEventQueue();
    expect(seen, [unpaired]);
  });

  test("a run sends the bound diver's state and says when", () async {
    final c = await container(bound: 'a');
    await sync(c);

    expect(link.states.single.enabled, isTrue);
    expect(link.states.single.diverName, 'a');
    expect(c.read(watchLinkLastPushedProvider)!.value, isNotNull);
  });

  test('a run applies waiting marks before it pushes', () async {
    link.inbox.add(entered('e1'));
    final c = await container(bound: 'a');
    await sync(c);

    expect(await draftCount('a'), 1);
    expect(link.acked, ['e1']);
    // The push that follows already knows the dive is open.
    expect(link.states.last.inWaterSince, isNotNull);
  });

  test('something arriving from the watch is one more run', () async {
    final c = await container(bound: 'a');
    await sync(c);
    expect(await draftCount('a'), 0);

    // What the app does on the link's inbox event.
    link.inbox.add(entered('e1'));
    c.invalidate(watchLinkSyncProvider);
    await c.read(watchLinkSyncProvider.future);

    expect(await draftCount('a'), 1);
  });

  test('marks that waited while the link was off are applied when it is '
      'turned on, for that diver', () async {
    link.inbox.add(entered('e1'));
    final c = await container();
    await sync(c);
    expect(await draftCount('a'), 0);
    expect(await draftCount('b'), 0);
    expect(link.acked, isEmpty);
    expect(link.states.single.enabled, isFalse);

    await c.read(watchLinkSettingsProvider.notifier).enable('b');
    await c.read(watchLinkSyncProvider.future);

    expect(await draftCount('b'), 1);
    expect(await draftCount('a'), 0);
    expect(link.states.last.enabled, isTrue);
    expect(link.states.last.diverName, 'b');
  });

  /// Lets a change tick, held back to gather a burst, reach the sync, and
  /// the run it starts finish.
  Future<void> settle(ProviderContainer container) async {
    await Future<void>.delayed(
      DiveRepository.changeTickDebounce + const Duration(milliseconds: 200),
    );
    await container.read(watchLinkSyncProvider.future);
  }

  test('a profile written after its dive is one more run', () async {
    // A sync pull writes a dive's profile after the dive, and the no-fly
    // time depends on it: the watch must not keep the shorter wait.
    final c = await container(bound: 'a');
    await sync(c);
    final before = link.states.length;

    await db.customUpdate(
      'DELETE FROM dive_profile_events',
      updates: {db.diveProfileEvents},
    );
    await settle(c);

    expect(link.states, hasLength(before + 1));
  });

  test('a burst of site writes is one more run, not one each', () async {
    final c = await container(bound: 'a');
    await sync(c);
    final before = link.states.length;
    final sites = SiteRepository();

    for (var i = 0; i < 5; i++) {
      await sites.createSite(
        DiveSite(
          id: 's$i',
          diverId: 'a',
          name: 'Site $i',
          location: GeoPoint(47.0 + i, -122.0),
        ),
      );
      // Each write is its own transaction, and frames pass between them.
      await pumpEventQueue();
    }
    await settle(c);

    expect(link.states, hasLength(before + 1));
    expect(link.siteLists.last.sites, hasLength(5));
  });

  test('a renamed diver is one more run, with the new name', () async {
    final c = await container(bound: 'a');
    await sync(c);

    await (db.update(db.divers)..where((d) => d.id.equals('a'))).write(
      const DiversCompanion(name: Value('Alex')),
    );
    await settle(c);

    expect(link.states.last.diverName, 'Alex');
  });

  test('a bound diver deleted while the app runs turns the link off', () async {
    final c = await container(bound: 'a');
    await sync(c);
    expect(link.states.last.enabled, isTrue);

    await (db.delete(db.divers)..where((d) => d.id.equals('a'))).go();
    await settle(c);
    await settle(c);

    expect(c.read(watchLinkSettingsProvider), isNull);
    expect(link.states.last.enabled, isFalse);
  });

  test('a link left on for a diver who is gone is turned off', () async {
    final c = await container(bound: 'ghost');
    expect(c.read(watchLinkSettingsProvider), 'ghost');

    await c.read(watchLinkSettingsProvider.notifier).verifyBoundDiver();

    expect(c.read(watchLinkSettingsProvider), isNull);
    await sync(c);
    expect(link.states.single.enabled, isFalse);
  });
}
