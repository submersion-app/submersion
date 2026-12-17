import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/fake_hosts.dart';

/// The slate's overhead section (issue #5534): the team table, the names,
/// the assumptions line, and the page with its route sketch.
const _air = GasMix(o2: 21);
const _units = UnitFormatter(AppSettings());

final _labels = PlanSlateOverheadLabels(
  team: 'Team',
  diver: 'Diver',
  start: 'Start',
  turn: 'Turn',
  atTurn: 'At turn',
  worstCase: 'Worst case',
  you: 'You',
  defaultName: (n) => 'Diver $n',
  sketch: 'Route',
  entrance: 'Entrance',
  turnMark: 'Turn',
  assumptions: (rule, stress, minutes) => '$rule | $stress | $minutes',
  noRule: 'no rule',
  turnAt: (minutes) => 'Turn at $minutes min',
  turnEnd: (minutes) => 'Rule not reached, turn at $minutes min',
  turnNoRule: 'No turn rule',
  adjusted: (fraction) => 'adjusted $fraction',
  disclaimer: 'Plan, not a guarantee.',
  warning: (issue, units) => 'warn ${issue.type.name}',
);

PlanSegment _seg(String id, int seconds, int order) => PlanSegment(
  id: id,
  targetDepth: 15,
  durationSeconds: seconds,
  tankId: 'back',
  gasMix: _air,
  order: order,
);

