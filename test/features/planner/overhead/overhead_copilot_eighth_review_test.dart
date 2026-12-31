import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_files.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_assumptions_sheet.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_sketch.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../helpers/test_app.dart';

/// Regressions for the eighth review of PR #5536 (issue #5534): the team
/// turn pressure in the gas row, the sketch's scale and what a screen reader
/// hears of it, and the current in the assumptions sheet.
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

domain.DivePlan _plan({
  List<OverheadBuddy> team = const [],
  List<PlanSegment>? segments,
  PlanOverhead? overhead,
  double volume = 24,
  domain.TurnPressureRule? rule = domain.TurnPressureRule.thirds,
}) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  turnPressureRule: rule,
  sacBottom: 20,
  sacDeco: 20,
  sacStressed: 20,
  reservePressure: 50,
  tanks: [
    DiveTank(
      id: 'back',
      volume: volume,
      startPressure: 230,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: segments ?? [_seg('down', 12, 60, 0), _seg('in', 12, 3600, 1)],
  overhead: overhead ?? PlanOverhead(team: team),
  createdAt: DateTime.utc(2026, 12, 14),
  updatedAt: DateTime.utc(2026, 12, 14),
);

void main() {
  test('the gas row shows the pressure the diver reads when a buddy turns '
      'the team first (D12)', () {
    // A buddy on half the gas at the same SAC reaches their third first.
    final outcome =
        const PlanEngine(
          config: PlanEngineConfig(gasModel: GasModel.ideal),
        ).compute(
          _plan(
            team: const [
              OverheadBuddy(
                id: 'b',
                name: 'Ben',
                sacLitersPerMinute: 20,
                cylinderLiters: 12,
                startBar: 230,
                reserveBar: 50,
              ),
            ],
          ),
        );
    final overhead = outcome.overhead!;
    expect(overhead.turnedByRule, isTrue);
    final me = overhead.divers.singleWhere((d) => d.diver.isActive);
    final back = outcome.tankUsages.singleWhere((u) => u.tankId == 'back');
    // Thirds of 230 - 50 bar would say 170 bar; the team turns at 200.
    expect(me.turnByRuleBar, closeTo(170, 1e-6));
    expect(back.turnPressureBar, closeTo(me.pressureAtTurnBar, 1e-6));
    expect(back.turnPressureBar, closeTo(200, 1));
  });

  test('a diver who turns the team first keeps the rule pressure', () {
    final outcome = const PlanEngine(
      config: PlanEngineConfig(gasModel: GasModel.ideal),
    ).compute(_plan(team: const []));
    final back = outcome.tankUsages.singleWhere((u) => u.tankId == 'back');
    expect(back.turnPressureBar, closeTo(170, 1e-6));
  });

  OverheadSketch circuit({
    required double? closing,
    String to = 'T1',
    bool headed = true,
  }) => OverheadSketch.layout(
    overheadRouteFor(
      _plan(
        segments: [
          _seg('down', 12, 60, 0),
          _seg('a', 12, 600, 1),
          _seg('b', 12, 600, 2),
          _seg('c', 12, 600, 3),
        ],
        overhead: PlanOverhead(
          entrancePassage: PassageInfo(headingDeg: headed ? 0 : null),
          markers: [
            RouteMarker(
              id: 'j1',
              afterSegmentId: 'a',
              kind: RouteMarkerKind.junction,
              label: 'T1',
              next: PassageInfo(headingDeg: headed ? 90 : null),
            ),
            RouteMarker(
              id: 'j2',
              afterSegmentId: 'b',
              kind: RouteMarkerKind.junction,
              label: 'T2',
              next: PassageInfo(headingDeg: closing),
            ),
            RouteMarker(
              id: 'j3',
              afterSegmentId: 'c',
              kind: RouteMarkerKind.junction,
              label: to,
            ),
          ],
        ),
      ),
    )!,
    turnSeconds: 660 + 300,
  );

  group('a circuit back to a junction', () {
    OverheadSketch sketch({required double closing, String to = 'T1'}) =>
        circuit(closing: closing, to: to);

    test('stays to scale when its heading and length meet the junction', () {
      // T1 to T2 east, then the same length west back to T1.
      expect(sketch(closing: 270).toScale, isTrue);
    });

    test('is schematic when the drawing has to bend it to meet the '
        'junction', () {
      // Heading south from T2 lands far from T1.
      expect(sketch(closing: 180).toScale, isFalse);
    });

    test('is schematic when a passage loops back to where it left', () {
      expect(sketch(closing: 270, to: 'T2').toScale, isFalse);
    });

    test('without headings asks for them rather than saying it was bent', () {
      final drawn = circuit(closing: null, headed: false);
      expect(drawn.toScale, isFalse);
      expect(drawn.bentToFit, isFalse);
    });

    test('stays to scale when the miss is small against the whole circuit', () {
      // East, south and west 150 m each, the west one 10% long, then north
      // 120 m to T4 and a 30 m passage back to T1: it misses T1 by 15 m,
      // half the closing passage but a fortieth of the circuit.
      RouteMarker at(String id, String after, String label, double? heading) =>
          RouteMarker(
            id: id,
            afterSegmentId: after,
            kind: RouteMarkerKind.junction,
            label: label,
            next: PassageInfo(headingDeg: heading),
          );
      final drawn = OverheadSketch.layout(
        overheadRouteFor(
          _plan(
            segments: [
              _seg('down', 12, 60, 0),
              _seg('a', 12, 600, 1),
              _seg('b', 12, 600, 2),
              _seg('c', 12, 600, 3),
              _seg('d', 12, 660, 4),
              _seg('e', 12, 480, 5),
              _seg('f', 12, 120, 6),
            ],
            overhead: PlanOverhead(
              entrancePassage: const PassageInfo(headingDeg: 0),
              markers: [
                at('j1', 'a', 'T1', 90),
                at('j2', 'b', 'T2', 180),
                at('j3', 'c', 'T3', 270),
                at('j4', 'd', 'T4', 0),
                at('j5', 'e', 'T5', 0),
                at('j6', 'f', 'T1', null),
              ],
            ),
          ),
        )!,
      );
      expect(drawn.bentToFit, isFalse);
      expect(drawn.toScale, isTrue);
    });
  });

  test('a screen reader hears each passage, the exit and the turn', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final text = overheadSketchDescription(l10n, circuit(closing: 270));
    final lines = text.split('\n');
    expect(lines.first, l10n.plannerOverhead_sketch_title);
    expect(text, contains('Passage 1, Entrance to T1, on the exit'));
    expect(text, contains('Passage 2, T1 to T2'));
    expect(text, contains('Passage 3, T2 to T1'));
    // Turned halfway along the passage from T1 to T2.
    expect(lines.last, 'The team turns in Passage 2, T1 to T2');
  });

  testWidgets('a bent sketch says why it is schematic', (tester) async {
    Future<String> note(OverheadSketch sketch) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: SizedBox(
            width: 400,
            child: OverheadRouteSketch(sketch: sketch),
          ),
        ),
      );
      return tester
          .widget<Text>(find.byKey(const Key('overheadSketchSchematic')))
          .data!;
    }

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      await note(circuit(closing: 180)),
      l10n.plannerOverhead_sketch_schematicBent,
    );
    final semantics = tester.getSemantics(
      find.byKey(const Key('overheadSketchSemantics')),
    );
    expect(semantics.label, contains('Passage 3, T2 to T1'));
  });

  group('the assumptions sheet with a current', () {
    Future<void> open(WidgetTester tester, double current) async {
      final outcome =
          const PlanEngine(
            config: PlanEngineConfig(gasModel: GasModel.ideal),
          ).compute(
            _plan(
              overhead: PlanOverhead(
                entrancePassage: PassageInfo(currentMetersPerMinute: current),
              ),
            ),
          );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOverheadAssumptionsSheet(
                context,
                outcome: outcome.overhead!,
                units: OverheadUnits(const UnitFormatter(AppSettings())),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows k and the unchanged rule when it speeds the exit', (
      tester,
    ) async {
      await open(tester, 3);
      expect(
        find.textContaining('At 1 or less the way in keeps 33'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Passage 1, Entrance to End of the way in: Against me, 3',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the adjusted rule and the passage when it slows it', (
      tester,
    ) async {
      await open(tester, -3);
      expect(find.textContaining("f' = f / k"), findsOneWidget);
      expect(find.textContaining('With me, 3'), findsOneWidget);
    });
  });

  group('ninth review', () {
    test('a buddy, passage or pace a file gives out of range is not read', () {
      // 1e999 parses as infinity: a hand-written file can carry it.
      Map<String, Object?> buddy(String field) =>
          (jsonDecode(
                  '{"id": "b", "name": "B", "sac": 20, "liters": 12, '
                  '"start": 230, "reserve": 50}',
                )
                as Map<String, Object?>)
            ..[field] = jsonDecode('1e999');
      for (final field in ['sac', 'liters', 'start', 'reserve']) {
        expect(OverheadBuddy.tryFromJson(buddy(field)), isNull, reason: field);
      }
      expect(
        OverheadBuddy.tryFromJson(buddy('sac')..['sac'] = double.nan),
        isNull,
      );
      final passage = PassageInfo.fromJson(
        jsonDecode('{"heading": 1e999, "current": -1e999}'),
      );
      expect(passage.headingDeg, isNull);
      expect(passage.currentMetersPerMinute, isNull);
    });

    test('a plan without usable gas of its own keeps its overhead route', () {
      final plan = _plan();
      final outcome = const PlanEngine(
        config: PlanEngineConfig(gasModel: GasModel.ideal),
      ).compute(plan.copyWith(tanks: [plan.tanks.single.copyWith(volume: 0)]));
      expect(outcome.overhead, isNotNull);
      expect(outcome.overhead!.divers, isEmpty);
      // The engine's own gas issue still says what is wrong.
      expect(outcome.issues.map((i) => i.type), contains(PlanIssueType.gasOut));
    });

    test('a buddy falling short does not hide the diver\'s own ascent', () {
      final outcome =
          const PlanEngine(
            config: PlanEngineConfig(gasModel: GasModel.ideal),
          ).compute(
            _plan(
              volume: 30,
              segments: [_seg('down', 40, 120, 0), _seg('in', 40, 12 * 60, 1)],
              team: const [
                OverheadBuddy(
                  id: 'b',
                  name: 'B',
                  sacLitersPerMinute: 20,
                  cylinderLiters: 3,
                  startBar: 230,
                  reserveBar: 50,
                ),
              ],
              rule: null,
            ),
          );
      final types = outcome.issues.map((i) => i.type);
      expect(types, contains(PlanIssueType.overheadShortfall));
      expect(types, contains(PlanIssueType.overheadAscentNotCovered));
    });
  });

  group('tenth review', () {
    testWidgets('a current that blocks the exit is not shown as no effect', (
      tester,
    ) async {
      final outcome =
          const PlanEngine(
            config: PlanEngineConfig(gasModel: GasModel.ideal),
          ).compute(
            _plan(
              overhead: const PlanOverhead(
                entrancePassage: PassageInfo(currentMetersPerMinute: -20),
              ),
            ),
          );
      expect(outcome.overhead!.blockedByCurrent, isTrue);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOverheadAssumptionsSheet(
                context,
                outcome: outcome.overhead!,
                units: OverheadUnits(const UnitFormatter(AppSettings())),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.textContaining('At 1 or less'), findsNothing);
      expect(
        find.text(l10n.plannerOverhead_sheet_currentBlocked),
        findsOneWidget,
      );
    });

    test('a saved plan or series is shared with its exit at the '
        "diver's rates", () {
      const config = PlanEngineConfig(
        gasModel: GasModel.ideal,
        descentRate: 10,
      );
      final stored = withOverheadSegments(
        _plan(
          segments: [
            _seg('down', 10, 60, 0),
            _seg('deeper', 20, 300, 1).copyWith(splitAtConfiguredRate: true),
            _seg('in', 20, 300, 2),
          ],
        ),
      );
      final expected = planToSubplanJson(
        planForStorage(stored, config),
        config,
      );
      expect(expected, isNot(planToSubplanJson(stored)));
      expect(utf8.decode(subplanExport(stored, config).bytes), expected);

      final series = StoredSeries(
        id: 's',
        name: 'Pair',
        dives: [StoredSeriesDive(plan: stored)],
      );
      final exported = utf8.decode(seriesExport(series, config).bytes);
      expect(
        exported,
        seriesToSubplanJson(
          series.copyWith(
            dives: [StoredSeriesDive(plan: planForStorage(stored, config))],
          ),
          config,
        ),
      );
      expect(exported, isNot(seriesToSubplanJson(series)));
    });
  });
}
