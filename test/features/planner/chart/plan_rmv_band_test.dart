import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/chart/plan_rmv_band_painter.dart';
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

    test('the painter colours each phase from the palette', () {
      final palette = PlanChartPalette.of(ThemeData.dark());
      final painter = PlanRmvBandPainter(
        geometry: PlanChartGeometry(
          size: const Size(800, 400),
          maxTimeSeconds: bands.last.endSeconds,
          maxDepthMeters: 60,
          depthUnitScale: 1,
        ),
        palette: palette,
        bands: bands,
      );
      expect(
        painter.colorOf(BailoutRmvPhaseKind.hypercapnia),
        palette.rmvHypercapnia,
      );
      expect(painter.colorOf(BailoutRmvPhaseKind.deco), palette.rmvDeco);
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), const Size(800, 400));
      expect(recorder.endRecording(), isNotNull);
    });

    test('the four phases read apart in light and dark themes', () {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        final palette = PlanChartPalette.of(theme);
        final colors = {
          palette.rmvProblemSolving,
          palette.rmvHypercapnia,
          palette.rmvStressed,
          palette.rmvDeco,
        };
        expect(colors, hasLength(4));
      }
    });

    test(
      'the band never reaches up past the deepest point on a short chart',
      () {
        final geometry = PlanChartGeometry(
          size: const Size(800, 80),
          maxTimeSeconds: bands.last.endSeconds,
          maxDepthMeters: 60,
          depthUnitScale: 1,
        );
        final plot = geometry.plotRect;
        final headroom = plot.bottom - geometry.yFor(60);
        expect(headroom, lessThan(PlanRmvBandPainter.height));
        expect(PlanRmvBandPainter.heightIn(geometry), lessThan(headroom));
        // The painter clamps to the headroom; the deepest point stays clear.
        final recorder = ui.PictureRecorder();
        PlanRmvBandPainter(
          geometry: geometry,
          palette: PlanChartPalette.of(ThemeData.dark()),
          bands: bands,
        ).paint(Canvas(recorder), geometry.size);
        expect(recorder.endRecording(), isNotNull);
      },
    );

    test(
      'no headroom at all leaves the band out instead of over the profile',
      () {
        final geometry = PlanChartGeometry(
          size: const Size(800, 40),
          maxTimeSeconds: bands.last.endSeconds,
          maxDepthMeters: 60,
          depthUnitScale: 1,
        );
        expect(PlanRmvBandPainter.heightIn(geometry), 0);
      },
    );

    test('a normal chart gets the full band height', () {
      final geometry = PlanChartGeometry(
        size: const Size(800, 600),
        maxTimeSeconds: bands.last.endSeconds,
        maxDepthMeters: 60,
        depthUnitScale: 1,
      );
      expect(PlanRmvBandPainter.heightIn(geometry), PlanRmvBandPainter.height);
    });
  });
}