domain.DivePlan _cavePlan({
  domain.TurnPressureRule rule = domain.TurnPressureRule.thirds,
  bool solo = false,
}) {
  final withTeam = withOverheadSegments(
    domain.DivePlan(
      id: 'cave',
      name: 'Cave',
      mode: domain.PlanMode.oc,
      turnPressureRule: rule,
      sacBottom: 15,
      // A stress factor of 2: thirds no longer cover a partner.
      sacStressed: 30,
      reservePressure: 50,
      tanks: const [
        DiveTank(
          id: 'back',
          volume: 24,
          startPressure: 230,
          gasMix: _air,
          role: TankRole.backGas,
        ),
      ],
      segments: [
        _seg('main', 900, 0),
        _seg('side', 300, 1),
        _seg('on', 600, 2),
      ],
      overhead: const PlanOverhead(
        // Current against the exit, so the fraction is adjusted.
        entrancePassage: PassageInfo(headingDeg: 0, currentMetersPerMinute: -5),
        team: [
          OverheadBuddy(
            id: 'b1',
            name: '',
            sacLitersPerMinute: 25,
            cylinderLiters: 12,
            startBar: 200,
            reserveBar: 50,
          ),
          OverheadBuddy(
            id: 'b2',
            name: ' Kim ',
            sacLitersPerMinute: 15,
            cylinderLiters: 24,
            startBar: 230,
            reserveBar: 50,
          ),
        ],
        markers: [
          RouteMarker(
            id: 'm1',
            afterSegmentId: 'main',
            kind: RouteMarkerKind.junction,
            label: 'T1',
            next: PassageInfo(headingDeg: 90),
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
  return solo
      ? withTeam.copyWith(overhead: withTeam.overhead!.copyWith(team: const []))
      : withTeam;
}

const _engine = PlanEngine(config: PlanEngineConfig(gasModel: GasModel.ideal));

OverheadOutcome _outcome({
  domain.TurnPressureRule rule = domain.TurnPressureRule.thirds,
  bool solo = false,
}) => _engine.compute(_cavePlan(rule: rule, solo: solo)).overhead!;

void main() {
  test('the team is named as the slate prints it', () {
    expect(planSlateOverheadNames(_outcome(), _labels), [
      'You',
      'Diver 1',
      'Kim',
    ]);
  });

  test('a row holds the pressures and the worst case, marked when short', () {
    final outcome = _outcome();
    for (final d in outcome.divers) {
      final cells = planSlateOverheadCells(d, 'X', _units);
      expect(cells, hasLength(5));
      expect(cells.first, 'X');
      expect(cells.last.endsWith(' !'), !d.covered);
    }
    // Under stress, thirds cannot cover a partner.
    expect(outcome.divers.any((d) => !d.covered), isTrue);
  });

  test('without a rule the turn column is empty and the line says so', () {
    final outcome = _outcome(rule: domain.TurnPressureRule.off);
    expect(planSlateOverheadCells(outcome.divers.first, 'X', _units)[2], '--');
    expect(
      planSlateOverheadAssumptions(outcome, _labels),
      startsWith('no rule'),
    );
  });

  test('the turn line says what the editor says', () {
    final byRule = _outcome();
    expect(byRule.turnedByRule, isTrue);
    expect(
      planSlateOverheadTurnLine(byRule, _labels),
      allOf(startsWith('Turn at '), contains('adjusted')),
    );
    expect(
      planSlateOverheadTurnLine(
        _outcome(rule: domain.TurnPressureRule.off),
        _labels,
      ),
      startsWith('No turn rule'),
    );
    // Alone, the diver does not use all usable gas on this way in.
    final notReached = _outcome(
      rule: domain.TurnPressureRule.allUsable,
      solo: true,
    );
    expect(notReached.turnedByRule, isFalse);
    expect(
      planSlateOverheadTurnLine(notReached, _labels),
      startsWith('Rule not reached'),
    );
  });

  test('the assumptions line gives the fraction in percent', () {
    expect(
      planSlateOverheadAssumptions(_outcome(), _labels),
      startsWith('33.3 %'),
    );
  });

  test('the overhead warnings print, so the slate never reads all clear '
      'when the editor warns', () {
    const issues = [
      PlanIssue(
        type: PlanIssueType.ppO2High,
        severity: PlanIssueSeverity.warning,
        message: 'not an overhead one',
      ),
      PlanIssue(
        type: PlanIssueType.overheadPastTurn,
        severity: PlanIssueSeverity.critical,
        message: 'past the turn',
      ),
      PlanIssue(
        type: PlanIssueType.overheadAscentNotCovered,
        severity: PlanIssueSeverity.warning,
        message: 'ascent',
      ),
    ];
    // Only a critical one prints as critical.
    expect(planSlateOverheadWarnings(issues, _units, _labels), [
      (text: 'warn overheadPastTurn', critical: true),
      (text: 'warn overheadAscentNotCovered', critical: false),
    ]);
  });

  test('the section prints on a page, sketch included', () async {
    final outcome = _outcome();
    expect(outcome.currentFactor, greaterThan(1));
    final section = planSlateOverheadSection(
      outcome,
      _units,
      _labels,
      issues: const [
        PlanIssue(
          type: PlanIssueType.overheadPastTurn,
          severity: PlanIssueSeverity.critical,
          message: 'past the turn',
        ),
      ],
    );
    expect(section, isNotEmpty);
    final doc = pw.Document()..addPage(pw.MultiPage(build: (_) => section));
    final bytes = await doc.save();
    expect(bytes, isNotEmpty);
  });

  test(
    'the slate hands the plan\'s overhead warnings to the section',
    () async {
      // PdfFonts asks the font host first; offline, it falls back.
      serveFakeHost('fonts.gstatic.com');
      final plan = _cavePlan();
      final outcome = _engine.compute(plan);
      final overheadIssues = [
        for (final issue in outcome.issues)
          if (issue.type.name.startsWith('overhead')) issue,
      ];
      // Thirds no longer cover a partner here: the team check warns.
      expect(overheadIssues, isNotEmpty);
      final worded = <PlanIssue>[];
      final labels = PlanSlateLabels(
        runtimeTable: '',
        gasPlan: '',
        contingencies: '',
        lostGasLabel: (gas) => gas,
        rangeTable: '',
        bailout: '',
        duration: '',
        depth: '',
        runtime: '',
        gas: '',
        turnAt: '',
        minGas: '',
        problemSolving: '',
        noTurnRule: '',
        noStartPressure: '',
        noVolume: '',
        base: '',
        notes: '',
        note: '',
        minutes: (value) => value,
        maxPrefix: '',
        noEligibleBailoutGas: (depth, mod) => '',
        overhead: PlanSlateOverheadLabels(
          team: _labels.team,
          diver: _labels.diver,
          start: _labels.start,
          turn: _labels.turn,
          atTurn: _labels.atTurn,
          worstCase: _labels.worstCase,
          you: _labels.you,
          defaultName: _labels.defaultName,
          sketch: _labels.sketch,
          entrance: _labels.entrance,
          turnMark: _labels.turnMark,
          assumptions: _labels.assumptions,
          noRule: _labels.noRule,
          turnAt: _labels.turnAt,
          turnEnd: _labels.turnEnd,
          turnNoRule: _labels.turnNoRule,
          adjusted: _labels.adjusted,
          disclaimer: _labels.disclaimer,
          warning: (issue, units) {
            worded.add(issue);
            return issue.message;
          },
        ),
      );
      final bytes = await const PlanSlatePdfService().buildSlate(
        plan: plan,
        outcome: outcome,
        deviations: const [],
        lostGas: const [],
        rangeTable: null,
        bailout: null,
        units: _units,
        labels: labels,
        deviationDepthDelta: 5,
        deviationTimeMinutes: 5,
        gfLow: 50,
        gfHigh: 85,
      );
      expect(bytes, isNotEmpty);
      expect(worded, overheadIssues);
    },
  );
}
