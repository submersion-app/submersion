import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;

import '../../helpers/test_database.dart';

/// A diluent that is also the bailout (issue #5499) is saved with the plan
/// and kept by plan file export and import.
const _air = GasMix(o2: 21);

domain.DivePlan _plan({bool alsoBailout = true}) => domain.DivePlan(
  id: 'plan-dilout',
  name: 'Sidemount CCR',
  mode: domain.PlanMode.ccr,
  tanks: [
    DiveTank(
      id: 'dil',
      volume: 11.1,
      startPressure: 207,
      gasMix: _air,
      role: TankRole.diluent,
      diluentAlsoBailout: alsoBailout,
    ),
    const DiveTank(
      id: 'o2',
      volume: 3,
      startPressure: 200,
      gasMix: GasMix(o2: 100),
      role: TankRole.oxygenSupply,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 30,
      tankId: 'dil',
      gasMix: _air,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 30,
      durationMinutes: 20,
      tankId: 'dil',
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

    test('save then get keeps the flag', () async {
      await repository.savePlan(_plan());
      final loaded = await repository.getPlan('plan-dilout');
      final dil = loaded!.tanks.firstWhere((t) => t.id == 'dil');
      expect(dil.diluentAlsoBailout, isTrue);
      expect(dil.isBailoutDiluent, isTrue);
      expect(
        loaded.tanks.firstWhere((t) => t.id == 'o2').diluentAlsoBailout,
        isFalse,
      );
    });

    test('clearing the flag saves it cleared', () async {
      await repository.savePlan(_plan());
      await repository.savePlan(_plan(alsoBailout: false));
      final loaded = await repository.getPlan('plan-dilout');
      expect(
        loaded!.tanks.firstWhere((t) => t.id == 'dil').diluentAlsoBailout,
        isFalse,
      );
    });
  });

  group('plan file', () {
    test('export and import keep the flag', () {
      final restored = subplanFromJson(planToSubplanJson(_plan()));
      final dil = restored.tanks.firstWhere((t) => t.role == TankRole.diluent);
      expect(dil.diluentAlsoBailout, isTrue);
    });

    test('a plan without the flag writes no key for it', () {
      final json = planToSubplanJson(_plan(alsoBailout: false));
      expect(json, isNot(contains('diluentAlsoBailout')));
      final restored = subplanFromJson(json);
      expect(restored.tanks.every((t) => !t.diluentAlsoBailout), isTrue);
    });

    test('a foreign value reads as off', () {
      final map =
          jsonDecode(planToSubplanJson(_plan())) as Map<String, dynamic>;
      final tanks = ((map['plan'] as Map<String, dynamic>)['tanks'] as List)
          .cast<Map<String, dynamic>>();
      tanks.first['diluentAlsoBailout'] = 'yes';
      final restored = subplanFromJson(jsonEncode(map));
      expect(restored.tanks.every((t) => !t.diluentAlsoBailout), isTrue);
    });
  });
}
