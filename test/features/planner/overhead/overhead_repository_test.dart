import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DivePlanSegmentsCompanion;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

import '../../../helpers/test_database.dart';

const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int order) => PlanSegment(
  id: id,
  targetDepth: 20,
  durationSeconds: 600,
  tankId: 't',
  gasMix: _air,
  order: order,
);

/// An overhead plan with a side passage and a turn back to T1, its
/// generated segments in place as the editor saves it (issue #5534).
domain.DivePlan _cavePlan(String id) => withOverheadSegments(
  domain.DivePlan(
    id: id,
    name: 'Cave',
    mode: domain.PlanMode.oc,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    tanks: const [
      DiveTank(
        id: 't',
        volume: 24,
        startPressure: 220,
        gasMix: _air,
        role: TankRole.backGas,
      ),
    ],
    // The diver's own ids are unique per plan, as the editor makes them.
    segments: [_seg('$id-main', 0), _seg('$id-side', 1), _seg('$id-on', 2)],
    overhead: PlanOverhead(
      enabled: true,
      markers: [
        RouteMarker(
          id: 'm1',
          afterSegmentId: '$id-main',
          kind: RouteMarkerKind.junction,
          label: 'T1',
        ),
        RouteMarker(
          id: 'm2',
          afterSegmentId: '$id-side',
          kind: RouteMarkerKind.turnBack,
          label: 'T1',
        ),
      ],
    ),
  ),
);

List<String> _own(domain.DivePlan plan) => [
  for (final s in plan.segments)
    if (!isOverheadGeneratedSegment(s)) s.id,
];

