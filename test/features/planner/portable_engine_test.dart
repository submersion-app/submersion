import '../../helpers/mock_providers.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_files.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import '../../helpers/test_database.dart';
import 'package:flutter/material.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_sheet.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';

void main() {
  test(
    'compare real sender and receiver with deliberately different settings',
    () async {
      await setUpTestDatabase();
      addTearDown(() => DatabaseService.instance.resetForTesting());
      final repo = DivePlanRepository();
      const a = PlanEngineConfig(
        ppO2Working: 1.32,
        ppO2Deco: 1.55,
        ppO2DecoBandsEnabled: true,
        ppO2DecoBand1: 1.39,
        ppO2DecoBand2: 1.48,
        ppO2DecoBand3: 1.52,
        hypercapniaEnabled: true,
        hypercapniaFactor: 3.7,
        hypercapniaMinutes: 4,
        ccrDiluentModPpO2: 1.36,
        cnsWarningThreshold: 70,
        o2Narcotic: false,
        endLimitMeters: 32,
        bestMixEndMeters: 27,
        otuLimit: 260,
        loopVolumeLiters: 7,
        buddyFactor: 2.2,
        scrInjectionRateLpm: 11.5,
        scrVo2Lpm: 1.15,
        pscrVo2Lpm: 1.35,
        pscrRatio: 91,
        descentRate: 17,
        ascentRate: 8,
        intermediateAscentRate: 5,
        shallowAscentRate: 2.5,
        finalAscentRate: 1.5,
        lastStopDepth: 6,
        gasSwitchStopSeconds: 20,
        sacBottom: 19,
        sacDeco: 16,
        sacStressedFactor: 2.8,
        problemSolvingMinutes: 0,
        deviationDepthDelta: 4,
        deviationTimeMinutes: 7,
        gfLow: 37,
        gfHigh: 82,
        bailoutGfLow: 33,
        bailoutGfHigh: 77,
        reservePressure: 55,
        batteryReserveFraction: 0.29,
        walkSpeedMps: 0.71,
        ccrAscentSetpointStages: [
          SetpointStage(depthMeters: 6, setpointBar: 1.1),
        ],
        airBreakPolicy: AirBreakPolicy(o2Seconds: 90, breakSeconds: 30),
        turnPressureRule: TurnPressureRule.custom,
        turnPressureFraction: 0.4,
        ccrSetpointLow: 0.8,
        ccrSetpointHigh: 1.25,
        o2MetabolicRateLpm: 1.4,
        gasModel: GasModel.ideal,
        cnsMethod: CnsCalculationMethod.classic,
        maxO2DepthEnabled: true,
        maxO2DepthMeters: 5,
        ccrSetpointSwitchDepth: 8,
      );
      const b = PlanEngineConfig(
        o2MetabolicRateLpm: 0.8,
        gasModel: GasModel.real,
        cnsMethod: CnsCalculationMethod.shearwater,
        maxO2DepthEnabled: true,
        maxO2DepthMeters: 7,
        ccrSetpointSwitchDepth: 18,
      );
      final input =
          subplanFromJson(
            File(
              'test/features/planner/multilevel_ccr.subplan',
            ).readAsStringSync(),
          ).copyWith(
            clearSetpointSwitchDepth: true,
            clearMaxO2DepthMeters: true,
            clearLastStopDepth: true,
          );
      final p = input.copyWith(
        tanks: [
          input.tanks.first.copyWith(decoSwitchDepth: 39),
          input.tanks[1],
          input.tanks[2].copyWith(decoSwitchDepth: 31),
          input.tanks.last.copyWith(decoSwitchDepth: 16),
        ],
      );
      final q = subplanFromJson(utf8.decode(subplanExport(p, a).bytes));
      await repo.savePlan(planForStorage(q, b));
      final r = (await repo.getPlan(q.id))!;
      expect(r.tanks.last.decoSwitchDepth, 16);

      expect(r.maxO2DepthMeters, isNull);
      expect(r.portableEngine, a);
      expect(r.copyWith(), r);
      final state = stateFromDivePlan(r);
      expect(state.copyWith(), state);
      expect(state.copyWith(clearPortableEngine: true), isNot(state));
      expect(p.portableEngine, isNull);
      final again = subplanFromJson(utf8.decode(subplanExport(r, b).bytes));
      final before = const PlanEngine(config: a).compute(p);
      final expectedBailout = const BailoutSolver(config: a).solve(p)!;
      // The file intentionally renews tank IDs. Compare physical positions.
      Object rows(DivePlan plan, List<PlanScheduleRow> schedule) => schedule
          .map(
            (row) => (
              row.kind,
              row.depthMeters,
              row.durationSeconds,
              row.runtimeSeconds,
              row.gasFO2,
              row.gasFHe,
              plan.tanks.indexWhere((t) => t.id == row.tankId),
            ),
          )
          .toList();
      for (final plan in [q, r, again, planForEngine(stateFromDivePlan(r))]) {
        expect(plan.portableEngine, a);
        expect(b.resolvedFor(plan), a.resolvedFor(p));
        expect(plan.tanks.last.decoSwitchDepth, 16);
        final after = const PlanEngine(config: b).compute(plan);
        expect(plan.tanks.map((t) => t.decoSwitchDepth), [39, null, 31, 16]);
        expect(rows(plan, after.schedule), rows(p, before.schedule));
        expect(
          after.issues.map((i) => (i.type, i.severity)),
          before.issues.map((i) => (i.type, i.severity)),
        );
        final bailout = const BailoutSolver(config: b).solve(plan)!;
        expect(
          rows(plan, bailout.worstCaseRows),
          rows(p, expectedBailout.worstCaseRows),
        );
        expect(
          bailout.worstCase.litersRequired,
          expectedBailout.worstCase.litersRequired,
        );
        expect(
          bailout.worstCase.ttsSeconds,
          expectedBailout.worstCase.ttsSeconds,
        );
        expect(
          bailout.bailoutTankUsages.map(
            (u) => (u.litersUsed, u.remainingPressure),
          ),
          expectedBailout.bailoutTankUsages.map(
            (u) => (u.litersUsed, u.remainingPressure),
          ),
        );
        expect(after.runtimeSeconds, before.runtimeSeconds);
        expect(after.ttsAtBottom, before.ttsAtBottom);
        expect(after.cnsEnd, before.cnsEnd);
        expect(
          after.tankUsages.map((x) => (x.litersUsed, x.remainingPressure)),
          before.tankUsages.map((x) => (x.litersUsed, x.remainingPressure)),
        );
      }
      final local = r.copyWith(clearPortableEngine: true);
      await repo.savePlan(local);
      final adopted = (await repo.getPlan(local.id))!;
      expect(adopted.portableEngine, isNull);
      expect(b.resolvedFor(adopted), b.resolvedFor(p));
      expect(adopted.tanks.last.decoSwitchDepth, 16);
      expect(
        const PlanEngine(config: b).compute(adopted).cnsEnd,
        isNot(before.cnsEnd),
      );
      expect(b.o2MetabolicRateLpm, 0.8);
    },
  );
  test('malformed snapshots fail closed and series omit private exposure', () {
    final p = subplanFromJson(
      File('test/features/planner/multilevel_ccr.subplan').readAsStringSync(),
    );
    final series = StoredSeries(
      id: 'series',
      name: 'Test',
      followedDiveId: 'private-id',
      dives: [
        StoredSeriesDive(plan: p),
        StoredSeriesDive(plan: p.copyWith(problemSolvingMinutes: 0)),
      ],
    );
    final bytes = utf8.decode(
      seriesExport(series, const PlanEngineConfig()).bytes,
    );
    expect(bytes, isNot(contains('private-id')));
    final decoded = jsonDecode(bytes);
    expect(decoded['series']['startingExposureOmitted'], true);
    final imported = seriesFromSubplanJson(bytes)!;
    expect(imported.dives.last.plan.problemSolvingMinutes, 0);
    expect(imported.dives.last.plan.portableEngine, const PlanEngineConfig());
    decoded['series']['dives'][1]['plan'].remove('engine');
    expect(
      () => seriesFromSubplanJson(jsonEncode(decoded)),
      throwsFormatException,
    );
    for (final e in <String, Object>{
      'gasModel': 'unknown',
      'gfLow': -1,
      'ascentRate': 0,
      'maxO2DepthEnabled': 42,
      'airBreakPolicy': {'o2Seconds': 0},
      'ccrAscentSetpointStages': [false],
    }.entries) {
      final bad = jsonDecode(bytes);
      bad['plan']['engine'][e.key] = e.value;
      expect(
        () => subplanFromJson(jsonEncode(bad)),
        throwsFormatException,
        reason: e.key,
      );
    }
    decoded['plan']['engine'].remove('cnsMethod');
    expect(() => subplanFromJson(jsonEncode(decoded)), throwsFormatException);
    decoded['plan'].remove('engine');
    expect(() => subplanFromJson(jsonEncode(decoded)), throwsFormatException);
  });
  testWidgets('shared and local choices identify exposure and legacy limits', (
    tester,
  ) async {
    bool? local;
    for (final shared in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                local = await chooseImportDefaults(
                  context,
                  shared: shared,
                  exposureMissing: true,
                );
              },
              child: const Text('Import'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Prior logged exposure'), findsOneWidget);
      expect(
        find.textContaining('No shared defaults'),
        shared ? findsNothing : findsOneWidget,
      );
      await tester.tap(
        find.text(shared ? 'Shared defaults' : 'Use my defaults'),
      );
      await tester.pumpAndSettle();
      expect(local, !shared);
    }
  });

  testWidgets(
    'Saved plans imports both portable files and series with explicit adoption',
    (tester) async {
      await tester.runAsync(() async {
        await setUpTestDatabase();
      });
      addTearDown(() => DatabaseService.instance.resetForTesting());
      final p = subplanFromJson(
        File('test/features/planner/multilevel_ccr.subplan').readAsStringSync(),
      );
      const sender = PlanEngineConfig(o2MetabolicRateLpm: 1.5);
      final series = StoredSeries(
        id: 's',
        name: 'Pair',
        followedDiveId: 'private',
        dives: [
          StoredSeriesDive(plan: p),
          StoredSeriesDive(plan: p.copyWith(id: 'p2')),
        ],
      );
      for (final pair in [
        (utf8.decode(subplanExport(p, sender).bytes), false),
        (utf8.decode(seriesExport(series, sender).bytes), true),
      ]) {
        late Future<String?> result;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentDiverIdProvider.overrideWith(
                (ref) => MockCurrentDiverIdNotifier(),
              ),
              planEngineConfigProvider.overrideWithValue(
                const PlanEngineConfig(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () {
                    result = importSharedPlan(context, ref, pair.$1);
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (pair.$2) {
          expect(find.textContaining('Prior logged exposure'), findsOneWidget);
        }
        await tester.tap(
          find.text(pair.$2 ? 'Use my defaults' : 'Shared defaults'),
        );
        await tester.pumpAndSettle();
        final id = await result;
        final plan = await DivePlanRepository().getPlan(id!);
        expect(plan!.portableEngine, pair.$2 ? null : sender);
      }
    },
  );
}
