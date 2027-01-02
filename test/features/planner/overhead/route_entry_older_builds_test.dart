import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_migration.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// Plans that go between this build and one from before issue #6156, where
/// the two forms of a route do not say the same: a T at the entrance, which
/// the older form has no place for, and a last "back to", which the newer one
/// has no segment for.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int minutes) => PlanSegment(
  id: id,
  targetDepth: depth,
  durationSeconds: minutes * 60,
  tankId: 'back',
  gasMix: _air,
);

domain.DivePlan _plan(List<PlanSegment> segments, PlanOverhead overhead) =>
    domain.DivePlan(
      id: 'cave',
      name: 'Cave',
      mode: domain.PlanMode.oc,
      tanks: const [
        DiveTank(id: 'back', volume: 24, startPressure: 230, gasMix: _air),
      ],
      segments: [for (final (i, s) in segments.indexed) s.copyWith(order: i)],
      overhead: overhead,
      createdAt: DateTime.utc(2026, 12, 30),
      updatedAt: DateTime.utc(2026, 12, 30),
    );

RouteJunction _t(String after, String label) =>
    RouteJunction(id: '$label-$after', afterSegmentId: after, label: label);

/// What [segments] swim, one without time left out.
List<(double, int)> _swim(List<PlanSegment> segments) => [
  for (final s in segments)
    if (s.durationSeconds > 0) (s.targetDepth, s.durationSeconds),
];

