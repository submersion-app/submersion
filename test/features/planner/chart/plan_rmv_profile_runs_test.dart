import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';

const _diluent = GasMix(o2: 18, he: 45);

domain.DivePlan _plan() => domain.DivePlan(
  id: 'plan-5646',
  name: 'RMV bands',
  mode: domain.PlanMode.ccr,
  gfLow: 50,
  gfHigh: 80,
  sacStressed: 30,
  sacDeco: 15,
  problemSolvingMinutes: 1,
  hypercapniaAmv: 60,
  hypercapniaMinutes: 4,
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 3,
      startPressure: 200,
      gasMix: _diluent,
      role: TankRole.diluent,
    ),
    DiveTank(
      id: 'bo',
      volume: 11.1,
      startPressure: 207,
      gasMix: GasMix(o2: 18, he: 35),
      role: TankRole.bailout,
    ),
    DiveTank(
      id: 'o2',
      volume: 7,
      startPressure: 200,
      gasMix: GasMix(o2: 100),
      role: TankRole.bailout,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 60,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 60,
      durationMinutes: 25,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 12, 12),
  updatedAt: DateTime(2026, 12, 12),
);

void main() {
  group('bailout chart RMV bands (#5646)', () {
    final outcome = const BailoutSolver().solve(_plan())!;
    final worst = outcome.worstCase;
    final bands = buildBailoutCanvasSeries(outcome).rmvBands;

    test('run from the loop failure to the surface without gaps', () {
      expect(bands.first.startSeconds, worst.runtimeSeconds.toDouble());
      expect(
        bands.last.endSeconds,
        (worst.runtimeSeconds + worst.ttsSeconds).toDouble(),
      );
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].startSeconds, bands[i - 1].endSeconds);
      }
    });

    test('show every phase of the plan in order', () {
      expect(
        [for (final band in bands) band.kind],
        [
          BailoutRmvPhaseKind.problemSolving,
          BailoutRmvPhaseKind.hypercapnia,
          BailoutRmvPhaseKind.stressed,
          BailoutRmvPhaseKind.deco,
        ],
      );
      expect(bands.first.amv, 60);
      expect(bands.last.amv, 15);
    });

    test(
      'rmvBandAt finds the phase at a time, and none before the failure',
      () {
        expect(
          rmvBandAt(bands, worst.runtimeSeconds + 30.0)?.kind,
          BailoutRmvPhaseKind.problemSolving,
        );
        expect(rmvBandAt(bands, worst.runtimeSeconds - 1.0), isNull);
        expect(
          rmvBandAt(bands, bands.last.endSeconds)?.kind,
          BailoutRmvPhaseKind.deco,
        );
      },
    );

    test('the plan series carries none', () {
      expect(buildBailoutCanvasSeries(outcome).rmvBands, isNotEmpty);
      expect(
        const PlanCanvasSeries(
          profile: [],
          ceiling: [],
          gasSwitches: [],
          stopLabels: [],
          maxTimeSeconds: 0,
          maxDepth: 0,
        ).rmvBands,
        isEmpty,
      );
    });

    test('the bailout profile line is coloured from the failure on', () {
      final series = buildBailoutCanvasSeries(outcome);
      final runs = rmvProfileRuns(series.profile, series.rmvBands);
      expect(
        [for (final run in runs) run.kind],
        [for (final band in bands) band.kind],
      );
      expect(runs.first.points.first.timeSeconds, bands.first.startSeconds);
      expect(runs.last.points.last.timeSeconds, bands.last.endSeconds);
      // The ascent ends on the surface, and nothing before the failure is
      // coloured.
      expect(runs.last.points.last.depth, 0);
      for (final run in runs) {
        for (final point in run.points) {
          expect(
            point.timeSeconds,
            greaterThanOrEqualTo(worst.runtimeSeconds.toDouble()),
          );
        }
      }
    });
  });

  group('rmvProfileRuns (#5965)', () {
    const profile = [
      CanvasPoint(0, 0),
      CanvasPoint(100, 40),
      CanvasPoint(300, 40),
      CanvasPoint(500, 0),
    ];
    const hold = CanvasRmvBand(
      startSeconds: 200,
      endSeconds: 250,
      kind: BailoutRmvPhaseKind.problemSolving,
      amv: 30,
    );
    const ascent = CanvasRmvBand(
      startSeconds: 250,
      endSeconds: 400,
      kind: BailoutRmvPhaseKind.stressed,
      amv: 30,
    );

    test('cuts each stretch where its phase starts and ends', () {
      final runs = rmvProfileRuns(profile, const [hold, ascent]);
      expect(runs, hasLength(2));
      final first = runs.first.points;
      expect(first.first.timeSeconds, 200);
      expect(first.first.depth, 40);
      expect(first.last.timeSeconds, 250);
      // The second stretch takes the profile corner at 300 s along, and ends
      // half-way up the ascent between 300 s and 500 s.
      final second = runs.last.points;
      expect([for (final p in second) p.timeSeconds], [250, 300, 400]);
      expect(second.last.depth, closeTo(20, 1e-9));
    });

    test('neighbouring stretches meet at the same point', () {
      final runs = rmvProfileRuns(profile, const [hold, ascent]);
      expect(
        runs.first.points.last.timeSeconds,
        runs.last.points.first.timeSeconds,
      );
      expect(runs.first.points.last.depth, runs.last.points.first.depth);
    });

    test('a phase with no duration, or none at all, colours nothing', () {
      expect(rmvProfileRuns(profile, const []), isEmpty);
      expect(
        rmvProfileRuns(profile, const [
          CanvasRmvBand(
            startSeconds: 250,
            endSeconds: 250,
            kind: BailoutRmvPhaseKind.hypercapnia,
            amv: 60,
          ),
        ]),
        isEmpty,
      );
    });

    test('a stretch past the profile is cut to it', () {
      final runs = rmvProfileRuns(profile, const [
        CanvasRmvBand(
          startSeconds: 450,
          endSeconds: 900,
          kind: BailoutRmvPhaseKind.deco,
          amv: 15,
        ),
      ]);
      expect(runs.single.points.first.timeSeconds, 450);
      expect(runs.single.points.last.timeSeconds, 500);
      expect(
        rmvProfileRuns(const [CanvasPoint(0, 0)], const [ascent]),
        isEmpty,
      );
    });
  });

  group('phase colours (#5965)', () {
    test('the four phases read apart in light and dark themes', () {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        final palette = PlanChartPalette.of(theme);
        final colors = {
          for (final kind in BailoutRmvPhaseKind.values) palette.rmvColor(kind),
        };
        expect(colors, hasLength(4));
      }
    });

    test('each phase line reaches 3:1 against the chart backdrop', () {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        final palette = PlanChartPalette.of(theme);
        for (final kind in BailoutRmvPhaseKind.values) {
          expect(
            contrastRatio(palette.rmvColor(kind), palette.backdrop),
            greaterThanOrEqualTo(3),
            reason: '$kind on ${theme.brightness}',
          );
        }
      }
    });

    // The phase line also runs over the profile fill, whose gradient is at
    // its densest at the foot of the plot, where a deep phase starts.
    test('each phase line reaches 3:1 against the deepest profile fill in '
        'every theme preset', () {
      for (final preset in AppThemeRegistry.presets) {
        for (final brightness in Brightness.values) {
          final palette = PlanChartPalette.of(
            AppThemeRegistry.resolveTheme(preset, brightness),
          );
          final deepFill = Color.alphaBlend(
            palette.profileFillBottom,
            palette.backdrop,
          );
          for (final kind in BailoutRmvPhaseKind.values) {
            final color = palette.rmvColor(kind);
            final where = '$kind in ${preset.id} $brightness';
            expect(
              contrastRatio(color, palette.backdrop),
              greaterThanOrEqualTo(3),
              reason: '$where on the backdrop',
            );
            expect(
              contrastRatio(color, deepFill),
              greaterThanOrEqualTo(3),
              reason: '$where on the deepest fill',
            );
          }
        }
      }
    });
  });
}
