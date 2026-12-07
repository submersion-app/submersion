import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';

import '../../helpers/test_database.dart';

/// Profile notes on a plan (issue #3533): saved, exported, carried between
/// the editor state and the plan, and never seen by the engine.
const _air = GasMix(o2: 21);

const _junction = PlanAnnotation(
  id: 'n-junction',
  runtimeSeconds: 600,
  depthMeters: 21,
  tag: 'First T',
  icon: PlanAnnotationIcon.junction,
  description: 'Jump left',
);
const _stage = PlanAnnotation(
  id: 'n-stage',
  runtimeSeconds: 120,
  depthMeters: 9,
  tag: 'Drop stage',
  icon: PlanAnnotationIcon.stageDrop,
);

domain.DivePlan _plan({List<PlanAnnotation> annotations = const []}) =>
    domain.DivePlan(
      id: 'plan-notes',
      name: 'Cave',
      mode: domain.PlanMode.oc,
      annotations: annotations,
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
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 21,
          tankId: 'back',
          gasMix: _air,
          order: 0,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 21,
          durationMinutes: 30,
          tankId: 'back',
          gasMix: _air,
          order: 1,
        ),
      ],
      createdAt: DateTime(2026, 12, 7),
      updatedAt: DateTime(2026, 12, 7),
    );

void main() {
  group('repository', () {
    late DivePlanRepository repository;

    setUp(() async {
      await setUpTestDatabase();
      repository = DivePlanRepository();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test('save then get keeps the notes in runtime order', () async {
      await repository.savePlan(_plan(annotations: [_stage, _junction]));
      final loaded = await repository.getPlan('plan-notes');
      expect(loaded!.annotations, [_stage, _junction]);
    });

    test('a plan without notes saves none', () async {
      await repository.savePlan(_plan());
      final loaded = await repository.getPlan('plan-notes');
      expect(loaded!.annotations, isEmpty);
    });

    test('removing every note saves the plan without them', () async {
      await repository.savePlan(_plan(annotations: [_junction]));
      await repository.savePlan(_plan());
      final loaded = await repository.getPlan('plan-notes');
      expect(loaded!.annotations, isEmpty);
    });
  });

  group('plan file', () {
    test('export and import keep the notes under fresh ids', () {
      final restored = subplanFromJson(
        planToSubplanJson(_plan(annotations: [_stage, _junction])),
      );
      expect(restored.annotations, hasLength(2));
      expect(restored.annotations.map((a) => a.tag), ['Drop stage', 'First T']);
      expect(restored.annotations.last.icon, PlanAnnotationIcon.junction);
      expect(restored.annotations.last.description, 'Jump left');
      expect(
        restored.annotations.map((a) => a.id),
        isNot(contains(_junction.id)),
      );
    });

    test('a plan without notes writes no key for them', () {
      final json = planToSubplanJson(_plan());
      expect(json, isNot(contains('annotations')));
      expect(subplanFromJson(json).annotations, isEmpty);
    });

    test('an unreadable note is skipped, the rest imported', () {
      final map =
          jsonDecode(planToSubplanJson(_plan(annotations: [_junction])))
              as Map<String, dynamic>;
      ((map['plan'] as Map<String, dynamic>)['annotations'] as List).add({
        'id': 'x',
        't': 'later',
      });
      final restored = subplanFromJson(jsonEncode(map));
      expect(restored.annotations.single.tag, 'First T');
    });

    test('an overlong imported tag is cut to the editor limit', () {
      final note = PlanAnnotation.tryFromJson({
        'id': 'n',
        't': 60,
        'd': 10,
        'tag': 'x' * 40,
      })!;
      expect(note.tag, 'x' * PlanAnnotation.maxTagLength);
    });

    test('a hand-written note without an id is imported', () {
      final map =
          jsonDecode(planToSubplanJson(_plan())) as Map<String, dynamic>;
      (map['plan'] as Map<String, dynamic>)['annotations'] = [
        {'t': 600, 'd': 21, 'tag': 'Stage drop'},
      ];
      final note = subplanFromJson(jsonEncode(map)).annotations.single;
      expect(note.tag, 'Stage drop');
      expect(note.runtimeSeconds, 600);
      expect(note.id, isNotEmpty);
    });
  });

  group('editor state', () {
    test('the mapper carries the notes both ways', () {
      final plan = _plan(annotations: [_stage, _junction]);
      final state = stateFromDivePlan(plan);
      expect(state.annotations, [_stage, _junction]);
      expect(divePlanFromState(state).annotations, [_stage, _junction]);
    });

    test('the engine never sees them', () {
      final state = stateFromDivePlan(_plan(annotations: [_junction]));
      expect(planForEngine(state).annotations, isEmpty);
      expect(planForEngine(state), planForEngine(stateFromDivePlan(_plan())));
    });

    test('the notifier adds, updates and removes, in runtime order', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(divePlanNotifierProvider.notifier);

      notifier.addAnnotation(_junction);
      notifier.addAnnotation(_stage);
      var state = container.read(divePlanNotifierProvider);
      expect(state.annotations.map((a) => a.id), ['n-stage', 'n-junction']);
      expect(state.isDirty, isTrue);

      notifier.updateAnnotation(_stage.copyWith(runtimeSeconds: 900));
      state = container.read(divePlanNotifierProvider);
      expect(state.annotations.map((a) => a.id), ['n-junction', 'n-stage']);

      notifier.removeAnnotation('n-junction');
      state = container.read(divePlanNotifierProvider);
      expect(state.annotations.single.id, 'n-stage');

      // Unknown ids change nothing.
      notifier.updateAnnotation(
        const PlanAnnotation(
          id: 'missing',
          runtimeSeconds: 1,
          depthMeters: 1,
          tag: 'x',
        ),
      );
      notifier.removeAnnotation('missing');
      expect(
        container.read(divePlanNotifierProvider).annotations,
        hasLength(1),
      );
    });
  });
}
