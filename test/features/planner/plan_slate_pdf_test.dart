import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/range_table_service.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_files.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../helpers/fake_hosts.dart';
import '../../helpers/pdf_text.dart';

const _air = GasMix(o2: 21);
const _ean50 = GasMix(o2: 50);
const _airTank = DiveTank(
  id: 'tank-1',
  volume: 11.1,
  startPressure: 207.0,
  gasMix: _air,
  // Diluent is now an explicit per-tank choice on a loop plan, honoured by
  // TankRoleResolver and never inferred from being breathed -- needed for
  // the CCR bailout-slate case below.
  role: TankRole.diluent,
);
const _decoTank = DiveTank(
  id: 'tank-2',
  volume: 7.0,
  startPressure: 200.0,
  gasMix: _ean50,
  role: TankRole.deco,
);
const _bailoutTank = DiveTank(
  id: 'tank-3',
  volume: 11.1,
  startPressure: 232.0,
  gasMix: _air,
  role: TankRole.bailout,
);

final _labels = PlanSlateLabels(
  runtimeTable: 'Deco schedule',
  contingencies: 'Contingencies',
  lostGasLabel: (gas) => 'Lost $gas',
  rangeTable: 'Range table',
  bailout: 'Bailout',
  duration: 'Duration',
  depth: 'Depth',
  runtime: 'RT',
  gas: 'Gas',
  turnAt: 'Turn',
  minGas: 'Min gas',
  problemSolving: 'Problem solving',
  noTurnRule: 'No rule',
  noStartPressure: 'No start pressure',
  noVolume: 'No size',
  base: 'Base',
  notes: 'Notes',
  note: 'Note',
  minutes: (value) => '$value min',
  maxPrefix: 'max',
  noEligibleBailoutGas: (depth, deepestMod) => 'No gas: $depth, $deepestMod',
);

final _overheadLabels = PlanSlateLabels(
  runtimeTable: _labels.runtimeTable,
  contingencies: _labels.contingencies,
  lostGasLabel: _labels.lostGasLabel,
  rangeTable: _labels.rangeTable,
  bailout: _labels.bailout,
  duration: _labels.duration,
  depth: _labels.depth,
  runtime: _labels.runtime,
  gas: _labels.gas,
  turnAt: _labels.turnAt,
  minGas: _labels.minGas,
  problemSolving: _labels.problemSolving,
  noTurnRule: _labels.noTurnRule,
  noStartPressure: _labels.noStartPressure,
  noVolume: _labels.noVolume,
  base: _labels.base,
  notes: _labels.notes,
  note: _labels.note,
  minutes: _labels.minutes,
  maxPrefix: _labels.maxPrefix,
  noEligibleBailoutGas: _labels.noEligibleBailoutGas,
  overhead: PlanSlateOverheadLabels(
    team: 'Team',
    diver: 'Diver',
    start: 'Start',
    turn: 'Turn',
    atTurn: 'At turn',
    worstCase: 'Worst case',
    you: 'You',
    defaultName: (number) => 'Diver $number',
    sketch: 'Route',
    entrance: 'Entrance',
    turnMark: 'Turn',
    assumptions: (rule, stress, minutes) => '$rule | $stress | $minutes',
    noRule: 'No rule',
    turnAt: (minutes) => 'Turn at $minutes min',
    turnEnd: (minutes) => 'Turn at end, $minutes min',
    turnNoRule: 'No turn rule',
    adjusted: (fraction) => 'Adjusted $fraction',
    disclaimer: 'Plan, not a guarantee.',
    warning: (issue, units) => issue.message,
  ),
);

domain.DivePlan _plan({domain.PlanMode mode = domain.PlanMode.oc}) {
  return domain.DivePlan(
    id: 'plan-1',
    name: 'Slate test',
    gfLow: 40,
    gfHigh: 80,
    mode: mode,
    turnPressureRule: domain.TurnPressureRule.thirds,
    segments: [
      PlanSegment.travel(
        id: 'seg-1',
        fromDepth: 0,
        targetDepth: 45.0,
        tankId: 'tank-1',
        gasMix: _air,
        order: 0,
        ratePerMinute: 18.0,
      ),
      PlanSegment.hold(
        id: 'seg-2',
        depth: 45.0,
        durationMinutes: 25,
        tankId: 'tank-1',
        gasMix: _air,
        order: 1,
      ),
    ],
    tanks: const [_airTank, _decoTank, _bailoutTank],
    createdAt: DateTime(2026, 7, 5),
    updatedAt: DateTime(2026, 7, 5),
  );
}

PlanSegment _overheadSegment(String id, int seconds, int order) => PlanSegment(
  id: id,
  targetDepth: 15,
  durationSeconds: seconds,
  tankId: 'back',
  gasMix: _air,
  order: order,
);

domain.DivePlan _overheadPlan() => withOverheadSegments(
  domain.DivePlan(
    id: 'cave',
    name: 'Cave',
    mode: domain.PlanMode.oc,
    turnPressureRule: domain.TurnPressureRule.thirds,
    sacBottom: 15,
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
      _overheadSegment('main', 900, 0),
      _overheadSegment('side', 300, 1),
      _overheadSegment('on', 600, 2),
    ],
    overhead: const PlanOverhead(
      team: [
        OverheadBuddy(
          id: 'buddy',
          name: '',
          sacLitersPerMinute: 25,
          cylinderLiters: 12,
          startBar: 200,
          reserveBar: 50,
        ),
      ],
      markers: [
        RouteMarker(
          id: 'turn',
          afterSegmentId: 'main',
          kind: RouteMarkerKind.turnBack,
          label: 'T1',
        ),
      ],
    ),
    createdAt: DateTime(2026, 7, 5),
    updatedAt: DateTime(2026, 7, 5),
  ),
);

Future<List<int>> _build(
  domain.DivePlan plan, {
  List<PlanSlateProfilePoint> profile = const [],
  List<PlanSlateSetting> settings = const [],
  PlanSlatePdfFormat format = PlanSlatePdfFormat.printable,
  RangeTable? rangeTable,
  List<DeviationOutcome>? deviations,
  BailoutOutcome? bailout,
  PlanOutcome? outcome,
  PlanSlateLabels? labels,
  UnitFormatter units = const UnitFormatter(AppSettings()),
}) {
  const engine = PlanEngine();
  const contingency = ContingencyService();
  const rangeService = RangeTableService();
  final computed = outcome ?? engine.compute(plan);
  return const PlanSlatePdfService().buildSlate(
    plan: plan,
    outcome: computed,
    deviations: deviations ?? contingency.deviations(plan),
    lostGas: contingency.lostGas(plan),
    rangeTable: rangeTable ?? rangeService.compute(plan),
    bailout: bailout ?? const BailoutSolver().solve(plan),
    units: units,
    labels: labels ?? _labels,
    deviationDepthDelta: plan.deviationDepthDelta ?? 5.0,
    deviationTimeMinutes: plan.deviationTimeMinutes ?? 5,
    gfLow: plan.gfLow ?? 50,
    gfHigh: plan.gfHigh ?? 85,
    profile: profile,
    schedule: computed.schedule,
    settings: settings,
    format: format,
  );
}

