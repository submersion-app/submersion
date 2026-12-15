import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// A plan file whose overhead block cannot rebuild the exit keeps the exit
/// it carries, as ordinary segments, rather than losing the way out (issue
/// #5534).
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

domain.DivePlan _plan() => withOverheadSegments(
  domain.DivePlan(
    id: 'cave',
    name: 'Cave',
    tanks: const [
      DiveTank(
        id: 'back',
        volume: 24,
        startPressure: 220,
        gasMix: _air,
        role: TankRole.backGas,
      ),
    ],
    segments: [
      _seg('down', 21, 120, 0),
      _seg('main', 21, 600, 1),
      _seg('side', 21, 300, 2),
      _seg('on', 21, 300, 3),
    ],
    overhead: const PlanOverhead(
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
    ),
    createdAt: DateTime.utc(2026, 12, 8),
    updatedAt: DateTime.utc(2026, 12, 8),
  ),
);

/// The plan's file with its overhead block passed through [edit].
String _fileWith(void Function(Map<String, dynamic> plan) edit) {
  final file = jsonDecode(planToSubplanJson(_plan())) as Map<String, dynamic>;
  edit(file['plan'] as Map<String, dynamic>);
  return jsonEncode(file);
}

void main() {
  final saved = _plan();
  final depths = saved.segments.map((s) => s.targetDepth).toList();
  final seconds = saved.segments.map((s) => s.durationSeconds).toList();

  for (final (name, edit) in <(String, void Function(Map<String, dynamic>))>[
    ('missing', (p) => p.remove('overhead')),
    ('unreadable', (p) => p['overhead'] = 'junk'),
    // Read in part, the block would rebuild a different route, or none.
    (
      'whose switch is unreadable',
      (p) => (p['overhead'] as Map)['enabled'] = 'yes',
    ),
    (
      'with a marker it cannot place',
      (p) => ((p['overhead'] as Map)['markers'] as List).first['after'] = 99,
    ),
    (
      'with a marker it cannot read',
      (p) => ((p['overhead'] as Map)['markers'] as List).first['kind'] = 'x',
    ),
    (
      'whose markers are not a list',
      (p) => (p['overhead'] as Map)['markers'] = 'junk',
    ),
    // Pace and current set how long the exit takes.
    ('whose pace is unreadable', (p) => (p['overhead'] as Map)['pace'] = 'x'),
    (
      'whose entrance current is unreadable',
      (p) => (p['overhead'] as Map)['entrance'] = {'current': '5'},
    ),
    (
      'whose entrance is not a map',
      (p) => (p['overhead'] as Map)['entrance'] = 'junk',
    ),
    (
      'with a marker whose passage current is unreadable',
      (p) => ((p['overhead'] as Map)['markers'] as List).first['next'] = {
        'current': 'fast',
      },
    ),
  ]) {
    test('an overhead block $name keeps the exit the file carries', () {
      final imported = subplanFromJson(_fileWith(edit));
      expect(imported.segments.map((s) => s.targetDepth), depths);
      expect(imported.segments.map((s) => s.durationSeconds), seconds);
      expect(imported.segments.map((s) => s.order), [
        for (var i = 0; i < depths.length; i++) i,
      ]);
      // Kept as the diver's own: a load or save never strips them.
      expect(imported.segments.any(isOverheadGeneratedSegment), isFalse);
      expect(withOverheadSegments(imported).segments, imported.segments);
      // Its settings are not trusted either: no second exit is added.
      expect(imported.overhead, isNull);
    });
  }

  test('a block switched off drops the exit, as the planner does', () {
    final imported = subplanFromJson(
      _fileWith((p) => (p['overhead'] as Map)['enabled'] = false),
    );
    expect(imported.segments.map((s) => s.targetDepth), [21, 21, 21, 21]);
    expect(imported.overhead!.enabled, isFalse);
    // Switched on again, the dive swims out once.
    final on = withOverheadSegments(
      imported.copyWith(overhead: imported.overhead!.copyWith(enabled: true)),
    );
    expect(on.segments.map((s) => s.targetDepth), depths);
    expect(on.segments.map((s) => s.durationSeconds), seconds);
  });

  test('a readable overhead block still rebuilds the exit', () {
    final imported = subplanFromJson(planToSubplanJson(saved));
    expect(imported.segments.map((s) => s.targetDepth), depths);
    expect(imported.segments.any(isOverheadGeneratedSegment), isTrue);
  });
}
