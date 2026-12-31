import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/chart/plan_rmv_legend.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

PlanCanvasSeries _series(List<CanvasRmvBand> bands) => PlanCanvasSeries(
  profile: const [
    CanvasPoint(0, 0),
    CanvasPoint(600, 30),
    CanvasPoint(1200, 0),
  ],
  ceiling: const [],
  gasSwitches: const [],
  stopLabels: const [],
  maxTimeSeconds: 1200,
  maxDepth: 30,
  rmvBands: bands,
);

const _bands = [
  CanvasRmvBand(
    startSeconds: 600,
    endSeconds: 660,
    kind: BailoutRmvPhaseKind.problemSolving,
    amv: 60,
  ),
  CanvasRmvBand(
    startSeconds: 660,
    endSeconds: 840,
    kind: BailoutRmvPhaseKind.hypercapnia,
    amv: 60,
  ),
  CanvasRmvBand(
    startSeconds: 840,
    endSeconds: 960,
    kind: BailoutRmvPhaseKind.stressed,
    amv: 30,
  ),
  CanvasRmvBand(
    startSeconds: 960,
    endSeconds: 1200,
    kind: BailoutRmvPhaseKind.deco,
    amv: 15,
  ),
];

void main() {
  Future<void> mount(
    WidgetTester tester,
    PlanCanvasSeries series, {
    AppSettings settings = const AppSettings(),
    double width = 800,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          planCanvasSeriesProvider.overrideWith((ref) => series),
          unitFormatterProvider.overrideWith((ref) => UnitFormatter(settings)),
        ],
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: const PlanRmvLegend()),
        ),
      ),
    );
  }

  testWidgets('names each bailout phase with its rate, in order', (
    tester,
  ) async {
    await mount(tester, _series(_bands));
    final texts = [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(PlanRmvLegend),
          matching: find.byType(Text),
        ),
      ))
        text.data,
    ];
    expect(texts, [
      'Problem solving 60.0 L/min',
      'Hypercapnia 60.0 L/min',
      'Stressed 30.0 L/min',
      'Deco 15.0 L/min',
    ]);
  });

  testWidgets('gives each entry the colour its stretch of line has', (
    tester,
  ) async {
    await mount(tester, _series(_bands));
    final palette = PlanChartPalette.of(
      Theme.of(tester.element(find.byType(PlanRmvLegend))),
    );
    final dots = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(PlanRmvLegend),
            matching: find.byKey(const Key('planRmvLegendDot')),
          ),
        )
        .map((box) => (box.decoration as BoxDecoration).color)
        .toList();
    expect(dots, [for (final band in _bands) palette.rmvColor(band.kind)]);
  });

  testWidgets('a phase whose rate changes is listed once per rate', (
    tester,
  ) async {
    await mount(
      tester,
      _series(const [
        CanvasRmvBand(
          startSeconds: 600,
          endSeconds: 840,
          kind: BailoutRmvPhaseKind.problemSolving,
          amv: 60,
        ),
        CanvasRmvBand(
          startSeconds: 840,
          endSeconds: 900,
          kind: BailoutRmvPhaseKind.problemSolving,
          amv: 30,
        ),
        CanvasRmvBand(
          startSeconds: 900,
          endSeconds: 1200,
          kind: BailoutRmvPhaseKind.stressed,
          amv: 30,
        ),
      ]),
    );
    expect(find.text('Problem solving 60.0 L/min'), findsOneWidget);
    expect(find.text('Problem solving 30.0 L/min'), findsOneWidget);
    expect(find.text('Stressed 30.0 L/min'), findsOneWidget);
  });

  testWidgets('leaves out a phase with no duration', (tester) async {
    await mount(
      tester,
      _series(const [
        CanvasRmvBand(
          startSeconds: 600,
          endSeconds: 600,
          kind: BailoutRmvPhaseKind.hypercapnia,
          amv: 60,
        ),
        CanvasRmvBand(
          startSeconds: 600,
          endSeconds: 1200,
          kind: BailoutRmvPhaseKind.stressed,
          amv: 30,
        ),
      ]),
    );
    expect(find.textContaining('Hypercapnia'), findsNothing);
    expect(find.text('Stressed 30.0 L/min'), findsOneWidget);
  });

  testWidgets('follows the diver\'s volume unit', (tester) async {
    await mount(
      tester,
      _series(_bands),
      settings: const AppSettings(volumeUnit: VolumeUnit.cubicFeet),
    );
    expect(find.textContaining('L/min'), findsNothing);
    expect(find.textContaining('cuft/min'), findsNWidgets(4));
  });

  testWidgets('shows nothing outside the Bailout view', (tester) async {
    await mount(tester, _series(const []));
    expect(find.byType(Text), findsNothing);
    expect(tester.getSize(find.byType(PlanRmvLegend)).height, 0);
  });

  testWidgets('wraps on a narrow phone instead of overflowing', (tester) async {
    await mount(tester, _series(_bands), width: 240);
    expect(tester.takeException(), isNull);
    expect(find.text('Deco 15.0 L/min'), findsOneWidget);
  });
}
