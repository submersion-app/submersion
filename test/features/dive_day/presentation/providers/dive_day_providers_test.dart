import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// Serves [dives] to the range read and counts the reads.
class _Dives extends Fake implements DiveRepository {
  var dives = <Dive>[];
  final changes = StreamController<void>.broadcast();
  final reads = <({DateTime start, DateTime end, String? diverId})>[];
  final draftReads = <String?>[];

  @override
  Stream<void> watchDivesChanges() => changes.stream;

  @override
  Future<List<Dive>> getDraftDives({String? diverId}) async {
    draftReads.add(diverId);
    return [
      for (final dive in dives)
        if (dive.isDraft) dive,
    ];
  }

  @override
  Future<List<Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async {
    reads.add((start: start, end: end, diverId: diverId));
    return [
      for (final dive in dives)
        if (!dive.dateTime.isBefore(start) && !dive.dateTime.isAfter(end)) dive,
    ];
  }
}

Dive _dive(String id, DateTime entry, {DateTime? exit}) =>
    Dive(id: id, dateTime: entry, entryTime: entry, exitTime: exit);

/// The Dive day page's clock and its list of the day's dives (#6052).
void main() {
  late _Dives repo;
  late StreamController<DateTime> clock;

  Future<ProviderContainer> container({String? diverId = 'a'}) async {
    final container = ProviderContainer(
      overrides: [
        ...(await getBaseOverrides()).cast(),
        diveRepositoryProvider.overrideWithValue(repo),
        diveDayClockProvider.overrideWith((ref) => clock.stream),
      ],
    );
    addTearDown(container.dispose);
    if (diverId != null) {
      await container
          .read(currentDiverIdProvider.notifier)
          .setCurrentDiver(diverId);
    }
    // Keep the auto-disposed providers alive for the test.
    container.listen(diveDayDivesProvider, (_, _) {});
    return container;
  }

  setUp(() {
    repo = _Dives();
    clock = StreamController<DateTime>.broadcast();
  });
  tearDown(() async {
    await repo.changes.close();
    await clock.close();
  });

  test('today is the calendar day of the clock, at midnight', () async {
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 14, 30, 5));
    await pumpEventQueue();
    expect(c.read(diveDayTodayProvider), DateTime.utc(2026, 12, 22));
  });

  test(
    'the dives of the day are read for the current diver, a day either side',
    () async {
      repo.dives = [
        _dive('late', DateTime.utc(2026, 12, 22, 13)),
        _dive(
          'early',
          DateTime.utc(2026, 12, 22, 9),
          exit: DateTime.utc(2026, 12, 22, 10),
        ),
        _dive(
          'yesterday',
          DateTime.utc(2026, 12, 21, 9),
          exit: DateTime.utc(2026, 12, 21, 10),
        ),
      ];
      final c = await container();
      clock.add(DateTime.utc(2026, 12, 22, 14));
      await pumpEventQueue();

      final dives = await c.read(diveDayDivesProvider.future);
      expect(dives.map((d) => d.id), ['early', 'late']);
      expect(repo.reads.last.diverId, 'a');
      expect(repo.reads.last.start, DateTime.utc(2026, 12, 21));
      expect(repo.reads.last.end.isBefore(DateTime.utc(2026, 12, 23)), isTrue);
      expect(
        repo.reads.last.end.isAfter(DateTime.utc(2026, 12, 22, 23, 59)),
        isTrue,
      );
    },
  );

  test('a draft left open for days and surfaced today is one of the dives of '
      'the day', () async {
    repo.dives = [
      Dive(
        id: 'forgotten',
        dateTime: DateTime.utc(2026, 12, 19, 16),
        entryTime: DateTime.utc(2026, 12, 19, 16),
        exitTime: DateTime.utc(2026, 12, 22, 8, 5),
        isDraft: true,
      ),
      _dive(
        'today',
        DateTime.utc(2026, 12, 22, 9),
        exit: DateTime.utc(2026, 12, 22, 10),
      ),
    ];
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 14));
    await pumpEventQueue();

    final dives = await c.read(diveDayDivesProvider.future);

    expect(dives.map((d) => d.id), ['forgotten', 'today']);
    expect(repo.draftReads.last, 'a');
  });

  test('a draft read both ways is listed once', () async {
    repo.dives = [
      Dive(
        id: 'draft',
        dateTime: DateTime.utc(2026, 12, 22, 9),
        entryTime: DateTime.utc(2026, 12, 22, 9),
        exitTime: DateTime.utc(2026, 12, 22, 10),
        isDraft: true,
      ),
    ];
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 14));
    await pumpEventQueue();

    final dives = await c.read(diveDayDivesProvider.future);

    expect(dives.map((d) => d.id), ['draft']);
  });

  test('with no current diver the list is empty and nothing is read', () async {
    repo.dives = [_dive('x', DateTime.utc(2026, 12, 22, 9))];
    final c = await container(diverId: null);
    clock.add(DateTime.utc(2026, 12, 22, 14));
    await pumpEventQueue();

    expect(await c.read(diveDayDivesProvider.future), isEmpty);
    expect(repo.reads, isEmpty);
  });

  test('a change to the dives re-reads the list', () async {
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 14));
    await pumpEventQueue();
    expect(await c.read(diveDayDivesProvider.future), isEmpty);

    repo.dives = [_dive('new', DateTime.utc(2026, 12, 22, 14, 5))];
    repo.changes.add(null);
    await pumpEventQueue();

    final dives = await c.read(diveDayDivesProvider.future);
    expect(dives.map((d) => d.id), ['new']);
  });

  test('a clock tick within the day does not re-read the list', () async {
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 14));
    await pumpEventQueue();
    await c.read(diveDayDivesProvider.future);
    final reads = repo.reads.length;

    clock.add(DateTime.utc(2026, 12, 22, 14, 0, 1));
    clock.add(DateTime.utc(2026, 12, 22, 14, 0, 2));
    await pumpEventQueue();
    await c.read(diveDayDivesProvider.future);

    expect(repo.reads.length, reads);
  });

  test('past midnight the list follows the new day without a reopen', () async {
    repo.dives = [
      _dive(
        'day22',
        DateTime.utc(2026, 12, 22, 9),
        exit: DateTime.utc(2026, 12, 22, 10),
      ),
      _dive(
        'night',
        DateTime.utc(2026, 12, 22, 23, 40),
        exit: DateTime.utc(2026, 12, 23, 0, 30),
      ),
    ];
    final c = await container();
    clock.add(DateTime.utc(2026, 12, 22, 23, 59, 59));
    await pumpEventQueue();
    expect((await c.read(diveDayDivesProvider.future)).map((d) => d.id), [
      'day22',
      'night',
    ]);

    clock.add(DateTime.utc(2026, 12, 23, 0, 30, 1));
    await pumpEventQueue();

    expect(c.read(diveDayTodayProvider), DateTime.utc(2026, 12, 23));
    expect((await c.read(diveDayDivesProvider.future)).map((d) => d.id), [
      'night',
    ]);
  });
}
