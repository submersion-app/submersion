import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/mission/dpv_mission.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The segments an overhead plan generates are a cache of its route (issue
/// #5534): added for the engine and on save, stripped on load and import.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int seconds, int order) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 'back',
      gasMix: _air,
      order: order,
    );

final _segments = [
  _seg('down', 21, 120, 0),
  _seg('main', 21, 600, 1),
  _seg('side', 21, 300, 2),
  _seg('on', 21, 300, 3),
];

const _overhead = PlanOverhead(
  markers: [
    RouteMarker(
      id: 'm1',
      afterSegmentId: 'main',
      kind: RouteMarkerKind.junction,
      label: 'T1',
    ),
    RouteMarker(
      id: 'm2',
      afterSegmentId: 'side',
      kind: RouteMarkerKind.turnBack,
      label: 'T1',
    ),
  ],
);

domain.DivePlan _plan({
  PlanOverhead? overhead = _overhead,
  domain.PlanMode mode = domain.PlanMode.oc,
}) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: mode,
  tanks: const [
    DiveTank(
      id: 'back',
      volume: 24,
      startPressure: 220,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: _segments,
  overhead: overhead,
  createdAt: DateTime.utc(2026, 12, 8),
  updatedAt: DateTime.utc(2026, 12, 8),
);

void main() {
  group('the plan the engine sees', () {
    test('an overhead plan carries the return and the exit', () {
      final plan = withOverheadSegments(_plan());
      final ids = plan.segments.map((s) => s.id).toList();
      expect(ids.take(3), ['down', 'main', 'side']);
      expect(ids[3], startsWith('overhead-cave-back-m2'));
      expect(ids[4], 'on');
      expect(
        ids.skip(5).every((id) => id.startsWith('overhead-cave-exit-')),
        isTrue,
      );
      expect(plan.segments.map((s) => s.order), [
        for (var i = 0; i < ids.length; i++) i,
      ]);
    });

    test('a plan switched off, on a rebreather or with a mission has none', () {
      for (final plan in [
        _plan(overhead: _overhead.copyWith(enabled: false)),
        _plan(mode: domain.PlanMode.ccr),
        _plan().copyWith(mission: const DpvMission()),
      ]) {
        expect(
          withOverheadSegments(plan).segments.any(isOverheadGeneratedSegment),
          isFalse,
        );
      }
    });

    test('switching overhead off drops the cached segments', () {
      final cached = withOverheadSegments(_plan());
      final off = withOverheadSegments(
        cached.copyWith(overhead: _overhead.copyWith(enabled: false)),
      );
      expect(off.segments.map((s) => s.id), ['down', 'main', 'side', 'on']);
    });
  });

  group('the editor state', () {
    test('a saved plan loads with only the diver segments', () {
      final saved = withOverheadSegments(_plan());
      final state = stateFromDivePlan(saved);
      expect(state.segments.map((s) => s.id), ['down', 'main', 'side', 'on']);
      expect(state.segments.map((s) => s.order), [0, 1, 2, 3]);
      expect(state.overhead, _overhead);
    });

    test('the state maps back to the whole dive', () {
      final state = stateFromDivePlan(withOverheadSegments(_plan()));
      final plan = divePlanFromState(state);
      expect(plan.overhead, _overhead);
      expect(plan.segments, withOverheadSegments(_plan()).segments);
    });
  });

  group('plan files', () {
    test('generated segments are marked, skipped and rebuilt on import', () {
      final json = planToSubplanJson(withOverheadSegments(_plan()));
      final file = jsonDecode(json) as Map<String, dynamic>;
      final plans = (file['plan'] ?? file) as Map<String, dynamic>;
      final segments = plans['segments'] as List;
      expect(
        segments.where((s) => (s as Map)['overheadGenerated'] == true),
        isNotEmpty,
      );

      // The file's generated rows are not taken as the diver's own; the
      // exit is rebuilt from the imported segments instead.
      final imported = subplanFromJson(json);
      final own = withoutOverheadSegments(imported.segments);
      expect(own, hasLength(4));
      expect(
        imported.segments.map((s) => s.id),
        withOverheadSegments(
          imported.copyWith(segments: own),
        ).segments.map((s) => s.id),
      );
      expect(imported.segments.any(isOverheadGeneratedSegment), isTrue);
    });

    test('a file from before #6156 is migrated by position', () {
      final imported = subplanFromJson(
        planToSubplanJson(withOverheadSegments(_plan())),
      );
      final overhead = imported.overhead!;
      final own = withoutOverheadSegments(imported.segments);
      final entry = overhead.route;
      expect(overhead.markers, isEmpty);
      expect(entry.junctions.single.afterSegmentId, own[1].id);
      expect(entry.junctions.single.label, 'T1');
      expect(entry.junctions.single.id, isNot('m1'));
      expect(entry.segment(own[3].id).startsAt, 'T1');
    });

    test('a file without an overhead block imports without one', () {
      final imported = subplanFromJson(
        planToSubplanJson(_plan(overhead: null)),
      );
      expect(imported.overhead, isNull);
    });
  });

  group('stored JSON', () {
    test('round-trips and tolerates junk', () {
      expect(decodePlanOverhead(encodePlanOverhead(_overhead)), _overhead);
      expect(decodePlanOverhead('not json'), isNull);
      expect(decodePlanOverhead('[1]'), isNull);
      expect(encodePlanOverhead(null), isNull);
    });
  });
}
