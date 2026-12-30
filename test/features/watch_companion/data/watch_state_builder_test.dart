import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/data/services/watch_state_builder.dart';

import '../../../helpers/test_database.dart';

/// What the phone tells the watch about its diver (issue #637, spec 3).
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late DiveDraftRepository drafts;
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;
  final askedFor = <String>[];
  var settings = const AppSettings();

  /// Noon on the test day as a true instant, and as stored clock digits.
  final now = DateTime(2026, 7, 17, 12).toUtc();
  DateTime wall(int hour, [int minute = 0]) =>
      DateTime.utc(2026, 7, 17, hour, minute);

  WatchStateBuilder builder() => WatchStateBuilder(
    dives: dives,
    settingsFor: (diverId) async {
      askedFor.add(diverId);
      return settings;
    },
    diverName: (diverId) async => diverId == 'a' ? 'Alex' : 'Blake',
  );

  Future<void> closedDraft(
    String diverId,
    DateTime entry,
    DateTime exit,
  ) async {
    final draft = await drafts.createDraft(diverId: diverId, entryTime: entry);
    await drafts.closeDraft(draft.id, exitTime: exit);
  }

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    drafts = DiveDraftRepository(dives: dives);
    askedFor.clear();
    settings = const AppSettings();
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

  test('a diver with no dives has nothing to count', () async {
    final state = await builder().build(
      diverId: 'a',
      now: now,
      sitesHash: 'h1',
    );

    expect(state.enabled, isTrue);
    expect(state.diverName, 'Alex');
    expect(state.computedAt, now);
    expect(state.inWaterSince, isNull);
    expect(state.lastSurfacedAt, isNull);
    expect(state.noFlyUntil, isNull);
    expect(state.noFlyCategory, isNull);
    expect(state.sitesHash, 'h1');
  });

  test(
    'an open draft is in the water since its entry, as an instant',
    () async {
      await drafts.createDraft(diverId: 'a', entryTime: wall(11, 30));

      final state = await builder().build(
        diverId: 'a',
        now: now,
        sitesHash: '',
      );

      expect(state.inWaterSince, fromWallClockUtc(wall(11, 30)).toUtc());
      expect(state.inWaterSince!.isUtc, isTrue);
      expect(state.lastSurfacedAt, isNull);
      // An open draft counts for no-fly from now.
      expect(state.noFlyCategory, NoFlyCategory.deco);
      expect(state.noFlyUntil, now.add(const Duration(hours: 24)));
    },
  );

  test(
    'a closed draft is a decompression dive until its readings come',
    () async {
      await closedDraft('a', wall(10), wall(10, 45));
      final surfaced = fromWallClockUtc(wall(10, 45)).toUtc();

      final state = await builder().build(
        diverId: 'a',
        now: now,
        sitesHash: '',
      );

      expect(state.inWaterSince, isNull);
      expect(state.lastSurfacedAt, surfaced);
      expect(state.noFlyCategory, NoFlyCategory.deco);
      expect(state.noFlyUntil, surfaced.add(const Duration(hours: 24)));
      expect(state.noFlyPreset, NoFlyPreset.standard);
    },
  );

  test('the strict preset doubles the wait and is sent', () async {
    settings = const AppSettings(noFlyPreset: NoFlyPreset.strict);
    await closedDraft('a', wall(10), wall(10, 45));
    final surfaced = fromWallClockUtc(wall(10, 45)).toUtc();

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.noFlyPreset, NoFlyPreset.strict);
    expect(state.noFlyUntil, surfaced.add(const Duration(hours: 48)));
  });

  test('a logged dive ends at its exit', () async {
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(9),
        entryTime: wall(9),
        exitTime: wall(9, 50),
      ),
    );

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.lastSurfacedAt, fromWallClockUtc(wall(9, 50)).toUtc());
    expect(state.noFlyCategory, NoFlyCategory.single);
  });

  test('a dive planned for later is not the last dive', () async {
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(16),
        entryTime: wall(16),
        isPlanned: true,
      ),
    );

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.lastSurfacedAt, isNull);
    expect(state.inWaterSince, isNull);
  });

  test("another diver's dives are not this diver's", () async {
    await drafts.createDraft(diverId: 'b', entryTime: wall(11, 30));
    await closedDraft('b', wall(8), wall(8, 40));

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.inWaterSince, isNull);
    expect(state.lastSurfacedAt, isNull);
    expect(state.noFlyUntil, isNull);
    expect(state.diverName, 'Alex');
  });

  test("the bound diver's units are sent, whoever is active", () async {
    settings = const AppSettings(
      distanceUnit: DistanceUnit.miles,
      timeFormat: TimeFormat.twelveHour,
    );

    final state = await builder().build(diverId: 'b', now: now, sitesHash: '');

    expect(askedFor, ['b']);
    expect(state.diverName, 'Blake');
    expect(state.distanceUnit, DistanceUnit.miles);
    expect(state.timeFormat, TimeFormat.twelveHour);
  });

  test('names the diver the state is about', () async {
    final state = await builder().build(diverId: 'b', now: now, sitesHash: '');

    expect(state.diverId, 'b');
    expect(state.diverName, 'Blake');
  });

  group('a dive in another time zone', () {
    // Pago Pago keeps UTC-11 all year. The phone's own reading of the same
    // digits is never the later one unless the phone is on UTC-12, so the
    // answer is the same wherever this runs.
    const pagoPago = GeoPoint(-14.2756, -170.7020);
    final later = DateTime.utc(2026, 7, 18, 6);

    test(
      'ended on the clock of its place, as its no-fly time counts',
      () async {
        final draft = await drafts.createDraft(
          diverId: 'a',
          entryTime: wall(9),
          entryLocation: pagoPago,
        );
        await drafts.closeDraft(draft.id, exitTime: wall(10));

        final state = await builder().build(
          diverId: 'a',
          now: later,
          sitesHash: '',
        );

        // 10:00 in Pago Pago, not 10:00 on the phone.
        final surfaced = DateTime.utc(2026, 7, 17, 21);
        expect(state.lastSurfacedAt, surfaced);
        expect(state.noFlyUntil, surfaced.add(const Duration(hours: 24)));
      },
    );

    test('an open draft began on the clock of its place', () async {
      await drafts.createDraft(
        diverId: 'a',
        entryTime: wall(9),
        entryLocation: pagoPago,
      );

      final state = await builder().build(
        diverId: 'a',
        now: later,
        sitesHash: '',
      );

      expect(state.inWaterSince, DateTime.utc(2026, 7, 17, 20));
      expect(state.lastSurfacedAt, isNull);
    });
  });

  test('a dive its computer dated a little ahead still has an end to count '
      'from, beside its no-fly time', () async {
    // A computer left on home time dates a finished dive later than now.
    // No-fly counts it, so the watch must have its surfacing too: a state
    // with a wait and no surfacing read as "ready to dive".
    final entry = asWallClockUtc(now.toLocal()).add(const Duration(hours: 2));
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: entry,
        entryTime: entry,
        exitTime: entry.add(const Duration(minutes: 45)),
      ),
    );

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.noFlyUntil, isNotNull);
    expect(
      state.lastSurfacedAt,
      now.add(const Duration(hours: 2, minutes: 45)),
    );
  });

  test('a dive older than the no-fly window is still the last dive', () async {
    // The watch closes a dive of its own from this, however long ago.
    final entry = wall(9).subtract(const Duration(days: 10));
    final exit = wall(9, 50).subtract(const Duration(days: 10));
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: entry,
        entryTime: entry,
        exitTime: exit,
      ),
    );

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.lastSurfacedAt, fromWallClockUtc(exit).toUtc());
    expect(state.noFlyUntil, isNull);
  });

  test('a wait that has run out is not sent', () async {
    await dives.createDive(
      Dive(
        id: '',
        diverId: 'a',
        dateTime: wall(9).subtract(const Duration(days: 1)),
        entryTime: wall(9).subtract(const Duration(days: 1)),
        exitTime: wall(9, 50).subtract(const Duration(days: 1)),
      ),
    );

    final state = await builder().build(diverId: 'a', now: now, sitesHash: '');

    expect(state.lastSurfacedAt, isNotNull);
    expect(state.noFlyUntil, isNull);
    expect(state.noFlyCategory, isNull);
  });
}
