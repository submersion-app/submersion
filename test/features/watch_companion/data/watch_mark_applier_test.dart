import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_applier.dart';
import 'package:submersion/features/watch_companion/data/services/watch_mark_ledger.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';

import '../../../helpers/test_database.dart';

/// Watch marks placed on the bound diver's dives (issue #637, spec 2b).
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late DiveDraftRepository drafts;
  late SharedPreferences prefs;
  late WatchMarkApplier applier;
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;

  /// A true instant on the test day, [hour]:[minute] on the device's clock.
  DateTime instant(int hour, [int minute = 0]) =>
      DateTime(2026, 7, 17, hour, minute).toUtc();

  /// The same moment as dive times store it: clock digits flagged UTC.
  DateTime wall(int hour, [int minute = 0]) =>
      DateTime.utc(2026, 7, 17, hour, minute);

  const fixIn = GeoPoint(47.61, -122.31);
  const fixOut = GeoPoint(47.62, -122.32);

  WatchMark entered(String id, DateTime at, {GeoPoint? position = fixIn}) =>
      WatchMark(
        id: id,
        action: WatchMarkAction.entered,
        at: at,
        position: position,
        accuracyMeters: position == null ? null : 8,
        fixAt: position == null ? null : at,
      );

  WatchMark surfaced(
    String id,
    DateTime at, {
    required String? enteredId,
    GeoPoint? position = fixOut,
  }) => WatchMark(
    id: id,
    action: WatchMarkAction.surfaced,
    at: at,
    enteredId: enteredId,
    position: position,
    accuracyMeters: position == null ? null : 8,
    fixAt: position == null ? null : at,
  );

  WatchMarkApplier newApplier() => WatchMarkApplier(
    drafts: drafts,
    dives: dives,
    ledger: WatchMarkLedger(prefs),
    marks: DiveMarkService(
      drafts: drafts,
      recordedPoints: () async => const [],
    ),
  );

  Future<List<Dive>> draftsOf(String diverId) =>
      drafts.getDrafts(diverId: diverId);

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    drafts = DiveDraftRepository(dives: dives);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    applier = newApplier();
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

  test('entered makes a draft at the watch time and position', () async {
    final outcome = await applier.apply(
      entered('e1', instant(10)),
      diverId: 'a',
    );

    expect(outcome, WatchMarkOutcome.createdDraft);
    final draft = (await draftsOf('a')).single;
    expect(draft.isDraft, isTrue);
    expect(draft.entryTime, wall(10));
    expect(draft.exitTime, isNull);
    expect(draft.entryLocation, fixIn);
  });

  test('times land on the phone wall clock', () async {
    // Holds in any zone the tests run in: the stored digits are the
    // device's clock digits for that instant.
    final at = instant(10, 7);
    await applier.apply(entered('e1', at), diverId: 'a');

    final draft = (await draftsOf('a')).single;
    expect(draft.entryTime, asWallClockUtc(at.toLocal()));
    expect(fromWallClockUtc(draft.entryTime!).toUtc(), at);
  });

  test('a mark that carries its zone is logged in that clock time', () async {
    // 02:00 UTC tapped eight hours east is 10:00 there, wherever the phone
    // is when it reads the mark.
    final tapped = DateTime.utc(2026, 7, 17, 2);
    await applier.apply(
      WatchMark(
        id: 'e1',
        action: WatchMarkAction.entered,
        at: tapped,
        utcOffset: const Duration(hours: 8),
      ),
      diverId: 'a',
    );
    await applier.apply(
      WatchMark(
        id: 's1',
        action: WatchMarkAction.surfaced,
        at: tapped.add(const Duration(minutes: 45)),
        enteredId: 'e1',
        utcOffset: const Duration(hours: 8),
      ),
      diverId: 'a',
    );

    final draft = (await draftsOf('a')).single;
    expect(draft.entryTime, wall(10));
    expect(draft.exitTime, wall(10, 45));
  });

  test(
    'surfaced closes its own draft with the watch time and position',
    () async {
      await applier.apply(entered('e1', instant(10)), diverId: 'a');
      final outcome = await applier.apply(
        surfaced('s1', instant(10, 45), enteredId: 'e1'),
        diverId: 'a',
      );

      expect(outcome, WatchMarkOutcome.closedDraft);
      final draft = (await draftsOf('a')).single;
      expect(draft.exitTime, wall(10, 45));
      expect(draft.exitLocation, fixOut);
    },
  );

  test('a mark without a fix makes a draft with no position', () async {
    await applier.apply(
      entered('e1', instant(10), position: null),
      diverId: 'a',
    );
    await applier.apply(
      surfaced('s1', instant(10, 45), enteredId: 'e1', position: null),
      diverId: 'a',
    );

    final draft = (await draftsOf('a')).single;
    expect(draft.entryLocation, isNull);
    expect(draft.exitLocation, isNull);
    expect(draft.exitTime, wall(10, 45));
  });

  test('entered twice makes one draft', () async {
    await applier.apply(entered('e1', instant(10)), diverId: 'a');
    final again = await applier.apply(entered('e1', instant(10)), diverId: 'a');

    expect(again, WatchMarkOutcome.duplicate);
    expect(await draftsOf('a'), hasLength(1));
  });

  test('a mark delivered again after a relaunch is still one draft', () async {
    await applier.apply(entered('e1', instant(10)), diverId: 'a');
    await applier.apply(
      surfaced('s1', instant(10, 45), enteredId: 'e1'),
      diverId: 'a',
    );

    final relaunched = newApplier();
    expect(
      await relaunched.apply(entered('e1', instant(10)), diverId: 'a'),
      WatchMarkOutcome.duplicate,
    );
    expect(
      await relaunched.apply(
        surfaced('s1', instant(10, 45), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.duplicate,
    );
    expect(await draftsOf('a'), hasLength(1));
  });

  test('entered after the ledger was lost joins its own draft', () async {
    await applier.apply(entered('e1', instant(10)), diverId: 'a');
    await prefs.clear();

    final outcome = await newApplier().apply(
      entered('e1', instant(10)),
      diverId: 'a',
    );

    expect(outcome, WatchMarkOutcome.joinedDraft);
    expect(await draftsOf('a'), hasLength(1));
  });

  test(
    'surfaced after the ledger was lost closes the draft open then',
    () async {
      await applier.apply(entered('e1', instant(10)), diverId: 'a');
      await prefs.clear();

      final outcome = await newApplier().apply(
        surfaced('s1', instant(10, 45), enteredId: 'e1'),
        diverId: 'a',
      );

      expect(outcome, WatchMarkOutcome.closedDraft);
      expect((await draftsOf('a')).single.exitTime, wall(10, 45));
    },
  );

  test('entered joins a draft the phone already opened', () async {
    final phone = await drafts.createDraft(diverId: 'a', entryTime: wall(10));

    final outcome = await applier.apply(
      entered('e1', instant(10, 1)),
      diverId: 'a',
    );
    expect(outcome, WatchMarkOutcome.joinedDraft);
    final all = await draftsOf('a');
    expect(all.single.id, phone.id);
    // The phone's entry time stands; the watch adds the position it lacked.
    expect(all.single.entryTime, wall(10));
    expect(all.single.entryLocation, fixIn);

    await applier.apply(
      surfaced('s1', instant(10, 40), enteredId: 'e1'),
      diverId: 'a',
    );
    expect((await draftsOf('a')).single.exitTime, wall(10, 40));
  });

  test("the watch closing a dive the phone opened sends an entry at the "
      "phone's own time with no position, then the surfacing", () async {
    final phone = await drafts.createDraft(diverId: 'a', entryTime: wall(10));

    expect(
      await applier.apply(
        entered('e1', instant(10), position: null),
        diverId: 'a',
      ),
      WatchMarkOutcome.joinedDraft,
    );
    expect(
      await applier.apply(
        surfaced('s1', instant(10, 40), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );

    final closed = (await draftsOf('a')).single;
    expect(closed.id, phone.id);
    expect(closed.exitTime, wall(10, 40));
    // The watch was not there when the dive began: no entry position.
    expect(closed.entryLocation, isNull);
    expect(closed.exitLocation, fixOut);
  });

  test('a watch tap a moment before the phone tap is the same dive', () async {
    // The phone's draft starts five minutes after the watch's entry.
    final phone = await drafts.createDraft(
      diverId: 'a',
      entryTime: wall(10, 5),
    );

    expect(
      await applier.apply(entered('e1', instant(10)), diverId: 'a'),
      WatchMarkOutcome.joinedDraft,
    );
    expect((await draftsOf('a')).single.id, phone.id);
  });

  test('a surfacing before the joined draft began ends it where it '
      'began', () async {
    // The phone's tap came eight minutes after the watch's, and the dive
    // was called off before then: a dive never ends before it begins.
    final phone = await drafts.createDraft(
      diverId: 'a',
      entryTime: wall(10, 8),
    );
    await applier.apply(entered('e1', instant(10)), diverId: 'a');

    expect(
      await applier.apply(
        surfaced('s1', instant(10, 5), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );

    final closed = (await dives.getDiveById(phone.id))!;
    expect(closed.entryTime, wall(10, 8));
    expect(closed.exitTime, wall(10, 8));
  });

  test('a surfacing whose entry is not known never closes a draft entered '
      'after it', () async {
    final later = await drafts.createDraft(
      diverId: 'a',
      entryTime: wall(10, 8),
    );

    expect(
      await applier.apply(
        surfaced('s1', instant(10, 5), enteredId: null),
        diverId: 'a',
      ),
      WatchMarkOutcome.noTarget,
    );

    expect((await dives.getDiveById(later.id))!.exitTime, isNull);
  });

  test("a surfacing that names a diver never closes another diver's "
      'dive', () async {
    await applier.apply(entered('e1', instant(10)), diverId: 'a');
    final theirs = (await draftsOf('a')).single;

    expect(
      await applier.apply(
        WatchMark(
          id: 's1',
          action: WatchMarkAction.surfaced,
          at: instant(10, 40),
          enteredId: 'e1',
          diverId: 'b',
        ),
        diverId: 'b',
      ),
      WatchMarkOutcome.noTarget,
    );

    expect((await dives.getDiveById(theirs.id))!.exitTime, isNull);
  });

  test('a joined draft keeps a position it already has', () async {
    await drafts.createDraft(
      diverId: 'a',
      entryTime: wall(10),
      entryLocation: const GeoPoint(1, 2),
    );

    await applier.apply(entered('e1', instant(10, 1)), diverId: 'a');

    expect((await draftsOf('a')).single.entryLocation, const GeoPoint(1, 2));
  });

  test('four late marks from two dives make two drafts, beside a newer '
      'open one', () async {
    final phone = await drafts.createDraft(diverId: 'a', entryTime: wall(14));

    expect(
      await applier.apply(entered('e1', instant(9)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    expect(
      await applier.apply(
        surfaced('s1', instant(9, 45), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );
    expect(
      await applier.apply(entered('e2', instant(11)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    expect(
      await applier.apply(
        surfaced('s2', instant(11, 40), enteredId: 'e2'),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );

    final byEntry = {for (final d in await draftsOf('a')) d.entryTime: d};
    expect(byEntry, hasLength(3));
    expect(byEntry[wall(9)]!.exitTime, wall(9, 45));
    expect(byEntry[wall(11)]!.exitTime, wall(11, 40));
    // The newer dive is still open, with its own entry.
    expect(byEntry[wall(14)]!.id, phone.id);
    expect(byEntry[wall(14)]!.exitTime, isNull);
  });

  test('a logged dive covering the mark gets positions and no draft', () async {
    final logged = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );

    expect(
      await applier.apply(entered('e1', instant(10, 2)), diverId: 'a'),
      WatchMarkOutcome.filledLoggedDive,
    );
    expect(
      await applier.apply(
        surfaced('s1', instant(10, 49), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.filledLoggedExit,
    );

    expect(await draftsOf('a'), isEmpty);
    final stored = (await dives.getDiveById(logged.id))!;
    expect(stored.entryLocation, fixIn);
    expect(stored.exitLocation, fixOut);
    // The computer's times stand.
    expect(stored.entryTime, wall(10));
    expect(stored.exitTime, wall(10, 50));
    expect(stored.isDraft, isFalse);
  });

  test('a surfacing tapped long after a logged dive ended leaves its exit '
      'position empty', () async {
    final logged = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );
    await applier.apply(entered('e1', instant(10, 2)), diverId: 'a');

    // Tapped at lunch: wherever the watch is by then is not the exit.
    expect(
      await applier.apply(
        surfaced('s1', instant(12, 30), enteredId: 'e1'),
        diverId: 'a',
      ),
      WatchMarkOutcome.filledLoggedExit,
    );

    final stored = (await dives.getDiveById(logged.id))!;
    expect(stored.exitLocation, isNull);
    expect(stored.exitTime, wall(10, 50));
  });

  test('a surfacing a few minutes after a logged dive ended still gives its '
      'exit position', () async {
    final logged = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );
    await applier.apply(entered('e1', instant(10, 2)), diverId: 'a');
    await applier.apply(
      surfaced('s1', instant(10, 58), enteredId: 'e1'),
      diverId: 'a',
    );

    expect((await dives.getDiveById(logged.id))!.exitLocation, fixOut);
  });

  test('a logged dive with a runtime and no exit time ends when the '
      'runtime does', () async {
    final logged = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        runtime: const Duration(minutes: 50),
      ),
    );
    await applier.apply(entered('e1', instant(10, 2)), diverId: 'a');
    await applier.apply(
      surfaced('s1', instant(10, 52), enteredId: 'e1'),
      diverId: 'a',
    );

    expect((await dives.getDiveById(logged.id))!.exitLocation, fixOut);
  });

  test('of two logged dives close together, an entry goes to the one that '
      'starts nearest it', () async {
    Future<Dive> log(int hour, int minute, int minutes) => dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(hour, minute),
        entryTime: wall(hour, minute),
        exitTime: wall(hour, minute).add(Duration(minutes: minutes)),
      ),
    );
    final first = await log(10, 0, 30);
    final second = await log(10, 35, 30);

    // 10:28 is inside the first dive and within the tolerance before the
    // second: the second starts nearer.
    await applier.apply(entered('e2', instant(10, 28)), diverId: 'a');
    // 10:03 can only be the first.
    await applier.apply(entered('e1', instant(10, 3)), diverId: 'a');

    expect((await dives.getDiveById(second.id))!.entryLocation, fixIn);
    expect((await dives.getDiveById(first.id))!.entryLocation, fixIn);
    expect(await draftsOf('a'), isEmpty);
  });

  test('with two drafts open, a surfacing whose entry is not known closes '
      'the one entered last before it', () async {
    await applier.apply(entered('e1', instant(9)), diverId: 'a');
    final early = (await draftsOf('a')).single;
    final late = await drafts.createDraft(diverId: 'a', entryTime: wall(10));

    expect(
      await applier.apply(
        surfaced('s1', instant(10, 40), enteredId: null),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );

    expect((await dives.getDiveById(late.id))!.exitTime, wall(10, 40));
    expect((await dives.getDiveById(early.id))!.exitTime, isNull);
  });

  test('a mark just outside a logged dive still belongs to it', () async {
    // A computer's clock drifts; the fill matcher allows ten minutes.
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );

    expect(
      await applier.apply(entered('e1', instant(9, 52)), diverId: 'a'),
      WatchMarkOutcome.filledLoggedDive,
    );
    expect(await draftsOf('a'), isEmpty);
  });

  test('an entry after a logged dive ended is the next dive', () async {
    // Downloaded in a short surface interval: the tap for the second dive
    // comes minutes after the first one's end, and no entry can.
    final first = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );

    expect(
      await applier.apply(entered('e2', instant(10, 55)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    expect(
      await applier.apply(
        surfaced('s2', instant(11, 30), enteredId: 'e2'),
        diverId: 'a',
      ),
      WatchMarkOutcome.closedDraft,
    );

    final draft = (await draftsOf('a')).single;
    expect(draft.entryTime, wall(10, 55));
    final stored = (await dives.getDiveById(first.id))!;
    expect(stored.entryLocation, isNull);
    expect(stored.exitLocation, isNull);
  });

  test('a mark well clear of a logged dive makes its own draft', () async {
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );

    expect(
      await applier.apply(entered('e1', instant(13)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
  });

  test('a logged dive that already has an entry position keeps it', () async {
    final logged = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
        entryLocation: const GeoPoint(1, 2),
      ),
    );

    await applier.apply(entered('e1', instant(10, 2)), diverId: 'a');

    expect(
      (await dives.getDiveById(logged.id))!.entryLocation,
      const GeoPoint(1, 2),
    );
  });

  test("another diver's logged dive at that time is not touched", () async {
    final theirs = await dives.createDive(
      Dive(
        id: '',
        diverId: 'b',
        dateTime: wall(10),
        entryTime: wall(10),
        exitTime: wall(10, 50),
      ),
    );

    expect(
      await applier.apply(entered('e1', instant(10, 2)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    expect((await dives.getDiveById(theirs.id))!.entryLocation, isNull);
  });

  test("another diver's open draft is not joined or closed", () async {
    final theirs = await drafts.createDraft(diverId: 'b', entryTime: wall(10));

    expect(
      await applier.apply(entered('e1', instant(10, 1)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    await applier.apply(
      surfaced('s1', instant(10, 40), enteredId: 'e1'),
      diverId: 'a',
    );

    expect((await dives.getDiveById(theirs.id))!.exitTime, isNull);
    expect((await dives.getDiveById(theirs.id))!.entryLocation, isNull);
    expect((await draftsOf('a')).single.exitTime, wall(10, 40));
  });

  test('surfaced closes only its own dive', () async {
    await applier.apply(entered('e1', instant(9)), diverId: 'a');
    // A second dive of the same diver, opened on the phone and still open.
    final later = await drafts.createDraft(diverId: 'a', entryTime: wall(12));

    await applier.apply(
      surfaced('s1', instant(9, 40), enteredId: 'e1'),
      diverId: 'a',
    );

    expect((await dives.getDiveById(later.id))!.exitTime, isNull);
    final first = (await draftsOf('a')).firstWhere((d) => d.id != later.id);
    expect(first.exitTime, wall(9, 40));
  });

  test(
    'surfaced with an unknown entry and nothing open is dropped once',
    () async {
      final mark = surfaced('s9', instant(10), enteredId: 'gone');

      expect(
        await applier.apply(mark, diverId: 'a'),
        WatchMarkOutcome.noTarget,
      );
      expect(await draftsOf('a'), isEmpty);
      // Not retried on the next delivery.
      expect(
        await applier.apply(mark, diverId: 'a'),
        WatchMarkOutcome.duplicate,
      );
    },
  );

  test('surfaced again on a closed draft leaves its exit alone', () async {
    await applier.apply(entered('e1', instant(10)), diverId: 'a');
    await applier.apply(
      surfaced('s1', instant(10, 45), enteredId: 'e1'),
      diverId: 'a',
    );

    // A second surfacing for the same entry, as a different mark.
    final outcome = await applier.apply(
      surfaced('s2', instant(11, 30), enteredId: 'e1'),
      diverId: 'a',
    );

    expect(outcome, WatchMarkOutcome.filledLoggedExit);
    expect((await draftsOf('a')).single.exitTime, wall(10, 45));
  });

  test(
    'entered within two hours of a plan turns the plan into the draft',
    () async {
      final plan = await dives.createDive(
        Dive(
          id: '',
          diverId: 'a',
          dateTime: wall(10, 30),
          entryTime: wall(10, 30),
          isPlanned: true,
          notes: 'Wall dive with Sam',
        ),
      );

      expect(
        await applier.apply(entered('e1', instant(10)), diverId: 'a'),
        WatchMarkOutcome.createdDraft,
      );

      final draft = (await draftsOf('a')).single;
      expect(draft.id, plan.id);
      expect(draft.isPlanned, isFalse);
      expect(draft.entryTime, wall(10));
      expect(draft.notes, 'Wall dive with Sam');
      expect(draft.entryLocation, fixIn);
    },
  );

  test('an undived plan at that time is not a logged dive to fill', () async {
    // A plan well before the tap: too far to adopt, and never "covering".
    final plan = await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(6),
        entryTime: wall(6),
        exitTime: wall(11),
        isPlanned: true,
      ),
    );

    expect(
      await applier.apply(entered('e1', instant(10)), diverId: 'a'),
      WatchMarkOutcome.createdDraft,
    );
    expect((await dives.getDiveById(plan.id))!.entryLocation, isNull);
  });

  test('two marks applied at once are placed one at a time', () async {
    final outcomes = await Future.wait([
      applier.apply(entered('e1', instant(10)), diverId: 'a'),
      applier.apply(entered('e1', instant(10)), diverId: 'a'),
    ]);

    expect(outcomes, [
      WatchMarkOutcome.createdDraft,
      WatchMarkOutcome.duplicate,
    ]);
    expect(await draftsOf('a'), hasLength(1));
  });
}
