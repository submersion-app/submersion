import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_coordinator.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_applier.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_ledger.dart';
import 'package:submersion/features/watch_companion/data/services/watch_site_catalog_builder.dart';
import 'package:submersion/features/watch_companion/data/services/watch_state_builder.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';

import '../../../helpers/test_database.dart';
import '../fakes/fake_watch_link_service.dart';

/// Keeping the watch in step with the logbook (issue #637, spec 3).
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late DiveDraftRepository drafts;
  late SiteRepository sites;
  late SharedPreferences prefs;
  late FakeWatchLinkService link;
  String? bound;
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;
  final now = DateTime(2026, 7, 17, 12);

  DateTime instant(int hour, [int minute = 0]) =>
      DateTime(2026, 7, 17, hour, minute).toUtc();
  DateTime wall(int hour, [int minute = 0]) =>
      DateTime.utc(2026, 7, 17, hour, minute);

  WatchMark entered(String id, DateTime at) =>
      WatchMark(id: id, action: WatchMarkAction.entered, at: at);
  WatchMark surfaced(String id, DateTime at, String enteredId) => WatchMark(
    id: id,
    action: WatchMarkAction.surfaced,
    at: at,
    enteredId: enteredId,
  );

  WatchLinkCoordinator coordinator() {
    final coordinator = WatchLinkCoordinator(
      link: link,
      states: WatchStateBuilder(
        dives: dives,
        settingsFor: (diverId) async => diverId == 'b'
            ? const AppSettings(distanceUnit: DistanceUnit.miles)
            : const AppSettings(),
        diverName: (diverId) async => diverId,
      ),
      catalogs: WatchSiteCatalogBuilder(
        sites: sites,
        features: SiteFeatureRepository(),
      ),
      applier: WatchMarkApplier(
        drafts: drafts,
        dives: dives,
        ledger: WatchMarkLedger(prefs),
        marks: DiveMarkService(
          drafts: drafts,
          recordedPoints: () async => const [],
        ),
      ),
      prefs: prefs,
      boundDiverId: () => bound,
      diverExists: (id) async =>
          await (db.select(
            db.divers,
          )..where((d) => d.id.equals(id))).getSingleOrNull() !=
          null,
      now: () => now,
    );
    addTearDown(coordinator.dispose);
    return coordinator;
  }

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    drafts = DiveDraftRepository(dives: dives);
    sites = SiteRepository();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    link = FakeWatchLinkService();
    addTearDown(link.dispose);
    bound = 'a';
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

  group('push', () {
    test("sends the bound diver's state and the site list", () async {
      await sites.createSite(
        const DiveSite(
          id: 's1',
          diverId: 'a',
          name: 'Octopus Hole',
          location: GeoPoint(47.61, -122.31),
          shoreBearingDeg: 275,
        ),
      );
      await drafts.createDraft(diverId: 'a', entryTime: wall(11, 30));

      final c = coordinator();
      await c.push();

      final state = link.states.single;
      expect(state.enabled, isTrue);
      expect(state.diverName, 'a');
      expect(state.inWaterSince, isNotNull);
      expect(state.computedAt, now.toUtc());
      expect(link.siteLists.single.sites.single.shoreBearingDeg, 275);
      expect(state.sitesHash, link.siteLists.single.hash);
      expect(c.lastPushed.value, now);
    });

    test('sends an unchanged site list once, a changed one again', () async {
      await sites.createSite(
        const DiveSite(
          id: 's1',
          diverId: 'a',
          name: 'Octopus Hole',
          location: GeoPoint(47.61, -122.31),
        ),
      );
      final c = coordinator();

      await c.push();
      await c.push();
      expect(link.states, hasLength(2));
      expect(link.siteLists, hasLength(1));

      final site = (await sites.getSiteById('s1'))!;
      await sites.updateSite(site.copyWith(shoreBearingDeg: 90));
      await c.push();
      expect(link.siteLists, hasLength(2));
      expect(link.states.last.sitesHash, link.siteLists.last.hash);
    });

    test('sends the site list again when the watch asks', () async {
      final c = coordinator();
      await c.push();
      expect(link.siteLists, hasLength(1));

      link.sitesRequested = true;
      await c.push();

      expect(link.siteLists, hasLength(2));
      expect(link.sitesRequested, isFalse);
    });

    test('a site list the watch asked for and did not get is sent '
        'again', () async {
      final c = coordinator();
      await c.push();
      expect(link.siteLists, hasLength(1));

      // The request is taken, and then the send fails.
      link.sitesRequested = true;
      link.sitesFailure = StateError('session not active');
      await c.push();
      expect(link.siteLists, hasLength(1));

      await c.push();
      expect(link.siteLists, hasLength(2));
    });

    test('the site list is remembered across a relaunch', () async {
      await coordinator().push();
      await coordinator().push();

      expect(link.siteLists, hasLength(1));
    });

    test("another diver being bound sends that diver's values", () async {
      bound = 'b';
      await coordinator().push();

      expect(link.states.single.diverName, 'b');
      expect(link.states.single.distanceUnit, DistanceUnit.miles);
    });

    test('with the watch app not installed nothing is sent', () async {
      link.current = const WatchLinkStatus(
        supported: true,
        paired: true,
        appInstalled: false,
      );

      await coordinator().push();

      expect(link.states, isEmpty);
    });

    test('with no watch paired nothing is sent', () async {
      link.current = const WatchLinkStatus(
        supported: true,
        paired: false,
        appInstalled: false,
      );

      await coordinator().push();

      expect(link.states, isEmpty);
      expect(link.siteLists, isEmpty);
    });

    test(
      'with the link off the watch is told once, and no diver is sent',
      () async {
        bound = null;
        final c = coordinator();

        await c.push();
        await c.push();

        expect(link.states, hasLength(1));
        expect(link.states.single.enabled, isFalse);
        expect(link.states.single.diverName, isEmpty);
        expect(link.siteLists, isEmpty);
        expect(c.lastPushed.value, isNull);
      },
    );

    test('turning the link off after it was on tells the watch', () async {
      final c = coordinator();
      await c.push();
      bound = null;

      await c.push();

      expect(link.states.map((s) => s.enabled), [true, false]);
    });

    test('turning the link back on sends the site list afresh', () async {
      final c = coordinator();
      await c.push();
      bound = null;
      await c.push();
      bound = 'b';

      await c.push();

      expect(link.states.last.diverName, 'b');
      expect(link.siteLists, hasLength(2));
    });

    test('a bound diver who no longer exists is the link off', () async {
      bound = 'gone';

      await coordinator().push();

      expect(link.states.single.enabled, isFalse);
    });

    test('a failed push is not an error and is not recorded', () async {
      link.pushFailure = StateError('watch out of reach');
      final c = coordinator();

      await c.push();
      expect(link.states, isEmpty);
      expect(c.lastPushed.value, isNull);

      await c.push();
      expect(link.states, hasLength(1));
    });
  });

  group('marks', () {
    test('are applied in order and acknowledged', () async {
      link.inbox.addAll([
        entered('e1', instant(9)),
        surfaced('s1', instant(9, 45), 'e1'),
        entered('e2', instant(11)),
        surfaced('s2', instant(11, 40), 'e2'),
      ]);

      await coordinator().drainMarks();

      expect(link.acked, ['e1', 's1', 'e2', 's2']);
      expect(link.inbox, isEmpty);
      final all = await drafts.getDrafts(diverId: 'a');
      expect(all, hasLength(2));
      expect(
        all.map((d) => d.exitTime),
        containsAll([wall(9, 45), wall(11, 40)]),
      );
    });

    test('go to the bound diver, whoever else exists', () async {
      bound = 'b';
      link.inbox.add(entered('e1', instant(9)));

      await coordinator().drainMarks();

      expect(await drafts.getDrafts(diverId: 'b'), hasLength(1));
      expect(await drafts.getDrafts(diverId: 'a'), isEmpty);
    });

    test('go to the diver they name, whoever the watch belongs to by '
        'then', () async {
      // The watch was handed from a to b before its marks arrived.
      bound = 'b';
      link.inbox.add(
        WatchMark(
          id: 'e1',
          action: WatchMarkAction.entered,
          at: instant(9),
          diverId: 'a',
        ),
      );
      link.inbox.add(
        WatchMark(
          id: 's1',
          action: WatchMarkAction.surfaced,
          at: instant(9, 40),
          enteredId: 'e1',
          diverId: 'a',
        ),
      );

      await coordinator().drainMarks();

      final dive = (await drafts.getDrafts(diverId: 'a')).single;
      expect(dive.exitTime, wall(9, 40));
      expect(await drafts.getDrafts(diverId: 'b'), isEmpty);
      expect(link.acked, ['e1', 's1']);
    });

    test('for a diver who is gone are dropped, and hold nothing up', () async {
      link.inbox.add(
        WatchMark(
          id: 'e1',
          action: WatchMarkAction.entered,
          at: instant(9),
          diverId: 'gone',
        ),
      );
      link.inbox.add(entered('e2', instant(11)));

      await coordinator().drainMarks();

      expect(link.acked, ['e1', 'e2']);
      // Filed under nobody else.
      expect(await drafts.getDrafts(), hasLength(1));
      expect(await drafts.getDrafts(diverId: 'a'), hasLength(1));
    });

    test('that name a diver still wait while the link is off', () async {
      bound = null;
      link.inbox.add(
        WatchMark(
          id: 'e1',
          action: WatchMarkAction.entered,
          at: instant(9),
          diverId: 'a',
        ),
      );

      await coordinator().drainMarks();

      expect(link.acked, isEmpty);
      expect(await drafts.getDrafts(), isEmpty);
    });

    test('wait, unapplied, while the link is off', () async {
      bound = null;
      link.inbox.add(entered('e1', instant(9)));

      await coordinator().drainMarks();

      expect(link.acked, isEmpty);
      expect(link.inbox, hasLength(1));
      expect(await drafts.getDrafts(), isEmpty);
    });

    test(
      'wait when the bound diver was deleted, and are filed under no one',
      () async {
        bound = 'gone';
        link.inbox.add(entered('e1', instant(9)));

        await coordinator().drainMarks();

        expect(link.acked, isEmpty);
        expect(await drafts.getDrafts(), isEmpty);
      },
    );

    test('kept waiting are applied once the link is on', () async {
      bound = null;
      link.inbox.add(entered('e1', instant(9)));
      final c = coordinator();
      await c.drainMarks();

      bound = 'a';
      await c.drainMarks();

      expect(link.acked, ['e1']);
      expect(await drafts.getDrafts(diverId: 'a'), hasLength(1));
    });

    test('delivered twice make one draft', () async {
      final c = coordinator();
      link.inbox.add(entered('e1', instant(9)));
      await c.drainMarks();
      // The acknowledgement was lost: the watch side still holds it.
      link.inbox.add(entered('e1', instant(9)));

      await c.drainMarks();

      expect(await drafts.getDrafts(diverId: 'a'), hasLength(1));
      expect(link.inbox, isEmpty);
    });

    test(
      'a mark that fails stops the run, and nothing after it is applied',
      () async {
        link.inbox.addAll([
          entered('e1', instant(9)),
          surfaced('s1', instant(9, 45), 'e1'),
        ]);
        // The database goes away after the first mark is read.
        final c = coordinator();
        await tearDownTestDatabase();

        await c.drainMarks();

        expect(link.acked, isEmpty);
        expect(link.inbox.map((m) => m.id), ['e1', 's1']);

        // Put a database back for tearDown.
        db = await setUpTestDatabase();
      },
    );

    test('pushes asked for while one waits go out as one', () async {
      // A burst of site writes asks once per write; the list is built once.
      final c = coordinator();

      await Future.wait([c.push(), c.push(), c.push()]);

      expect(link.states, hasLength(1));
      // Asked for afterwards, it is a push of its own.
      await c.push();
      expect(link.states, hasLength(2));
    });

    test('a push asked for while one is running follows it', () async {
      // The one running may already have read the logbook, so it cannot
      // stand for a change made since.
      final c = coordinator();
      final gate = Completer<void>();
      link.statusGate = gate;
      final first = c.push();
      await pumpEventQueue();

      final second = c.push();
      link.statusGate = null;
      gate.complete();
      await Future.wait([first, second]);

      expect(link.states, hasLength(2));
    });

    test('runs of marks asked for while one waits are one run', () async {
      final c = coordinator();

      await Future.wait([c.drainMarks(), c.drainMarks(), c.drainMarks()]);

      expect(link.markQuestions, 1);
      await c.drainMarks();
      expect(link.markQuestions, 2);
    });

    test('a push and a run of marks do not overlap', () async {
      link.inbox.addAll([
        entered('e1', instant(9)),
        surfaced('s1', instant(9, 45), 'e1'),
      ]);
      final c = coordinator();

      await Future.wait([c.drainMarks(), c.push()]);

      // The push ran after the marks, so it reports their dive.
      expect(link.states.single.lastSurfacedAt, isNotNull);
    });
  });
}
