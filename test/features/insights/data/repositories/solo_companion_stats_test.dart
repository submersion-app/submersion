import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/data/repositories/observation_inputs_queries.dart';
import 'package:submersion/features/insights/domain/observations/observation_inputs.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5978: a companion whose role on a dive is Solo says nobody dived
/// together, so the Solo vs Buddy card counts the dive as solo, while the
/// buddy rankings keep counting the companion. Every dive belongs to diver A.
///
/// - a: Kai as Solo; no own role.
/// - b: Kai as Solo; own role Solo.
/// - c: Kai and Mo, both as Solo; no own role.
/// - d: Kai as Solo and Ana as Buddy; no own role.
/// - e: nobody; no own role.
/// - f: Kai as Solo; free-text buddy "Kai", as an import writes it beside
///   the link; no own role.
/// - g: Kai as Solo and Sam as Other Diver; no own role.
/// - h: Ana as Buddy; no own role.
/// - i: Sam as Other Diver; no own role.
/// - j: Kai as Solo; own role Instructor.
/// - k: nobody linked; free-text buddy naming someone; no own role.
/// - l: Sam as Other Diver; free-text buddy "Lou", who is not linked; no own
///   role.
/// - m: Kai as Solo; free-text buddy "Kai, Lou"; no own role.
/// - n: Sam as Other Diver; free-text buddy "Sam"; own role Solo.
/// - o: Sam as Other Diver, linked twice as older data can hold it; free-text
///   buddy "Sam Berg, Sam Lund", so one of the two is not linked; own role
///   Solo.
/// - p: two people named Sam as Other Divers; free-text buddy "Sam Berg, Sam
///   Lund"; own role Solo.
void main() {
  late AppDatabase db;
  late InsightsRepository repository;
  final now = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('A'),
            name: const Value('A'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    const ownRoles = {
      'b': DiveRole.soloId,
      'j': DiveRole.instructorId,
      'n': DiveRole.soloId,
      'o': DiveRole.soloId,
      'p': DiveRole.soloId,
    };
    for (final (i, id) in 'abcdefghijklmnop'.split('').indexed) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diverId: const Value('A'),
              diverRole: Value(ownRoles[id]),
              buddy: Value(switch (id) {
                'f' => 'Kai',
                'k' || 'l' => 'Lou',
                'm' => 'Kai, Lou',
                'n' => 'Sam',
                'o' || 'p' => 'Sam Berg, Sam Lund',
                _ => null,
              }),
              diveDateTime: Value(now + i * 86400000),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
    for (final (id, name) in [
      ('kai', 'Kai'),
      ('mo', 'Mo'),
      ('ana', 'Ana'),
      ('sam', 'Sam'),
      ('sam2', 'Sam'),
    ]) {
      await db
          .into(db.buddies)
          .insert(
            BuddiesCompanion(
              id: Value(id),
              diverId: const Value('A'),
              name: Value(name),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
    var n = 0;
    Future<void> link(String dive, String buddy, String role) => db
        .into(db.diveBuddies)
        .insert(
          DiveBuddiesCompanion(
            id: Value('l${n++}'),
            diveId: Value(dive),
            buddyId: Value(buddy),
            role: Value(role),
            createdAt: Value(now),
          ),
        );
    for (final dive in ['a', 'b', 'c', 'd', 'f', 'g', 'j', 'm']) {
      await link(dive, 'kai', DiveRole.soloId);
    }
    await link('c', 'mo', DiveRole.soloId);
    await link('d', 'ana', DiveRole.buddyId);
    await link('g', 'sam', DiveRole.otherDiverId);
    await link('h', 'ana', DiveRole.buddyId);
    for (final dive in ['i', 'l', 'n', 'o', 'o', 'p']) {
      await link(dive, 'sam', DiveRole.otherDiverId);
    }
    await link('p', 'sam2', DiveRole.otherDiverId);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test(
    'Solo vs buddy counts a dive whose companions are all Solo as solo',
    () async {
      final counts = await repository.getSoloVsBuddyCount(diverId: 'A');
      expect(counts, (solo: 7, buddy: 6, notRecorded: 3));
    },
  );

  test('Solo vs buddy drill-in opens the same dives it counts', () async {
    final ids = await repository.getSoloVsBuddyDiveIds(diverId: 'A');
    expect(ids.solo.toSet(), {'a', 'b', 'c', 'f', 'g', 'n', 'p'});
    expect(ids.buddy.toSet(), {'d', 'h', 'k', 'l', 'm', 'o'});
    expect(ids.notRecorded.toSet(), {'e', 'i', 'j'});
  });

  test('focus factor rows read a Solo companion as a solo dive', () async {
    final rows = await repository.getFocusFactorRows(
      diverId: 'A',
      visibilityScales: const VisibilityScales.uniform(
        VisibilityScale.tropical,
      ),
    );
    expect(
      {for (final r in rows) r.diveId: r.buddyKey},
      {
        'a': 'solo',
        'b': 'solo',
        'c': 'solo',
        'd': 'buddy',
        'e': null,
        'f': 'solo',
        'g': 'solo',
        'h': 'buddy',
        'i': null,
        'j': null,
        'k': 'buddy',
        'l': 'buddy',
        'm': 'buddy',
        'n': 'solo',
        'o': 'buddy',
        'p': 'solo',
      },
    );
  });

  test('Top Buddies keeps counting a Solo companion', () async {
    final top = await repository.getTopBuddies(diverId: 'A');
    expect(
      {for (final r in top) r.name: r.count},
      {'Kai': 8, 'Ana': 2, 'Mo': 1},
    );
  });

  test('observation inputs keep a Solo companion as a dive buddy', () async {
    final dives = await ObservationInputsQueries().dives(diverId: 'A');
    final byId = {for (final d in dives) d.id: d.buddies};
    expect(byId['a'], const [ObservationBuddy(id: 'kai', name: 'Kai')]);
    expect(byId['i'], const <ObservationBuddy>[]);
  });
}