void main() {
  late DivePlanRepository plans;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    plans = DivePlanRepository();
  });

  tearDown(tearDownTestDatabase);

  // A row whose settings this build cannot read whole, as a newer build or
  // a damaged sync can leave, keeps the exit it stores as the diver's own
  // segments: rebuilt from settings read in part, or none, the next save
  // would drop or change it.
  for (final (name, json) in <(String, String?)>[
    ('missing', null),
    ('not JSON', 'junk'),
    ('with an unreadable switch', '{"enabled":"yes"}'),
    ('with an unreadable pace', '{"enabled":true,"pace":"fast"}'),
    (
      'with a marker it cannot read',
      '{"enabled":true,"markers":[{"id":"m1","after":"a-main","kind":"x",'
          '"label":"T1"}]}',
    ),
    (
      'with an unreadable passage current',
      '{"enabled":true,"entrance":{"current":"5"}}',
    ),
    (
      'with a marker that has no id',
      '{"enabled":true,"markers":[{"after":"a-main","kind":"junction",'
          '"label":"T1"}]}',
    ),
  ]) {
    test('stored settings $name keep the stored exit', () async {
      final saved = _cavePlan('a');
      await plans.savePlan(saved);
      await db.customStatement(
        'UPDATE dive_plans SET overhead_json = ? WHERE id = ?',
        [json, 'a'],
      );

      final loaded = (await plans.getPlan('a'))!;
      expect(loaded.overhead, isNull);
      expect(loaded.segments.any(isOverheadGeneratedSegment), isFalse);
      expect(
        loaded.segments.map((s) => (s.targetDepth, s.durationSeconds)),
        saved.segments.map((s) => (s.targetDepth, s.durationSeconds)),
      );
      // Saved again, the dive is unchanged.
      await plans.savePlan(loaded);
      final again = (await plans.getPlan('a'))!;
      expect(
        again.segments.map((s) => (s.targetDepth, s.durationSeconds)),
        saved.segments.map((s) => (s.targetDepth, s.durationSeconds)),
      );
    });
  }

  test('a kept exit has the same ids on every load', () async {
    // Two devices that load and save it must write the same rows, or sync
    // keeps both and the plan swims its exit twice.
    await plans.savePlan(_cavePlan('a'));
    await db.customStatement(
      'UPDATE dive_plans SET overhead_json = NULL WHERE id = ?',
      ['a'],
    );
    final first = (await plans.getPlan('a'))!;
    final second = (await plans.getPlan('a'))!;
    expect(second.segments.map((s) => s.id), first.segments.map((s) => s.id));
  });

  test('stored settings read whole keep the exit generated', () async {
    await plans.savePlan(_cavePlan('a'));
    final loaded = (await plans.getPlan('a'))!;
    expect(loaded.overhead, isNotNull);
    expect(loaded.segments.any(isOverheadGeneratedSegment), isTrue);
  });

  test('two overhead plans keep their generated segments apart', () async {
    await plans.savePlan(_cavePlan('a'));
    await plans.savePlan(_cavePlan('b'));

    final b = (await plans.getPlan('b'))!;
    expect(_own(b), ['b-main', 'b-side', 'b-on']);
    expect(
      b.segments.map((s) => (s.targetDepth, s.durationSeconds)),
      withOverheadSegments(
        b,
      ).segments.map((s) => (s.targetDepth, s.durationSeconds)),
    );
  });

  test('a duplicate plans the same dive as its source', () async {
    await plans.savePlan(_cavePlan('a'));

    final copy = (await plans.duplicatePlan('a'))!;
    final source = (await plans.getPlan('a'))!;

    // Only the diver's three segments are the copy's own.
    expect(_own(copy), hasLength(3));
    // The route names segments of the copy only.
    final ownIds = _own(copy).toSet();
    final entry = copy.overhead!.route;
    expect(ownIds, contains(entry.junctions.single.afterSegmentId));
    expect(ownIds, containsAll(entry.segments.keys));
    expect(entry.segments, isNotEmpty);
    // The same dive: as many segments, the same times and depths.
    expect(
      copy.segments.map((s) => (s.targetDepth, s.durationSeconds)),
      source.segments.map((s) => (s.targetDepth, s.durationSeconds)),
    );
    expect(overheadRouteFor(copy)!.ignoredMarkers, isEmpty);
  });

  test('a duplicate keeps the exit its source stored', () async {
    // The source's main passage is reached at its diver's 10 m/min: its
    // stored exit holds less time at depth than the planner's default 18
    // m/min would give.
    final base = _cavePlan('a');
    final source = withOverheadSegments(
      base.copyWith(
        segments: [
          for (final s in withoutOverheadSegments(base.segments))
            s.id == 'a-main' ? s.copyWith(splitAtConfiguredRate: true) : s,
        ],
      ),
      descentRate: 10,
      ascentRate: 9,
    );
    await plans.savePlan(source);

    final copy = (await plans.duplicatePlan('a'))!;
    int generatedSeconds(domain.DivePlan p) => p.segments
        .where(isOverheadGeneratedSegment)
        .fold(0, (sum, s) => sum + s.durationSeconds);
    expect(generatedSeconds(copy), generatedSeconds(source));
    expect(
      generatedSeconds(copy),
      isNot(generatedSeconds(withOverheadSegments(copy))),
    );
    // Generated under the copy's own id, on the copy's own cylinder.
    final generated = copy.segments.where(isOverheadGeneratedSegment);
    expect(generated, isNotEmpty);
    expect(
      generated.every(
        (s) => s.id.startsWith('$overheadSegmentIdPrefix${copy.id}-'),
      ),
      isTrue,
    );
    final tanks = {for (final t in copy.tanks) t.id};
    expect(generated.every((s) => tanks.contains(s.tankId)), isTrue);
    expect(overheadRouteFor(copy)!.ignoredMarkers, isEmpty);
  });

  test('segments saved under new ids keep their route', () async {
    await plans.savePlan(_cavePlan('a'));
    // Plan b reuses plan a's segment ids, so the save gives them new ones.
    final reused = withOverheadSegments(_cavePlan('a').copyWith(id: 'b'));

    final stored = await plans.savePlan(reused);
    final b = (await plans.getPlan('b'))!;

    expect(_own(stored), isNot(contains('a-main')));
    final ownIds = _own(b).toSet();
    final entry = b.overhead!.route;
    expect(ownIds, contains(entry.junctions.single.afterSegmentId));
    expect(ownIds, containsAll(entry.segments.keys));
    expect(entry.segments, isNotEmpty);
    expect(overheadRouteFor(b)!.ignoredMarkers, isEmpty);
  });

  test('a generated segment saved under a new id stays generated', () async {
    await plans.savePlan(_cavePlan('a'));
    // Plan b carries plan a's generated segments, as a copy made by hand
    // would: their ids are taken, and a plain new id would make them b's
    // own way in.
    // Built at a 10 m/min descent, not the planner's default 18, with the
    // way in's first leg split at that rate: a cache built again at the
    // defaults would time it differently.
    final own = withoutOverheadSegments(_cavePlan('a').segments);
    final a = withOverheadSegments(
      _cavePlan('a').copyWith(
        segments: [
          own.first.copyWith(splitAtConfiguredRate: true),
          ...own.skip(1),
        ],
      ),
      descentRate: 10,
    );
    expect(
      withOverheadSegments(a).segments
          .where(isOverheadGeneratedSegment)
          .map((s) => s.durationSeconds),
      isNot(
        a.segments
            .where(isOverheadGeneratedSegment)
            .map((s) => s.durationSeconds),
      ),
    );
    final reused = a.copyWith(
      id: 'b',
      segments: [
        for (final s in a.segments)
          isOverheadGeneratedSegment(s) ? s : s.copyWith(id: 'b-${s.id}'),
      ],
      overhead: a.overhead!.copyWith(
        markers: [
          for (final m in a.overhead!.markers)
            m.copyWith(afterSegmentId: 'b-${m.afterSegmentId}'),
        ],
      ),
    );

    await plans.savePlan(reused);
    final b = (await plans.getPlan('b'))!;

    expect(_own(b), ['b-a-main', 'b-a-side', 'b-a-on']);
    expect(
      b.segments
          .where(isOverheadGeneratedSegment)
          .every((s) => s.id.startsWith('${overheadSegmentIdPrefix}b-')),
      isTrue,
    );
    expect(b.segments.length, withOverheadSegments(b).segments.length);
    // The cache comes through as built, at whatever rates its caller used,
    // only renamed: each piece keeps its time and a return its marker.
    final given = a.segments.where(isOverheadGeneratedSegment).toList();
    final kept = b.segments.where(isOverheadGeneratedSegment).toList();
    expect(
      [for (final s in kept) s.durationSeconds],
      [for (final s in given) s.durationSeconds],
    );
    expect(
      [for (final s in kept) s.id],
      [
        for (final s in given)
          s.id.replaceFirst(
            '${overheadSegmentIdPrefix}a-',
            '${overheadSegmentIdPrefix}b-',
          ),
      ],
    );
    expect(kept.map((s) => overheadReturnMarkerId(s, 'b')), contains('m2'));
  });
  test('a generated id another plan holds is never taken from it', () async {
    await plans.savePlan(_cavePlan('other'));
    // Another plan's row already holds an id plan a generates, as a copy
    // written without this backstop (a sync, an older write) can leave it.
    const held = '${overheadSegmentIdPrefix}a-exit-0';
    await (db.update(db.divePlanSegments)
          ..where((t) => t.id.equals('other-main')))
        .write(const DivePlanSegmentsCompanion(id: Value(held)));

    final source = _cavePlan('a');
    final stored = await plans.savePlan(source);
    final a = (await plans.getPlan('a'))!;

    final row = await (db.select(
      db.divePlanSegments,
    )..where((t) => t.id.equals(held))).getSingle();
    expect(row.planId, 'other');
    final ids = [for (final s in a.segments) s.id];
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, isNot(contains(held)));
    expect(a.segments, hasLength(source.segments.length));
    expect(
      stored.segments
          .where(isOverheadGeneratedSegment)
          .every((s) => s.id.startsWith('${overheadSegmentIdPrefix}a-')),
      isTrue,
    );
    expect(
      [for (final s in a.segments) s.durationSeconds],
      [for (final s in source.segments) s.durationSeconds],
    );
  });

  test('a generated id that names no piece is kept as built', () async {
    // Built at a 10 m/min descent with a rate-split first leg: a cache built
    // again at the planner's defaults would time it differently.
    final own = withoutOverheadSegments(_cavePlan('a').segments);
    final built = withOverheadSegments(
      _cavePlan('a').copyWith(
        segments: [
          own.first.copyWith(splitAtConfiguredRate: true),
          ...own.skip(1),
        ],
      ),
      descentRate: 10,
    );
    var n = 0;
    final odd = built.copyWith(
      segments: [
        for (final s in built.segments)
          isOverheadGeneratedSegment(s)
              ? s.copyWith(id: '${overheadSegmentIdPrefix}hand${n++}')
              : s,
      ],
    );

    await plans.savePlan(odd);
    final a = (await plans.getPlan('a'))!;

    final kept = a.segments.where(isOverheadGeneratedSegment).toList();
    expect(kept, hasLength(n));
    expect(
      kept.every((s) => s.id.startsWith('${overheadSegmentIdPrefix}a-')),
      isTrue,
    );
    expect(
      [for (final s in kept) s.durationSeconds],
      [
        for (final s in built.segments)
          if (isOverheadGeneratedSegment(s)) s.durationSeconds,
      ],
    );
  });
}
