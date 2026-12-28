import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/course_instructor_writes.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Training courses and their requirements, as the course pages keep them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> make(String entity, Map<String, Object?> values) async =>
      (await h.run([createOp(entity, values)])).created.single.id;

  Future<String> course([String name = 'Rescue']) =>
      make('courses', {'name': name, 'start_date': '2024-03-01'});

  Map<String, Object?> link(String relation, List<String> add) => {
    'op': 'update',
    'relations': {
      relation: {'add': add},
    },
  };

  Future<String> requirement(String courseId, String kind) => make(
    'course_requirements',
    {'course_id': courseId, 'name': 'Req', 'kind': kind},
  );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test(
    'a course is created, edited and deleted with its reach listed',
    () async {
      final plan = await h.preview([
        createOp('courses', {
          'name': ' AOW ',
          'start_date': '2024-03-01',
          'from_template': 'advanced-open-water',
        }),
      ]);
      final create = plan.items.single;
      expect(create.fields['agency']!.newValue, 'padi');
      expect(create.alsoCreates, {'course_requirements': 4});
      final id = (await h.apply(plan)).created.single.id;
      expect((await h.one('courses', id))!['name'], 'AOW');

      await h.run([
        {
          ...updateOp('courses', id, {
            'location': ' Reef Shop ',
            'completion_date': '2024-03-04',
          }),
          ...link('dive_ids', ['d1']),
        },
      ]);
      final edited = (await h.one('courses', id))!;
      expect(
        [edited['location'], edited['completion_date']],
        ['Reef Shop', '2024-03-04'],
      );

      final again = await h.preview([
        updateOp('courses', id, {'from_template': 'rescue-diver'}),
      ]);
      expect(again.items.single.block!.reason, BlockReason.duplicateRecord);

      final drop = await h.preview([deleteOp('courses', id)]);
      final reach = drop.items.single.reach;
      expect(reach.parts['course_requirements'], 4);
      expect(drop.items.single.alsoChanges, {'dives': 1});
      await h.apply(drop);
      expect(await h.one('courses', id), isNull);
    },
  );

  test('a course is planned with no start date, dated later and cleared '
      'again (#5677)', () async {
    final id = await make('courses', {'name': 'Trimix'});
    expect((await h.one('courses', id))!['start_date'], isNull);

    await h.run([
      updateOp('courses', id, {'start_date': '2027-03-03'}),
    ]);
    expect((await h.one('courses', id))!['start_date'], '2027-03-03');

    await h.run([
      updateOp('courses', id, {'notes': 'Bring twinset'}),
    ]);
    expect((await h.one('courses', id))!['start_date'], '2027-03-03');

    await h.run([
      updateOp('courses', id, {'start_date': null}),
    ]);
    expect((await h.one('courses', id))!['start_date'], isNull);
  });

  test('completion before start is refused', () async {
    final id = await course();
    final plan = await h.preview([
      updateOp('courses', id, {'completion_date': '2024-02-01'}),
      createOp('courses', {
        'name': 'X',
        'start_date': '2024-03-01',
        'agency': 'nobody',
      }),
      createOp('courses', {'start_date': '2024-03-01'}),
    ]);

    expect(plan.items[0].block!.reason, BlockReason.invalidValue);
    expect(plan.items[1].block!.reason, BlockReason.invalidValue);
    expect(plan.items[2].block!.reason, BlockReason.missingField);
  });

  test('a requirement is added, credited a dive and ticked', () async {
    final id = await course();
    final dives = await requirement(id, 'dive');
    final tick = await requirement(id, 'checklist');

    await h.run([
      {
        ...updateOp('course_requirements', dives, {'target_count': 2}),
        ...link('dive_ids', ['d1']),
      },
      updateOp('course_requirements', tick, {
        'completed_at': '2024-03-02T10:00:00Z',
      }),
    ]);
    final credited = await db.select(db.courseRequirementDives).get();
    expect(
      [for (final l in credited) (l.requirementId, l.diveId)],
      [(dives, 'd1')],
    );
    expect(
      (await h.one('course_requirements', tick))!['completed_at'],
      isNotNull,
    );

    final plan = await h.preview([
      updateOp('course_requirements', tick, {'kind': 'dive'}),
    ]);
    final cleared = plan.items.single.fields['completed_at']!;
    expect([cleared.newValue, cleared.indirect], [null, true]);
    final count = await h.preview([
      updateOp('course_requirements', tick, {'target_count': 3}),
    ]);
    expect(count.items.single.block!.reason, BlockReason.invalidValue);

    await h.run([deleteOp('course_requirements', dives)]);
    expect(await h.one('course_requirements', dives), isNull);
  });

  test('agent writes leave derived requirement conditions read-only', () async {
    final id = await course();
    final row = await CourseRequirementRepository().createRequirement(
      courseId: id,
      name: 'CCR time',
      kind: RequirementKind.ccrHours,
      targetCount: 50,
      equipmentId: 'rebreather-1',
    );
    final document = (await h.one('course_requirements', row.id))!;
    expect(document['equipment_id'], 'rebreather-1');

    for (final operation in [
      createOp('course_requirements', {
        'course_id': id,
        'name': 'Matching dives',
        'kind': 'diveQuery',
      }),
      updateOp('course_requirements', row.id, {'kind': 'dive'}),
      updateOp('course_requirements', row.id, {'target_count': 25}),
    ]) {
      final plan = await h.preview([operation]);
      expect(plan.items.single.block?.reason, BlockReason.invalidValue);
    }
  });

  test('a dive credits one requirement per course', () async {
    final id = await course();
    final first = await requirement(id, 'dive');
    final second = await requirement(id, 'dive');
    await h.run([
      {
        ...updateOp('course_requirements', first, {}),
        ...link('dive_ids', ['d1']),
      },
    ]);

    final plan = await h.preview([
      {
        ...updateOp('course_requirements', second, {}),
        ...link('dive_ids', ['d1']),
      },
    ]);

    expect(plan.items.single.block!.reason, BlockReason.duplicateRecord);
  });

  test('certifications moved off another course are listed', () async {
    final card = await make('certifications', {'level': 'rescue'});
    final first = await course('First');
    final second = await course('Second');
    await h.run([
      {
        ...updateOp('courses', first, {}),
        ...link('certification_ids', [card]),
      },
    ]);

    final plan = await h.preview([
      {
        ...updateOp('courses', second, {}),
        ...link('certification_ids', [card]),
      },
    ]);
    expect(plan.items.single.alsoChanges, {'courses': 1});
    await h.apply(plan);

    expect((await h.one('courses', second))!['certification_id'], card);
    expect((await h.one('courses', first))!['certification_id'], isNull);
  });

  group('cost (#5912)', () {
    test('a course is created with a cost', () async {
      final id = await make('courses', {
        'name': 'Rescue',
        'start_date': '2024-03-01',
        'cost': 450.5,
        'cost_currency': 'eur',
      });
      final row = (await h.one('courses', id))!;
      expect([row['cost'], row['cost_currency']], [450.5, 'EUR']);
    });

    test('an edit of another field keeps the cost', () async {
      final id = await make('courses', {
        'name': 'Rescue',
        'start_date': '2024-03-01',
        'cost': 450.5,
        'cost_currency': 'EUR',
      });
      await h.run([
        updateOp('courses', id, {'location': 'Reef Shop'}),
      ]);
      final row = (await h.one('courses', id))!;
      expect([row['cost'], row['cost_currency']], [450.5, 'EUR']);
    });

    test('a null cost clears it', () async {
      final id = await make('courses', {
        'name': 'Rescue',
        'start_date': '2024-03-01',
        'cost': 450.5,
      });
      await h.run([
        updateOp('courses', id, {'cost': null}),
      ]);
      expect((await h.one('courses', id))!['cost'], isNull);
    });

    test('a large cost in a small-unit currency is taken', () async {
      // An instructor course in Bali runs to tens of millions of rupiah.
      final id = await make('courses', {
        'name': 'IDC',
        'start_date': '2024-03-01',
        'cost': 35000000,
        'cost_currency': 'IDR',
      });
      final row = (await h.one('courses', id))!;
      expect([row['cost'], row['cost_currency']], [35000000.0, 'IDR']);
    });

    test('a negative cost is refused', () async {
      final id = await course();
      final plan = await h.preview([
        updateOp('courses', id, {'cost': -1}),
      ]);
      expect(plan.items.single.block!.reason, BlockReason.invalidValue);
    });
  });

  // Several people taught a course (issue #5728).
  group('instructors (#5728)', () {
    List<Map<String, Object?>> instructorsOf(Map<String, Object?> course) => [
      for (final e in course['instructors']! as List) e as Map<String, Object?>,
    ];

    test('the course document lists its instructors in order', () async {
      final id = await course();
      await make('course_instructors', {
        'course_id': id,
        'name': 'Anna Lee',
        'number': '123',
      });
      await make('course_instructors', {
        'course_id': id,
        'name': 'Sam Okafor',
        'role': 'assistantInstructor',
      });
      final doc = (await h.one('courses', id))!;
      final list = instructorsOf(doc);
      expect(list.map((e) => e['name']), ['Anna Lee', 'Sam Okafor']);
      expect(list.map((e) => e['role']), ['instructor', 'assistantInstructor']);
      expect(list.map((e) => e['sort_order']), [0, 1]);
      expect(
        list.first.keys,
        containsAll(['id', 'buddy_id', 'name', 'number', 'role', 'sort_order']),
      );
      // The single-instructor keys copy the first Instructor.
      expect(doc['instructor_name'], 'Anna Lee');
      expect(doc['instructor_number'], '123');
    });

    test('a course created with instructor_name has one Instructor', () async {
      final id = await make('courses', {
        'name': 'Deep',
        'start_date': '2024-03-01',
        'instructor_name': 'Anna Lee',
      });
      final list = instructorsOf((await h.one('courses', id))!);
      expect(list, hasLength(1));
      expect(list.single['name'], 'Anna Lee');
      expect(list.single['role'], 'instructor');
    });

    test('instructor_number edits the first Instructor, or adds one', () async {
      final id = await course();
      await h.run([
        updateOp('courses', id, {'instructor_number': '77'}),
      ]);
      var list = instructorsOf((await h.one('courses', id))!);
      expect(list.single['number'], '77');

      await make('course_instructors', {
        'course_id': id,
        'name': 'Sam',
        'role': 'diveMaster',
      });
      await h.run([
        updateOp('courses', id, {'instructor_name': 'Anna Lee'}),
      ]);
      list = instructorsOf((await h.one('courses', id))!);
      expect(list.map((e) => e['name']), ['Anna Lee', 'Sam']);
      expect(list.first['number'], '77');
    });

    test('an edit of another course field keeps the instructors', () async {
      final id = await course();
      await make('course_instructors', {'course_id': id, 'name': 'Anna'});
      await h.run([
        updateOp('courses', id, {'location': 'Reef'}),
      ]);
      expect(instructorsOf((await h.one('courses', id))!), hasLength(1));
    });

    test('an instructor is added, changed and removed, and reverts', () async {
      final id = await course();
      final added = await h.run([
        createOp('course_instructors', {'course_id': id, 'name': 'Kim'}),
      ]);
      final entryId = added.created.single.id;
      expect(instructorsOf((await h.one('courses', id))!), hasLength(1));

      final changed = await h.run([
        updateOp('course_instructors', entryId, {'role': 'diveMaster'}),
      ]);
      expect(
        instructorsOf((await h.one('courses', id))!).single['role'],
        'diveMaster',
      );
      await h.revert(changed);
      expect(
        instructorsOf((await h.one('courses', id))!).single['role'],
        'instructor',
      );

      await h.run([deleteOp('course_instructors', entryId)]);
      expect(instructorsOf((await h.one('courses', id))!), isEmpty);
    });

    test('an instructor naming nobody is refused', () async {
      final id = await course();
      final empty = await h.preview([
        createOp('course_instructors', {'course_id': id}),
      ]);
      expect(empty.items.single.block?.reason, BlockReason.invalidValue);

      final entryId = await make('course_instructors', {
        'course_id': id,
        'name': 'Kim',
      });
      final cleared = await h.preview([
        updateOp('course_instructors', entryId, {'name': null}),
      ]);
      expect(cleared.items.single.block?.reason, BlockReason.invalidValue);
    });

    test(
      'a linked buddy fills the name and number a write leaves out',
      () async {
        final id = await course();
        final rui = await make('buddies', {'name': 'Rui'});
        await make('certifications', {
          'buddy_id': rui,
          'level': 'instructor',
          'card_number': 'I-77',
        });
        List<Object?> shown(Map<String, Object?> e) => [
          e['buddy_id'],
          e['name'],
          e['number'],
        ];

        final linked = await make('course_instructors', {
          'course_id': id,
          'buddy_id': rui,
        });
        await make('course_instructors', {
          'course_id': id,
          'buddy_id': rui,
          'name': 'Rui M.',
          'number': '5',
        });
        var list = instructorsOf((await h.one('courses', id))!);
        expect(list.map(shown), [
          [rui, 'Rui', 'I-77'],
          [rui, 'Rui M.', '5'],
        ]);

        // Linking another buddy later replaces both, down to no number.
        final kim = await make('buddies', {'name': 'Kim'});
        await h.run([
          updateOp('course_instructors', linked, {'buddy_id': kim}),
        ]);
        list = instructorsOf((await h.one('courses', id))!);
        expect(shown(list.first), [kim, 'Kim', null]);
      },
    );

    test('linking a buddy lists the name and number it replaces', () async {
      final id = await course();
      final entryId = await make('course_instructors', {
        'course_id': id,
        'name': 'Sam',
        'number': '12345',
      });
      final kim = await make('buddies', {'name': 'Kim'});

      final plan = await h.preview([
        updateOp('course_instructors', entryId, {'buddy_id': kim}),
      ]);
      final fields = plan.items.single.fields;
      List<Object?> shown(String key) => [
        fields[key]?.oldValue,
        fields[key]?.newValue,
        fields[key]?.indirect,
      ];
      expect(shown('name'), ['Sam', 'Kim', true]);
      expect(shown('number'), ['12345', null, true]);

      // A value the write gives is the diver's own, not a copy.
      final named = await h.preview([
        updateOp('course_instructors', entryId, {
          'buddy_id': kim,
          'number': '7',
        }),
      ]);
      expect(named.items.single.fields['number']!.newValue, '7');
      expect(named.items.single.fields['number']!.indirect, isFalse);
    });

    // The course's instructor_* keys edit its first Instructor, and the list
    // decides who that is, so one set cannot hold a change of both.
    test('a set changing the list and the single instructor is '
        'refused', () async {
      final id = await course();
      final ana = await make('course_instructors', {
        'course_id': id,
        'name': 'Ana',
      });
      await make('course_instructors', {'course_id': id, 'name': 'Kim'});
      final single = updateOp('courses', id, {'instructor_name': 'Bob'});

      for (final (label, change) in [
        (
          'create',
          createOp('course_instructors', {'course_id': id, 'name': 'Rui'}),
        ),
        ('update', updateOp('course_instructors', ana, {'role': 'diveMaster'})),
        ('delete', deleteOp('course_instructors', ana)),
      ]) {
        final plan = await h.preview([change, single]);
        expect(
          plan.items.first.block?.reason,
          BlockReason.referenceChanged,
          reason: label,
        );
      }

      final apart = await h.preview([
        deleteOp('course_instructors', ana),
        updateOp('courses', id, {'location': 'Reef'}),
      ]);
      expect(apart.items.map((i) => i.block), [null, null]);
    });

    // The course shows the instructor its old columns name, with an id, before
    // any entry is stored for it.
    group('an instructor an older version wrote', () {
      Future<(String, String)> older() async {
        final id = await course();
        await db.customStatement(
          "UPDATE courses SET instructor_name = 'Sam', "
          "instructor_number = '9' WHERE id = ?",
          [id],
        );
        final shown = instructorsOf((await h.one('courses', id))!).single;
        return (id, shown['id']! as String);
      }

      test('can be changed', () async {
        final (id, entryId) = await older();
        await h.run([
          updateOp('course_instructors', entryId, {
            'role': 'assistantInstructor',
          }),
        ]);
        final entry = instructorsOf((await h.one('courses', id))!).single;
        expect(
          [entry['id'], entry['name'], entry['number'], entry['role']],
          [entryId, 'Sam', '9', 'assistantInstructor'],
        );
      });

      test('can be removed', () async {
        final (id, entryId) = await older();
        await h.run([deleteOp('course_instructors', entryId)]);
        expect(instructorsOf((await h.one('courses', id))!), isEmpty);
      });
    });

    test('a write to an instructor that is gone is refused', () async {
      final writes = CourseInstructorWrites(
        RecordRepositories(activeDiverId: () async => kDiverA),
      );
      final refused = throwsA(
        isA<AgentToolException>()
            .having((e) => e.code, 'code', AgentToolErrorCode.writeRefused)
            .having((e) => e.details, 'details', {'id': 'nobody'}),
      );
      await expectLater(
        writes.update(
          'nobody',
          null,
          const RecordUpdate(values: {'number': '1'}),
        ),
        refused,
      );
      await expectLater(writes.delete('nobody', null), refused);
    });

    test('an unknown role is refused', () async {
      final id = await course();
      final plan = await h.preview([
        createOp('course_instructors', {
          'course_id': id,
          'name': 'Kim',
          'role': 'examiner',
        }),
      ]);
      expect(plan.items.single.block?.reason, BlockReason.invalidValue);
    });
  });
}