void main() {
  group('a T at the entrance', () {
    /// The stored settings of [plan] as an older build finds them: it knows
    /// no "route".
    String olderJson(domain.DivePlan plan) => jsonEncode(
      (jsonDecode(encodePlanOverhead(overheadForStorage(plan))!)
            as Map<String, Object?>)
        ..remove('route'),
    );

    domain.DivePlan entered(RouteEntry entry) => withOverheadSegments(
      _plan([
        _seg('a', 20, 5),
        _seg('b', 10, 4),
        _seg('c', 10, 3),
      ], PlanOverhead(entry: entry)),
    );

    final returned = {
      'a segment that starts at it': RouteEntry(
        junctions: [_t('', 'T1')],
        segments: const {'b': SegmentRoute(startsAt: 'T1')},
      ),
      'a loop that closes at it': RouteEntry(
        junctions: [_t('', 'T1'), _t('b', 'T1')],
      ),
    };
    for (final MapEntry(key: name, value: entry) in returned.entries) {
      test('$name: an older build keeps the dive as stored', () {
        final plan = entered(entry);
        // Such a build plans no route it cannot read whole, and keeps the
        // stored ways back and exit as segments of the diver's own.
        final json = olderJson(plan);
        expect(storedOverheadIsWhole(json), isFalse);
        final older = withStoredOverheadCacheKept(
          plan.copyWith(overhead: decodePlanOverhead(json)),
          whole: storedOverheadIsWhole(json),
        );
        expect(_swim(older.segments), _swim(plan.segments));

        // And the same from a plan file.
        final file =
            jsonDecode(planToSubplanJson(plan)) as Map<String, dynamic>;
        final overhead =
            (file['plan'] as Map<String, dynamic>? ?? file)['overhead']
                as Map<String, dynamic>;
        overhead.remove('route');
        final imported = subplanFromJson(jsonEncode(file));
        expect(imported.overhead, isNull);
        expect(_swim(imported.segments), _swim(plan.segments));
      });
    }

    test('nothing leads back to: an older build plans the route', () {
      final plan = entered(
        RouteEntry(
          junctions: [_t('', 'T1'), _t('a', 'T2')],
          segments: const {'c': SegmentRoute(startsAt: 'T2')},
        ),
      );
      final json = olderJson(plan);
      expect(storedOverheadIsWhole(json), isTrue);
      final older = plan.copyWith(overhead: decodePlanOverhead(json));
      expect(_swim(withOverheadSegments(older).segments), _swim(plan.segments));
    });
  });

  group('a last "back to"', () {
    RouteMarker marker(
      String after,
      RouteMarkerKind kind,
      String label, [
      PassageInfo next = PassageInfo.empty,
    ]) => RouteMarker(
      id: '${kind.name}-$after-$label',
      afterSegmentId: after,
      kind: kind,
      label: label,
      next: next,
    );

    // In to T1, a loop by T2 back to T1, and a side passage from T1: from its
    // end T2 lies beyond T1, off the way out.
    domain.DivePlan loop(
      String backTo, {
      bool enabled = true,
      PassageInfo side = PassageInfo.empty,
    }) => _plan(
      [
        _seg('in', 20, 5),
        _seg('around', 25, 10),
        _seg('link', 20, 1),
        _seg('side', 15, 1),
      ],
      PlanOverhead(
        enabled: enabled,
        markers: [
          marker('in', RouteMarkerKind.junction, 'T1'),
          marker('around', RouteMarkerKind.junction, 'T2'),
          marker('link', RouteMarkerKind.junction, 'T1', side),
          marker('side', RouteMarkerKind.turnBack, backTo),
        ],
      ),
    );

    test('off the way out stays, on a segment without time', () {
      final old = loop('T2');
      final migrated = withRouteEntry(old);
      final own = withoutOverheadSegments(migrated.segments);
      expect(own, hasLength(5));
      expect(own.last.durationSeconds, 0);
      expect(own.last.targetDepth, 25);
      expect(own.map((s) => s.order), [0, 1, 2, 3, 4]);
      expect(migrated.overhead!.route.segment(own.last.id).startsAt, 'T2');

      expect(
        _swim(withOverheadSegments(migrated).segments),
        _swim(withOverheadSegments(old).segments),
      );
      const engine = PlanEngine();
      expect(
        engine.compute(migrated).runtimeSeconds,
        engine.compute(old).runtimeSeconds,
      );
      // Two devices that migrate the plan agree.
      expect(withRouteEntry(old), migrated);
    });

    test('off the way out goes before the stored exit', () {
      final stored = withOverheadSegments(loop('T2'));
      final migrated = withRouteEntry(stored);
      final at = migrated.segments.indexWhere(
        (s) => !isOverheadGeneratedSegment(s) && s.durationSeconds == 0,
      );
      expect(migrated.segments, hasLength(stored.segments.length + 1));
      expect(
        migrated.segments.sublist(at + 1).map((s) => s.id),
        everyElement(contains('-exit-')),
      );
      expect(
        migrated.segments[at - 1].id,
        contains('-back-'),
        reason: 'the way back it stands at the end of comes first',
      );
      expect(migrated.segments.map((s) => s.order), [
        for (var i = 0; i < migrated.segments.length; i++) i,
      ]);
    });

    test('is not added again once an older build has saved the plan', () {
      final migrated = withRouteEntry(loop('T2'));
      final storage = overheadForStorage(migrated)!;
      final older = migrated.copyWith(
        overhead: PlanOverhead.tryFromJson(storage.toJson()..remove('route')),
      );
      final again = withRouteEntry(older);
      expect(again.segments, migrated.segments);
      expect(
        _swim(withOverheadSegments(again).segments),
        _swim(withOverheadSegments(migrated).segments),
      );
    });

    test('asks for no check of its current', () {
      final migrated = withRouteEntry(
        loop('T2', side: const PassageInfo(currentMetersPerMinute: 3)),
      );
      final last = withoutOverheadSegments(migrated.segments).last;
      expect(
        migrated.overhead!.route.segment(last.id).againstMetersPerMinute,
        0,
      );
    });

    test('on the way out goes: the exit swims it itself', () {
      final migrated = withRouteEntry(loop('T1'));
      expect(migrated.segments, hasLength(4));
      expect(
        _swim(withOverheadSegments(migrated).segments),
        _swim(withOverheadSegments(loop('T1')).segments),
      );
    });

    test('adds nothing to a plan that is flown without its route', () {
      expect(withRouteEntry(loop('T2', enabled: false)).segments, hasLength(4));
    });
  });
}