void main() {
  for (final format in PlanSlatePdfFormat.values) {
    test(
      'CCR $format prints the chosen switch hold and return depth',
      () async {
        final plan = _plan(mode: domain.PlanMode.ccr).copyWith(
          setpointSwitchAtBottom: true,
          setpointSwitchSegmentId: 'seg-2',
          setpointSwitchDepth: 5,
        );
        final labels = planSlateLabels(AppLocalizationsEn());
        final settings = planSlateSettings(
          plan,
          const PlanEngineConfig(),
          const UnitFormatter(AppSettings()),
          labels,
        );
        final bytes = await _build(
          plan,
          format: format,
          labels: labels,
          settings: settings,
        );
        final text = pdfVisibleText(bytes);
        for (final value in [
          'At bottom segment',
          '#2',
          '45m',
          'Ascent',
          '5m',
        ]) {
          expect(text, contains(value));
        }
      },
    );
  }
  // PdfFonts downloads Roboto on first use. The font host answers as
  // offline, so the PDF falls back to Helvetica, as it would on a device
  // without a network, and its text stays readable for the assertions.
  setUp(() {
    serveFakeHost('fonts.gstatic.com');
  });

  test(
    'critical reasons stay with their variant and time, including overflow',
    () async {
      final plan = _plan();
      final base = const PlanEngine().compute(plan).copyWith(issues: []);
      final variant = base.withIssues([
        for (final name in ['A', 'B', 'C', 'D', 'A'])
          PlanIssue(
            type: PlanIssueType.gasOut,
            severity: PlanIssueSeverity.critical,
            message: 'Empty cylinder $name',
          ),
        const PlanIssue(
          type: PlanIssueType.gasDensityHigh,
          severity: PlanIssueSeverity.warning,
          message: 'Advisory only',
        ),
      ]);
      final bytes = await _build(
        plan,
        deviations: [
          DeviationOutcome(key: 'longer', plan: plan, outcome: variant),
        ],
        rangeTable: RangeTable(
          depthDeltas: [0],
          timeDeltas: [-5, 0, 5],
          cells: [
            [
              null,
              RangeCell(depthDelta: 0, timeDelta: 0, outcome: base),
              RangeCell(depthDelta: 0, timeDelta: 5, outcome: variant),
            ],
          ],
        ),
      );
      final text = pdfVisibleText(bytes);
      for (final name in ['A', 'B', 'C', 'D']) {
        expect('Empty cylinder $name'.allMatches(text), hasLength(2));
        expect(text, contains('! Base (+5 min) · Empty cylinder $name'));
      }
      expect(text, isNot(contains('Advisory only')));
    },
  );

  test(
    'short OC plan fits one graphic page with settings and profile',
    () async {
      final plan = _plan().copyWith(
        tanks: [_airTank.copyWith(role: TankRole.backGas)],
        segments: [
          PlanSegment.travel(
            id: 'down',
            fromDepth: 0,
            targetDepth: 12,
            tankId: 'tank-1',
            gasMix: _air,
            order: 0,
            ratePerMinute: 18,
          ),
          PlanSegment.hold(
            id: 'level',
            depth: 12,
            durationMinutes: 20,
            tankId: 'tank-1',
            gasMix: _air,
            order: 1,
          ),
        ],
      );
      final labels = planSlateLabels(AppLocalizationsEn());
      const config = PlanEngineConfig();
      final outcome = const PlanEngine().compute(plan);
      final series = buildCanvasSeries(
        plan: plan,
        outcome: outcome,
        config: config,
      );
      final bytes = await _build(
        plan,
        format: PlanSlatePdfFormat.graphic,
        labels: labels,
        profile: [
          for (final p in series.profile)
            PlanSlateProfilePoint(p.timeSeconds, p.depth),
        ],
        settings: planSlateSettings(
          plan,
          config,
          const UnitFormatter(AppSettings()),
          labels,
        ),
      );
      expect(outcome.decoZoneEntryMeters, isNull);
      expect(
        pdfVisibleText(bytes).split('CONTINGENCIES').first,
        isNot(contains('Deco zone from')),
      );
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)),
        hasLength(1),
      );
    },
  );

  test(
    'dense settings stay ordered after the grid without losing a row',
    () async {
      final plan = _plan().copyWith(
        tanks: [_airTank.copyWith(role: TankRole.backGas)],
      );
      final settings = [
        for (var i = 1; i <= 42; i++)
          PlanSlateSetting(
            'Configured ascent rate for depth stage $i',
            '$i m / 6.0 m/min',
          ),
      ];
      final bytes = await _build(
        plan,
        rangeTable: RangeTable(
          depthDeltas: [0],
          timeDeltas: [0],
          cells: [
            [
              RangeCell(
                depthDelta: 0,
                timeDelta: 0,
                outcome: const PlanEngine().compute(plan),
              ),
            ],
          ],
        ),
        format: PlanSlatePdfFormat.graphic,
        profile: const [
          PlanSlateProfilePoint(0, 0),
          PlanSlateProfilePoint(1200, 45),
          PlanSlateProfilePoint(2400, 0),
        ],
        settings: settings,
      );
      final text = pdfVisibleText(bytes);
      expect(
        'Configured ascent rate'.allMatches(text),
        hasLength(settings.length),
      );
      expect(
        text.indexOf('PLANNER SETTINGS'),
        greaterThan(text.indexOf('RANGE TABLE')),
      );
      expect(text.indexOf('stage 42'), greaterThan(text.indexOf('stage 41')));
    },
  );

  test('OC slate renders a parseable PDF with all sections', () async {
    final bytes = await _build(_plan());
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('CCR slate (bailout section) renders without throwing', () async {
    final bytes = await _build(_plan(mode: domain.PlanMode.ccr));
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('graphic slate renders its UI-like treatment', () async {
    final bytes = await _build(
      _plan(mode: domain.PlanMode.ccr),
      profile: const [
        PlanSlateProfilePoint(0, 0),
        PlanSlateProfilePoint(1_200, 45),
        PlanSlateProfilePoint(2_400, 0),
      ],
      format: PlanSlatePdfFormat.graphic,
    );

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes, isNotEmpty);
  });

  test('graphic slate renders optional annotations and settings', () async {
    final plan = _plan().copyWith(
      annotations: const [
        PlanAnnotation(
          id: 'n-1',
          runtimeSeconds: 600,
          depthMeters: 45,
          tag: 'Junction',
          icon: PlanAnnotationIcon.junction,
          description: 'Jump left',
        ),
      ],
      salinityPpt: 34.5,
    );
    final withoutSettings = await _build(
      plan,
      format: PlanSlatePdfFormat.graphic,
    );
    final marked = pdfVisibleText(withoutSettings);
    expect(marked, contains('Junction: Jump left'));
    expect(marked, contains('Lost EAN50'));
    expect(marked, contains('Lost Air Deco zone from 33m'));
    expect(marked, contains('Lost EAN50 Deco zone from 33m'));
    expect(String.fromCharCodes(withoutSettings.take(5)), '%PDF-');
    final bytes = await _build(
      plan,
      format: PlanSlatePdfFormat.graphic,
      settings: const [PlanSlateSetting('Bottom RMV', '15 L/min')],
    );

    final text = pdfVisibleText(bytes);
    expect(text, contains('Junction: Jump left'));
    expect(
      text.indexOf('Bottom RMV'),
      greaterThan(text.indexOf('Junction: Jump left')),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test(
    'graphic bailout slate prints gas-gap and insufficiency states',
    () async {
      const point = BailoutPoint(
        runtimeSeconds: 1_355,
        depthMeters: 40,
        ttsSeconds: 845,
        litersRequired: 1_500,
        schedule: DecoSchedule(stops: [], ttsSeconds: 845),
      );
      BailoutOutcome scenario(bool gap) => BailoutOutcome(
        points: [point],
        worstCase: point,
        availableLiters: 1_000,
        worstCaseRows: const [
          PlanScheduleRow(
            kind: PlanScheduleRowKind.level,
            depthMeters: 39,
            durationSeconds: 1355,
            runtimeSeconds: 1355,
            gasFO2: 0.21,
            gasFHe: 0,
          ),
        ],
        ccrRows: [],
        bailoutTanks: const [_bailoutTank],
        bailoutTankUsages: const [
          PlanTankUsage(
            tankId: "tank-3",
            litersUsed: 987,
            percentUsed: 43,
            startPressure: 232,
            remainingPressure: 143,
          ),
        ],
        ceilingTrace: [],
        ocStops: [],
        gasGap: gap
            ? const BailoutGasGap(depthMeters: 40, deepestModMeters: 30)
            : null,
        worstCaseCnsEnd: 0,
      );
      for (final format in PlanSlatePdfFormat.values) {
        final valid = pdfVisibleText(
          await _build(
            _plan(mode: domain.PlanMode.ccr),
            bailout: scenario(false),
            format: format,
          ),
        );
        final gapBytes = await _build(
          _plan(mode: domain.PlanMode.ccr),
          bailout: scenario(true),
          format: format,
        );
        expect(String.fromCharCodes(gapBytes.take(5)), '%PDF-');
        expect(pdfVisibleText(gapBytes), contains('No gas: 40m, 30m'));
        expect(pdfVisibleText(gapBytes), isNot(contains('BAILOUT @')));

        final invalid = pdfVisibleText(gapBytes);
        for (final value in [
          '39m',
          '987 L',
          'Required 1500 L',
          'Usable 1000 L',
        ]) {
          expect(valid, contains(value));
          expect(invalid, isNot(contains(value)));
        }
        expect(invalid, contains('45m'));
      }
      final insufficientBytes = await _build(
        _plan(mode: domain.PlanMode.ccr),
        bailout: const BailoutOutcome(
          points: [point],
          worstCase: point,
          availableLiters: 1_000,
          worstCaseRows: [],
          ccrRows: [],
          bailoutTanks: [],
          bailoutTankUsages: [],
          ceilingTrace: [],
          ocStops: [],
          worstCaseCnsEnd: 0,
        ),
        format: PlanSlatePdfFormat.graphic,
      );
      expect(String.fromCharCodes(insufficientBytes.take(5)), '%PDF-');
      expect(
        pdfVisibleText(insufficientBytes),
        contains(_labels.bailoutInsufficient),
      );
    },
  );

  test(
    'three deviations without a grid or settings keep each schedule',
    () async {
      final bytes = await _build(
        _plan(mode: domain.PlanMode.ccr),
        rangeTable: const RangeTable(
          depthDeltas: [],
          timeDeltas: [],
          cells: [],
        ),
      );
      final text = pdfVisibleText(bytes);
      expect(text, isNot(contains(_labels.rangeTableTts.toUpperCase())));
      expect(text, contains('+5m +5 min'));
      expect(
        'Depth Duration RT Gas ppO2 END'.allMatches(text).length,
        greaterThanOrEqualTo(4),
      );
    },
  );

  test('printable bailout warnings carry the warning mark', () async {
    const point = BailoutPoint(
      runtimeSeconds: 1_355,
      depthMeters: 40,
      ttsSeconds: 845,
      litersRequired: 1_500,
      schedule: DecoSchedule(stops: [], ttsSeconds: 845),
    );
    BailoutOutcome short({BailoutGasGap? gap}) => BailoutOutcome(
      points: const [point],
      worstCase: point,
      availableLiters: 1_000,
      worstCaseRows: const [],
      ccrRows: const [],
      bailoutTanks: const [],
      bailoutTankUsages: const [],
      ceilingTrace: const [],
      ocStops: const [],
      gasGap: gap,
      worstCaseCnsEnd: 0,
    );
    const gap = BailoutGasGap(depthMeters: 40, deepestModMeters: 30);
    for (final (bailout, warning) in [
      (short(), _labels.bailoutInsufficient),
      (short(gap: gap), 'No gas: 40m, 30m'),
    ]) {
      final plan = _plan(mode: domain.PlanMode.ccr);
      final printable = pdfVisibleText(await _build(plan, bailout: bailout));
      expect(printable, contains('! $warning'));
      // Graphic prints them in red instead.
      final graphic = pdfVisibleText(
        await _build(
          plan,
          bailout: bailout,
          format: PlanSlatePdfFormat.graphic,
        ),
      );
      expect(graphic, contains(warning));
      expect(graphic, isNot(contains('! $warning')));
    }
  });

  test('a long note leaves every runtime and depth on one line', () async {
    final plan = _plan().copyWith(
      annotations: [
        PlanAnnotation(
          id: 'long',
          runtimeSeconds: 7_800,
          depthMeters: 45,
          tag: 'Junction',
          icon: PlanAnnotationIcon.junction,
          description: List.filled(120, 'silt').join(' '),
        ),
        const PlanAnnotation(
          id: 'short',
          runtimeSeconds: 600,
          depthMeters: 45,
          tag: 'Cairn',
          icon: PlanAnnotationIcon.junction,
          description: '',
        ),
      ],
    );
    for (final format in PlanSlatePdfFormat.values) {
      final bytes = await _build(plan, format: format);
      final lines = <double, List<String>>{};
      for (final (:text, :y) in pdfTextBaselines(bytes)) {
        (lines[(y * 10).round() / 10] ??= []).add(text);
      }
      // A cell broken across lines would put its words at other heights.
      final row = lines.values.singleWhere((line) => line.contains('Cairn'));
      expect(
        row,
        containsAllInOrder([
          ...formatPlanRuntime(600).split(' '),
          '45m',
          'Cairn',
        ]),
        reason: format.name,
      );
    }
  });

  test('printable settings-only slate renders without a range table', () async {
    final bytes = await _build(
      _plan(),
      rangeTable: const RangeTable(depthDeltas: [], timeDeltas: [], cells: []),
      settings: const [PlanSlateSetting('Last stop', '6 m')],
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('graphic settings-only slate renders without a range table', () async {
    final bytes = await _build(
      _plan(),
      rangeTable: const RangeTable(depthDeltas: [], timeDeltas: [], cells: []),
      settings: const [PlanSlateSetting('Last stop', '6 m')],
      format: PlanSlatePdfFormat.graphic,
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('printable and graphic slates render overhead team sections', () async {
    final printable = await _build(_overheadPlan(), labels: _overheadLabels);
    final graphic = await _build(
      _overheadPlan(),
      labels: _overheadLabels,
      format: PlanSlatePdfFormat.graphic,
    );
    expect(String.fromCharCodes(printable.take(5)), '%PDF-');
    expect(String.fromCharCodes(graphic.take(5)), '%PDF-');
  });

  test('localized PDF labels replace prime minute marks', () {
    final labels = planSlateLabels(AppLocalizationsEn());
    expect(labels.bailoutTts('14′'), contains("14'"));
    expect(planSlatePdfSafeMinuteMarks('TTS 14′'), "TTS 14'");
  });

  test('the oxygen role is ASCII-safe in the PDF', () {
    expect(planSlateTankRoleName(TankRole.oxygenSupply), 'O2 Supply');
  });

  test(
    'complete slate context renders profile and effective settings',
    () async {
      final plain = await _build(_plan(mode: domain.PlanMode.ccr));
      final complete = await _build(
        _plan(mode: domain.PlanMode.ccr),
        profile: const [
          PlanSlateProfilePoint(0, 0),
          PlanSlateProfilePoint(120, 40),
          PlanSlateProfilePoint(2_400, 6),
          PlanSlateProfilePoint(3_000, 0),
        ],
        settings: const [
          PlanSlateSetting('Bottom RMV', '15.0 L/min'),
          PlanSlateSetting('CCR setpoint low', '0.70 bar'),
          PlanSlateSetting('CCR setpoint high', '1.30 bar'),
        ],
      );

      expect(String.fromCharCodes(complete.take(5)), '%PDF-');
      expect(complete.length, greaterThan(plain.length));
    },
  );

  test('a plan with notes prints them on the slate (#3533)', () async {
    final plain = await _build(_plan());
    final noted = await _build(
      _plan().copyWith(
        annotations: const [
          PlanAnnotation(
            id: 'n-1',
            runtimeSeconds: 600,
            depthMeters: 45,
            tag: 'First T',
            icon: PlanAnnotationIcon.junction,
            description: 'Jump left, mark the line',
          ),
        ],
      ),
    );
    expect(String.fromCharCodes(noted.take(5)), '%PDF-');
    expect(noted.length, greaterThan(plain.length));
  });

  test('a bailout gas gap renders through the slate (#3961)', () async {
    final plan = _plan(
      mode: domain.PlanMode.ccr,
    ).copyWith(tanks: const [_airTank, _decoTank]);
    expect(const BailoutSolver().solve(plan)!.gasGap, isNotNull);

    final bytes = await _build(plan);

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  // The header used to hand-assemble an ISO date, ignoring the diver's
  // DateFormatPreference like the rest of the PDF exports did (#964). Asserted
  // on the header string rather than on the saved PDF because the slate embeds
  // a subset font, whose glyph-indexed text pdfVisibleText cannot read back.
  test('the header runtime matches the table below it', () {
    // 20 m for 28 min, no stops: the dive surfaces 20 s past a minute, which
    // a runtime rounded up would print a minute late. A deco plan would not
    // do: planned stops end on whole minutes of the dive (#5185).
    final plan = _plan().copyWith(
      mode: domain.PlanMode.oc,
      gfLow: 50,
      gfHigh: 85,
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 20,
          tankId: 'tank-1',
          gasMix: _air,
          order: 0,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 20,
          durationMinutes: 28,
          tankId: 'tank-1',
          gasMix: _air,
          order: 1,
        ),
      ],
      tanks: const [
        DiveTank(
          id: 'tank-1',
          volume: 11.1,
          startPressure: 207,
          gasMix: _air,
          role: TankRole.backGas,
        ),
        _decoTank,
      ],
    );
    final outcome = const PlanEngine().compute(plan);
    final table = scheduleLines(outcome.schedule).last.runtimeMinutes;
    expect(outcome.runtimeSeconds % 60, inExclusiveRange(0, 30));

    final line = planSlateHeader(
      plan,
      outcome,
      const UnitFormatter(AppSettings()),
      _labels,
      gfLow: 50,
      gfHigh: 85,
    );

    expect(line.metrics, contains(('RT', '$table min')));
    expect(line.metrics.map((entry) => entry.$1), contains('TTS'));
  });

  test('CCR role labels can show localized diluent and bailout together', () {
    final de = planSlateLabels(AppLocalizationsDe());
    final role = planSlateTankRoleName(TankRole.diluent, de, true);

    expect(role, contains('Diluent'));
    expect(role, contains('Bailout'));
    expect(
      planSlateTankRoleName(TankRole.diluent, null, true),
      'Diluent / Bailout',
    );
  });

  test(
    'localized slate settings follow the calculated mode and switch seconds',
    () {
      const units = UnitFormatter(AppSettings());
      for (final locale in AppLocalizations.supportedLocales) {
        final l = lookupAppLocalizations(locale);
        for (final mode in domain.PlanMode.values) {
          final oc = mode == domain.PlanMode.oc;
          final seconds = oc ? 20 : 30;
          final plan = _plan(
            mode: mode,
          ).copyWith(gasSwitchStopSeconds: seconds);
          final config = const PlanEngineConfig(
            hypercapniaEnabled: true,
            hypercapniaMinutes: 3,
            ccrAscentSetpointStages: [
              SetpointStage(depthMeters: 6, setpointBar: 1.5),
            ],
          ).resolvedFor(plan);
          final rows = planSlateSettings(
            plan,
            config,
            units,
            planSlateLabels(l),
          );
          final keys = rows.map((r) => r.label);
          String value(String key) =>
              rows.firstWhere((r) => r.label == key).value;
          expect(
            value(l.divePlanner_gasOptions_gasSwitchStopSeconds),
            '$seconds ${l.divePlanner_label_secondsUnit}',
          );
          expect(keys.contains(l.diveLab_sheet_buddyFactor), oc);
          expect(keys.contains(l.plannerCanvas_contingency_turnRule), oc);
          expect(keys, isNot(contains(l.divePlanner_gasOptions_bestMixEnd)));
          expect(keys, contains(l.settings_decompression_endLimit));
          expect(
            keys.contains(l.ccrAscentStages_title),
            mode == domain.PlanMode.ccr,
          );
          expect(keys.contains(l.divePlanner_gasOptions_hypercapniaAmv), !oc);
          if (!oc) {
            expect(
              value(l.divePlanner_gasOptions_hypercapniaAmv),
              units.formatRmv(config.sacBottom * config.hypercapniaFactor),
            );
            expect(
              value(
                '${l.plannerCanvas_rmvPhase_hypercapnia} - ${l.divePlanner_gasOptions_hypercapniaMinutes}',
              ),
              '3 ${l.divePlanner_label_minutesUnit}',
            );
          }
          expect(
            keys.contains(l.plannerCanvas_scr_injectionRate),
            mode == domain.PlanMode.scr,
          );
          expect(
            keys.contains(l.plannerCanvas_scr_vo2),
            mode == domain.PlanMode.scr,
          );
          expect(
            keys.contains(l.plannerCanvas_pscr_vo2),
            mode == domain.PlanMode.pscr,
          );
          expect(
            keys.contains(l.plannerCanvas_pscr_ratio),
            mode == domain.PlanMode.pscr,
          );
        }
      }
    },
  );

  test('loop flows retain editor precision and the raw pSCR ratio', () {
    const units = UnitFormatter(AppSettings(volumeUnit: VolumeUnit.cubicFeet));
    final l = AppLocalizationsEn();
    Map<String, String> values(domain.PlanMode mode) {
      final plan = _plan(
        mode: mode,
      ).copyWith(scrInjectionRate: 7.5, scrVo2: 1.3, pscrVo2: 0.72);
      final config = const PlanEngineConfig(pscrRatio: 125).resolvedFor(plan);
      return {
        for (final r in planSlateSettings(
          plan,
          config,
          units,
          planSlateLabels(l),
        ))
          r.label: r.value,
      };
    }

    final scr = values(domain.PlanMode.scr);
    final pscr = values(domain.PlanMode.pscr);
    expect(
      scr[l.plannerCanvas_scr_injectionRate],
      units.formatRmv(7.5, decimals: 3),
    );
    expect(scr[l.plannerCanvas_scr_vo2], units.formatRmv(1.3, decimals: 3));
    expect(pscr[l.plannerCanvas_pscr_vo2], units.formatRmv(0.72, decimals: 3));
    expect(pscr[l.plannerCanvas_pscr_ratio], '125');
  });

  test('both slates print the hypercapnia rate used for bailout', () async {
    final labels = planSlateLabels(AppLocalizationsEn());
    const units = UnitFormatter(AppSettings());
    final base = _plan(
      mode: domain.PlanMode.ccr,
    ).copyWith(sacStressed: 46.5, hypercapniaMinutes: 2);
    for (final (requested, expected) in [(40.0, '46.5'), (55.0, '55.0')]) {
      final plan = base.copyWith(hypercapniaAmv: requested);
      final settings = planSlateSettings(
        plan,
        const PlanEngineConfig().resolvedFor(plan),
        units,
        labels,
      );
      for (final format in PlanSlatePdfFormat.values) {
        final text = pdfVisibleText(
          await _build(
            plan,
            settings: settings,
            labels: labels,
            format: format,
          ),
        );
        expect(text, contains('Hypercapnia RMV $expected L/min'));
      }
    }
  });

  test(
    'CCR slate uses effective phases and normalized ascent switches in both formats',
    () async {
      const units = UnitFormatter(
        AppSettings(
          depthUnit: DepthUnit.feet,
          volumeUnit: VolumeUnit.cubicFeet,
        ),
      );
      final l = AppLocalizationsEn();
      final labels = planSlateLabels(l);
      const config = PlanEngineConfig(
        hypercapniaEnabled: true,
        ccrAscentSetpointStages: [
          SetpointStage(depthMeters: 9, setpointBar: 1.2),
        ],
      );
      final plan = _plan(mode: domain.PlanMode.ccr).copyWith(
        hypercapniaMinutes: 2,
        hypercapniaAmv: 55,
        gasSwitchStopSeconds: 20,
        ascentSetpointStages: const [
          SetpointStage(depthMeters: 6, setpointBar: 1.4),
          SetpointStage(depthMeters: 12, setpointBar: 1.3),
          SetpointStage(depthMeters: 6, setpointBar: 1.5),
        ],
      );
      List<PlanSlateSetting> settings(domain.DivePlan p) =>
          planSlateSettings(p, config.resolvedFor(p), units, labels);
      final rows = settings(plan);
      expect(
        rows
            .where((r) => r.label == l.ccrAscentStages_title)
            .map((r) => r.value),
        [
          '${units.formatDepth(12)} / 1.30 bar',
          '${units.formatDepth(6)} / 1.50 bar',
        ],
      );
      expect(
        rows
            .singleWhere(
              (r) => r.label == l.divePlanner_gasOptions_hypercapniaAmv,
            )
            .value,
        units.formatRmv(55),
      );
      final off = settings(
        plan.copyWith(
          hypercapniaExplicitlyOff: true,
          ascentSetpointStages: const [],
          setpointSwitchOff: true,
        ),
      );
      expect(
        off
            .singleWhere((r) => r.label == l.plannerCanvas_ccr_switchDepth)
            .value,
        l.divePlanner_label_off,
      );
      expect(off.map((r) => r.label), isNot(contains(l.ccrAscentStages_title)));
      expect(
        off.map((r) => r.label),
        isNot(contains(l.divePlanner_gasOptions_hypercapniaAmv)),
      );
      expect(
        settings(plan.copyWith(hypercapniaMinutes: 0)).map((r) => r.label),
        isNot(contains(l.divePlanner_gasOptions_hypercapniaAmv)),
      );
      for (final format in PlanSlatePdfFormat.values) {
        final text = pdfVisibleText(
          await _build(
            plan,
            settings: rows,
            labels: labels,
            units: units,
            format: format,
          ),
        );
        expect(text, contains('20 s'));
        expect(text, contains('Hypercapnia RMV'));
        expect(text, contains('1.50 bar'));
        expect(text, isNot(contains('Buddy factor')));
      }
    },
  );

  test('planner settings localize custom and effective values', () {
    final plan = _plan().copyWith(altitude: 100, clearTurnPressureRule: true);
    final rows = planSlateSettings(
      plan,
      const PlanEngineConfig(
        gasModel: GasModel.ideal,
        turnPressureRule: domain.TurnPressureRule.custom,
        turnPressureFraction: 0.25,
      ),
      const UnitFormatter(AppSettings()),
      planSlateLabels(AppLocalizationsEn()),
    );

    expect(rows.any((row) => row.value == 'Ideal gas'), isTrue);
    expect(rows.any((row) => row.value == 'Custom (25%)'), isTrue);
    expect(rows.any((row) => row.label.startsWith('Altitude')), isTrue);
  });

  test(
    'CCR trimix slate renders the resolved dual diluent/bailout role',
    () async {
      const trimix = GasMix(o2: 18, he: 45);
      final base = _plan(mode: domain.PlanMode.ccr);
      final plan = base.copyWith(
        segments: [
          for (final segment in base.segments) segment.copyWith(gasMix: trimix),
        ],
        tanks: [
          _airTank.copyWith(gasMix: trimix, diluentAlsoBailout: true),
          _bailoutTank.copyWith(role: TankRole.backGas),
        ],
      );
      const imperial = UnitFormatter(
        AppSettings(
          pressureUnit: PressureUnit.psi,
          volumeUnit: VolumeUnit.cubicFeet,
          depthUnit: DepthUnit.feet,
        ),
      );
      final labels = planSlateLabels(AppLocalizationsDe());
      expect(labels.tts(labels.minutes('30')), 'TTS 30 Min.');
      expect(labels.cylinders, 'Flaschen');
      const config = PlanEngineConfig();
      final outcome = const PlanEngine().compute(plan);
      final series = buildCanvasSeries(
        plan: plan,
        outcome: outcome,
        config: config,
      );
      final translated = await _build(
        plan,
        format: PlanSlatePdfFormat.graphic,
        labels: labels,
        units: imperial,
        settings: planSlateSettings(
          plan,
          config.resolvedFor(plan),
          imperial,
          labels,
        ),
        profile: [
          for (final p in series.profile)
            PlanSlateProfilePoint(p.timeSeconds, p.depth),
        ],
      );
      final text = pdfVisibleText(translated);
      for (final token in [
        'Flaschen /',
        'Druck',
        'Tx 18/45',
        'Dekozone ab 98ft',
        'Dekozone ab 78ft',
        "@ 28' · 148ft TTS 44 Min.",
        '77 cuft / 3002 psi',
        '147.6ft',
        'cuft',
        '! Reserve',
        labels.bailoutInsufficient,
      ]) {
        expect(text, contains(token));
      }
      expect(pdfPageCount(translated), 1);
      expect('ppO2 END'.allMatches(text), hasLength(5));
      expect('KONFIGURATION'.allMatches(text), hasLength(2));
      for (final format in PlanSlatePdfFormat.values) {
        final bytes = await _build(
          plan,
          labels: labels,
          format: format,
          outcome: outcome,
          settings: planSlateSettings(
            plan,
            config,
            const UnitFormatter(AppSettings()),
            labels,
          ),
          profile: [
            for (final p in series.profile)
              PlanSlateProfilePoint(p.timeSeconds, p.depth),
          ],
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        final pages = RegExp(
          r'/Type\s*/Page\b',
        ).allMatches(String.fromCharCodes(bytes)).length;
        expect(
          pages,
          inInclusiveRange(1, format == PlanSlatePdfFormat.printable ? 1 : 2),
          reason: format.name,
        );
      }
    },
  );

  test(
    'empty CCR gas-limit columns are omitted but missing-input notes remain',
    () {
      final empty = planSlateGasNotes(
        const PlanTankUsage(
          tankId: 'diluent',
          litersUsed: 100,
          percentUsed: 10,
        ),
      );
      expect(empty.problemSolving, isFalse);
      expect(empty.turn, isFalse);
      expect(empty.minGas, isFalse);

      final noted = planSlateGasNotes(
        const PlanTankUsage(
          tankId: 'back',
          litersUsed: 100,
          percentUsed: 10,
          turnPressureGap: PlanGasLimitGap.noStartPressure,
          minGasGap: PlanGasLimitGap.noVolume,
        ),
      );
      expect(noted.problemSolving, isFalse);
      expect(noted.turn, isTrue);
      expect(noted.minGas, isTrue);
    },
  );

  test("the bailout line's TTS matches its table", () {
    const worst = BailoutPoint(
      runtimeSeconds: 1355,
      depthMeters: 40,
      ttsSeconds: 845,
      litersRequired: 1500,
      schedule: DecoSchedule(stops: [], ttsSeconds: 845),
    );
    const bailout = BailoutOutcome(
      worstCaseCnsEnd: 0,
      points: [worst],
      worstCase: worst,
      availableLiters: 2000,
      worstCaseRows: [
        PlanScheduleRow(
          kind: PlanScheduleRowKind.level,
          depthMeters: 40,
          durationSeconds: 1355,
          runtimeSeconds: 1355,
          gasFO2: 0.21,
          gasFHe: 0,
        ),
        PlanScheduleRow(
          kind: PlanScheduleRowKind.ascent,
          depthMeters: 0,
          durationSeconds: 845,
          runtimeSeconds: 2200,
          gasFO2: 0.21,
          gasFHe: 0,
        ),
      ],
      ccrRows: [],
      bailoutTanks: [],
      bailoutTankUsages: [],
      ceilingTrace: [],
      ocStops: [],
    );

    final line = planSlateBailoutLine(
      bailout,
      const UnitFormatter(AppSettings()),
      _labels,
    );

    expect(line, 'TTS 14 min');
  });

  test('the bailout summary keeps deco zone and gas figures on one line', () {
    const worst = BailoutPoint(
      runtimeSeconds: 1355,
      depthMeters: 40,
      ttsSeconds: 845,
      litersRequired: 1500,
      schedule: DecoSchedule(stops: [], ttsSeconds: 845),
    );
    const bailout = BailoutOutcome(
      gradientFactors: (low: 90, high: 95),
      worstCaseCnsEnd: 0,
      points: [worst],
      worstCase: worst,
      availableLiters: 2000,
      usableLiters: 1800,
      worstCaseRows: [],
      ccrRows: [],
      bailoutTanks: [],
      bailoutTankUsages: [],
      ceilingTrace: [],
      decoZoneTrace: [
        (seconds: 1000, depthMeters: 40, zoneMeters: 0),
        (seconds: 1100, depthMeters: 21, zoneMeters: 22),
      ],
      ascentStartSeconds: 1000,
      ocStops: [],
    );

    final summary = planSlateBailoutGasSummary(
      bailout,
      const UnitFormatter(AppSettings()),
      _labels,
    );

    // Its own gradient factors, not the header's (#5924).
    expect(summary, startsWith('GF 90/95'));
    expect(summary, contains('Deco zone from'));
    expect(summary, contains('Required'));
    expect(summary, contains('Usable'));
    expect(
      summary.indexOf('Deco zone from'),
      lessThan(summary.indexOf('Required')),
    );
    expect(summary.indexOf('Required'), lessThan(summary.indexOf('Usable')));
  });

  test('the header dates the plan the way the diver reads it', () {
    const engine = PlanEngine();
    final plan = _plan();
    final line = planSlateHeader(
      plan,
      engine.compute(plan),
      const UnitFormatter(
        AppSettings(dateFormat: DateFormatPreference.ddmmyyyy),
      ),
      _labels,
      gfLow: plan.gfLow!,
      gfHigh: plan.gfHigh!,
    );

    expect(line.subtitle, startsWith('05/07/2026'));
    expect(line.subtitle, isNot(contains('2026-07-05')));
  });

  test('the header prints minutes and max in the app language (#2252)', () {
    const engine = PlanEngine();
    final plan = _plan();
    final line = planSlateHeader(
      plan,
      engine.compute(plan),
      const UnitFormatter(AppSettings()),
      PlanSlateLabels(
        runtimeTable: '',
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
        minutes: (value) => '$value Min.',
        maxPrefix: 'max.',
        noEligibleBailoutGas: (depth, deepestMod) => '',
      ),
      gfLow: plan.gfLow!,
      gfHigh: plan.gfHigh!,
    );

    expect(line.metrics.first.$1, 'max.');
    for (final entry in line.metrics.skip(1).take(2)) {
      expect(entry.$2, endsWith(' Min.'));
      expect(entry.$2, isNot(contains(' min')));
    }
  });

  group('runtime table cells', () {
    const units = UnitFormatter(AppSettings());
    List<String> cells({int airBreakSeconds = 0}) => planSlateRuntimeCells(
      scheduleLines([
        PlanScheduleRow(
          kind: PlanScheduleRowKind.stop,
          depthMeters: 6,
          durationSeconds: 1440,
          runtimeSeconds: 1440,
          gasFO2: 1,
          gasFHe: 0,
          ppO2: 1.6,
          endMeters: 6,
          airBreakSeconds: airBreakSeconds,
        ),
      ]).single,
      units,
    );

    test('a stop prints depth, minutes, runtime, gas, ppO2 and END', () {
      expect(cells(), ['6m', '24', '24', 'O2', '1.60', '6m']);
    });

    test('a stop with an air break prints the break minutes (#3928)', () {
      expect(cells(airBreakSeconds: 360)[1], '24 (+6)');
    });

    List<String> airCells({String Function(GasMix gas)? gasName}) {
      final line = scheduleLines([
        const PlanScheduleRow(
          kind: PlanScheduleRowKind.stop,
          depthMeters: 6,
          durationSeconds: 60,
          runtimeSeconds: 60,
          gasFO2: 0.21,
          gasFHe: 0,
        ),
      ]).single;
      return gasName == null
          ? planSlateRuntimeCells(line, units)
          : planSlateRuntimeCells(line, units, gasName: gasName);
    }

    test('air prints in the slate language (issue #5744)', () {
      final de = planSlateLabels(AppLocalizationsDe());
      expect(airCells(gasName: de.gasName)[3], 'Luft');
      expect(airCells()[3], 'Air');
    });
  });

  group('turn and min gas cells (#3603)', () {
    const units = UnitFormatter(AppSettings());

    test('a computed figure prints as a pressure', () {
      expect(planSlateGasLimitCell(120.4, null, units, _labels), '120 bar');
    });

    test('a missing turn rule is named instead of a bare dash', () {
      expect(
        planSlateGasLimitCell(null, PlanGasLimitGap.noTurnRule, units, _labels),
        'No rule',
      );
    });

    test('a missing start pressure is named instead of a bare dash', () {
      expect(
        planSlateGasLimitCell(
          null,
          PlanGasLimitGap.noStartPressure,
          units,
          _labels,
        ),
        'No start pressure',
      );
    });

    test('a missing cylinder size is named instead of a bare dash', () {
      expect(
        planSlateGasLimitCell(null, PlanGasLimitGap.noVolume, units, _labels),
        'No size',
      );
    });

    test('a cylinder the figure does not apply to keeps the dash', () {
      expect(planSlateGasLimitCell(null, null, units, _labels), '--');
    });
  });

  group('problem-solving cell (#4475)', () {
    test('the gas held back prints in the diver\'s volume unit', () {
      expect(
        planSlateProblemSolvingCell(240.4, const UnitFormatter(AppSettings())),
        '240 L',
      );
      expect(
        planSlateProblemSolvingCell(
          283.17,
          const UnitFormatter(AppSettings(volumeUnit: VolumeUnit.cubicFeet)),
        ),
        '10 cuft',
      );
    });

    test('a cylinder holding none keeps the dash', () {
      expect(
        planSlateProblemSolvingCell(0, const UnitFormatter(AppSettings())),
        '--',
      );
    });
  });

  test(
    'graphic cylinder rows cover pressure limits and over-budget usage',
    () async {
      final computed = const PlanEngine().compute(_plan());
      final customUsages = [
        const PlanTankUsage(
          tankId: 'no-start',
          litersUsed: 2_500,
          totalLiters: 2_000,
          startPressure: 200,
          remainingPressure: -50,
          percentUsed: 125,
          reserveViolation: true,
          turnPressureGap: PlanGasLimitGap.noStartPressure,
          minGasGap: PlanGasLimitGap.noStartPressure,
          problemSolvingLiters: 100,
          problemSolvingPressure: 10,
        ),
        const PlanTankUsage(
          tankId: 'no-rule',
          litersUsed: 10,
          percentUsed: 1,
          turnPressureGap: PlanGasLimitGap.noTurnRule,
          minGasGap: PlanGasLimitGap.noVolume,
        ),
        const PlanTankUsage(
          tankId: 'no-start-turn',
          litersUsed: 10,
          percentUsed: 1,
          turnPressureGap: PlanGasLimitGap.noStartPressure,
          minGasGap: PlanGasLimitGap.noVolume,
        ),
        const PlanTankUsage(
          tankId: 'min-no-start',
          litersUsed: 10,
          percentUsed: 1,
          turnPressureBar: 100,
          minGasGap: PlanGasLimitGap.noStartPressure,
        ),
        const PlanTankUsage(
          tankId: 'computed',
          litersUsed: 10,
          percentUsed: 1,
          turnPressureBar: 100,
          minGasBar: 80,
        ),
      ];
      for (final format in PlanSlatePdfFormat.values) {
        final bytes = await _build(
          _plan(),
          outcome: computed.copyWith(tankUsages: customUsages),
          format: format,
        );
        final text = pdfVisibleText(bytes);
        // The engine caps consumed pressure at the available start pressure.
        // Keep the full demand and negative remaining figures next to it.
        expect(text, contains('2000 L / 200 bar 2500 L / 200 bar'));
        expect(text, contains('-500 L / -50 bar'));
        expect(text, contains('! Reserve'));
        expect(text, contains('problem solving: 100 L / 10 bar'));
        expect(text, contains(_labels.gasLimitsNoStartPressure));
        expect(text, contains(_labels.noVolume));
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        if (format == PlanSlatePdfFormat.printable) {
          expect(text, contains('-500 L / -50 bar 125%'));
          expect(text, contains('10 L / -- -- / -- --'));
        }
      }
    },
  );

  test('zero deltas only suppress identical scenarios and solver results', () {
    final plan = _plan();
    final base = const PlanEngine().compute(plan);
    DeviationOutcome variant(String key, PlanOutcome outcome) =>
        DeviationOutcome(key: key, plan: plan, outcome: outcome);
    final marked = plan.copyWith(notes: 'Survey');
    final annotated = plan.copyWith(
      annotations: const [
        PlanAnnotation(
          id: 'a',
          runtimeSeconds: 60,
          depthMeters: 10,
          tag: 'Entry',
          icon: PlanAnnotationIcon.junction,
        ),
      ],
    );
    for (final displayed in [marked, annotated]) {
      expect(
        slateDeviations(
          displayed,
          base,
          [
            variant('deeper', base),
            variant('longer', base),
            variant('both', base),
          ],
          0,
          0,
        ),
        isEmpty,
      );
      final distinct = DeviationOutcome(
        key: 'deeper',
        plan: displayed.copyWith(salinityPpt: 37),
        outcome: base,
      );
      expect(slateDeviations(plan, base, [distinct], 0, 0), [distinct]);
    }
    final same = variant('deeper', base);
    final invalid = variant(
      'deeper',
      base.copyWith(
        issues: const [
          PlanIssue(
            type: PlanIssueType.gasOut,
            severity: PlanIssueSeverity.critical,
            message: 'empty',
          ),
        ],
      ),
    );
    final differentGas = variant('both', base.copyWith(tankUsages: []));
    final longer = variant('longer', base);
    expect(
      slateDeviations(plan, base, [same, invalid, longer, differentGas], 0, 5),
      [invalid, longer, differentGas],
    );
    expect(
      slateDeviations(plan, base, [same, longer, variant('both', base)], 3, 5),
      hasLength(3),
    );
    expect(
      slateDeviations(plan, base, [same, longer, variant('both', base)], 3, 0),
      [same],
    );
  });
  test(
    'imperial dual-use diluent keeps two independent readings in one row',
    () async {
      const units = UnitFormatter(
        AppSettings(
          pressureUnit: PressureUnit.psi,
          volumeUnit: VolumeUnit.cubicFeet,
          depthUnit: DepthUnit.feet,
        ),
      );
      final plan = _plan(mode: domain.PlanMode.ccr).copyWith(
        tanks: [
          _airTank.copyWith(name: 'Shared', diluentAlsoBailout: true),
          _bailoutTank,
        ],
      );
      final o = const PlanEngine().compute(plan);
      final b = const BailoutSolver().solve(plan)!;
      final nominal = o.tankUsages.singleWhere((u) => u.tankId == _airTank.id);
      final other = b.bailoutTankUsages.singleWhere(
        (u) => u.tankId == _airTank.id,
      );
      expect(other.litersUsed, isNot(nominal.litersUsed));
      for (final format in PlanSlatePdfFormat.values) {
        final bytes = await _build(
          plan,
          units: units,
          bailout: b,
          format: format,
        );
        final text = pdfVisibleText(bytes);
        expect('Shared'.allMatches(text), hasLength(1));
        for (final (name, u) in [('Plan A', nominal), ('Bailout', other)]) {
          expect(
            text,
            contains(
              '$name ${units.formatVolume(u.litersUsed)} / ${units.formatPressure(u.usedPressure)}',
            ),
          );
          if (format == PlanSlatePdfFormat.printable) {
            final percentage =
                (100 * (1 - u.remainingPressure! / u.startPressure!)).round();
            expect(
              text,
              contains(
                '${units.formatPressure(u.remainingPressure)} $percentage%',
              ),
            );
          }
          expect(
            text,
            contains(
              '$name ${units.formatVolume(u.remainingLiters)} / ${units.formatPressure(u.remainingPressure)}',
            ),
          );
        }
      }
    },
  );

  test(
    'long CCR ascent repeats bailout headings and keeps the final row',
    () async {
      final base = _plan(mode: domain.PlanMode.ccr);
      final plan = base.copyWith(
        segments: [
          for (final i in List.generate(20, (i) => i))
            PlanSegment(
              id: 'leg-$i',
              targetDepth: i.isEven ? 33 : 36,
              durationSeconds: 120,
              tankId: 'tank-1',
              gasMix: _air,
              order: i,
            ),
        ],
      );
      final b = const BailoutSolver().solve(plan)!;
      final lines = scheduleLines(b.worstCaseRows);
      expect(lines.length, greaterThan(16));
      final bytes = await _build(
        plan,
        bailout: b,
        format: PlanSlatePdfFormat.graphic,
      );
      final text = pdfVisibleText(bytes);
      expect(pdfPageCount(bytes), greaterThan(1));
      expect(text, contains(_labels.bailoutSchedule.toUpperCase()));
      expect(text, contains("Bailout TTS 29'"));
      expect(
        text,
        contains(
          "0m ${lines.last.durationLabel()} ${lines.last.runtimeMinutes} EAN50 0.65 0m",
        ),
      );
      expect(
        'SLATE TEST'.allMatches(text.toUpperCase()),
        hasLength(pdfPageCount(bytes)),
      );
    },
  );
}
