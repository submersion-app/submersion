import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

import '../../../../helpers/test_app.dart';

/// The behind view (issue #5028): the diver from the fins, leaning with
/// roll; drag a piece across to change its side.
void main() {
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(weightUnit: WeightUnit.pounds));

  TrimScene sceneAt(int? t) => TrimScene(
    elements: const [
      TrimElement(
        id: 'left',
        label: 'Left pocket',
        kind: TrimElementKind.lead,
        sinkKg: 3,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.left,
      ),
      TrimElement(
        id: 'right',
        label: 'Right pocket',
        kind: TrimElementKind.lead,
        sinkKg: 1,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.right,
      ),
    ],
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: t ?? 0,
    suitLiftKg: 5,
  );

  late TrimTryoutController controller;

  Future<void> pump(WidgetTester tester, {UnitFormatter units = metric}) async {
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 0);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Center(
          child: SizedBox(
            width: 260,
            child: TrimBehindView(controller: controller, units: units),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrimBehindPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is TrimBehindPainter,
                ),
              )
              .painter!
          as TrimBehindPainter;

  Offset onScreen(WidgetTester tester, String id) {
    final g = painter(tester).geometry;
    final mark = g.marks.firstWhere((m) => m.elementId == id);
    return tester.getTopLeft(find.byKey(TrimBehindView.canvasKey)) +
        g.toScreen(mark.centre);
  }

  Offset sideOfCanvas(WidgetTester tester, {required bool right}) {
    final rect = tester.getRect(find.byKey(TrimBehindView.canvasKey));
    return Offset(right ? rect.right - 6 : rect.left + 6, rect.center.dy);
  }

  TrimLateral sideOf(String id) =>
      controller.scene.elements.singleWhere((e) => e.id == id).lateral;

  testWidgets('says what each side carries, in the diver units', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Left ${metric.formatWeight(3)}'), findsOneWidget);
    expect(find.text('Right ${metric.formatWeight(1)}'), findsOneWidget);
    await pump(tester, units: imperial);
    expect(find.textContaining('lb'), findsNWidgets(2));
  });

  testWidgets('leans toward the heavy side', (tester) async {
    await pump(tester);
    expect(painter(tester).geometry.tiltDeg, lessThan(0));
  });

  testWidgets('dragging a piece across moves it to the other side', (
    tester,
  ) async {
    await pump(tester);
    final from = onScreen(tester, 'left');
    await tester.dragFrom(from, sideOfCanvas(tester, right: true) - from);
    await tester.pumpAndSettle();
    expect(sideOf('left'), TrimLateral.right);
    expect(painter(tester).geometry.tiltDeg, greaterThan(0));
  });

  testWidgets('dropping a piece on the spine carries it on both sides', (
    tester,
  ) async {
    await pump(tester);
    final from = onScreen(tester, 'left');
    final spine = tester.getCenter(find.byKey(TrimBehindView.canvasKey));
    await tester.dragFrom(from, Offset(spine.dx, from.dy) - from);
    await tester.pumpAndSettle();
    expect(sideOf('left'), TrimLateral.centre);
  });

  testWidgets('tapping a piece changes its side', (tester) async {
    await pump(tester);
    await tester.tapAt(onScreen(tester, 'right'));
    await tester.pumpAndSettle();
    expect(sideOf('right'), TrimLateral.centre);
  });

  testWidgets('reads out both sides to a screen reader', (tester) async {
    await pump(tester);
    expect(
      find.bySemanticsLabel(
        RegExp(
          'Seen from behind: ${RegExp.escape(metric.formatWeight(3))} on '
          'the left, ${RegExp.escape(metric.formatWeight(1))} on the right',
        ),
      ),
      findsOneWidget,
    );
  });
}
