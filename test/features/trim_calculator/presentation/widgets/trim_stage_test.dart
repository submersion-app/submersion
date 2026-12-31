import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_artwork.gen.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_paths.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_space.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_stage.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';

import '../../../../helpers/test_app.dart';

/// The stage (issue #5249): the two divers side by side, each with its own
/// gauge, the sliders under them, and picking a piece by tapping it.
void main() {
  const metric = UnitFormatter(AppSettings());
  final body = TrimBody(heightCm: 175, bodyMassKg: 80);

  TrimElement piece(
    String id,
    double kg,
    TrimSpot spot, {
    TrimLateral lateral = TrimLateral.centre,
    TrimElementKind kind = TrimElementKind.lead,
  }) => TrimElement(
    id: id,
    label: id,
    kind: kind,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
  );

  final rig = [
    piece('hip', 3, TrimSpot.hipPockets, lateral: TrimLateral.left),
    piece('trim', 2, TrimSpot.trimPockets),
    piece('tank', -1.4, TrimSpot.backTank, kind: TrimElementKind.tank),
  ];
  const moments = [
    TrimMoment(timestamp: 0, depthM: 0),
    TrimMoment(timestamp: 60, depthM: 5),
    TrimMoment(timestamp: 120, depthM: 18),
  ];

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester, {
    double width = 842,
    bool stacked = false,
    List<TrimElement>? elements,
  }) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(
      sceneAt: (t) => TrimScene(
        elements: elements ?? rig,
        modelNetKg: -1,
        liftSpot: TrimSpot.wing,
        body: body,
        timestamp: t ?? 60,
        suitLiftKg: 5,
      ),
      openingTimestamp: 60,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => TrimStage(
              controller: controller,
              moments: moments,
              units: metric,
              stacked: stacked,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder paintOf<T extends CustomPainter>() =>
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is T);
  TrimFigurePainter side(WidgetTester tester) =>
      tester.widget<CustomPaint>(paintOf<TrimFigurePainter>()).painter!
          as TrimFigurePainter;
  TrimBehindPainter rear(WidgetTester tester) =>
      tester.widget<CustomPaint>(paintOf<TrimBehindPainter>()).painter!
          as TrimBehindPainter;
  double sideDiverHeight(WidgetTester tester) =>
      side(tester).geometry.scale * TrimFigureGeometry.viewport.height;
  Offset chipCentre(WidgetTester tester, String id) =>
      tester.getTopLeft(paintOf<TrimFigurePainter>()) +
      side(tester).chips.singleWhere((c) => c.elementId == id).rect.center;
  Offset markCentre(WidgetTester tester, String id) {
    final g = rear(tester).geometry;
    return tester.getTopLeft(paintOf<TrimBehindPainter>()) +
        g.toScreen(g.marks.firstWhere((m) => m.elementId == id).centre);
  }

  TrimLateral sideOf(String id) =>
      controller.leadRows.singleWhere((r) => r.id == id).lateral;
  TrimSpot spotOf(String id) =>
      controller.leadRows.singleWhere((r) => r.id == id).spot;
  double top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

  testWidgets('the side tile is three parts wide to the rear tile two', (
    tester,
  ) async {
    await pump(tester);
    final s = tester.getSize(find.byKey(TrimStage.sideTileKey)).width;
    final r = tester.getSize(find.byKey(TrimStage.rearTileKey)).width;
    expect(s / r, closeTo(1.5, 0.01));
    expect(
      tester.getTopLeft(find.byKey(TrimStage.rearTileKey)).dx,
      greaterThan(tester.getTopRight(find.byKey(TrimStage.sideTileKey)).dx - 1),
    );
  });

  testWidgets('at a stage 842 wide the side diver is at least 240 tall and '
      'the rear tile at least 300 wide', (tester) async {
    await pump(tester, width: 842);
    expect(sideDiverHeight(tester), greaterThanOrEqualTo(240));
    expect(
      tester.getSize(find.byKey(TrimStage.rearTileKey)).width,
      greaterThanOrEqualTo(300),
    );
  });

  testWidgets('at a stage 1292 wide the side diver is at least 375 tall and '
      'the rear tile at least 480 wide', (tester) async {
    await pump(tester, width: 1292);
    expect(sideDiverHeight(tester), greaterThanOrEqualTo(375));
    expect(
      tester.getSize(find.byKey(TrimStage.rearTileKey)).width,
      greaterThanOrEqualTo(480),
    );
  });

  testWidgets('a tile is no taller than its diver needs', (tester) async {
    await pump(tester, width: 1292);
    final tile = tester.getSize(find.byKey(TrimStage.sideTileKey)).height;
    final figure = tester.getSize(paintOf<TrimFigurePainter>()).height;
    // The caption above and the gauge below, and no more.
    expect(tile - figure, lessThan(120));
  });

  testWidgets('each diver has its gauge under it, and the two gauges are '
      'level', (tester) async {
    // The side diver, with its chips, stands taller than the rear one.
    await pump(tester);
    final pitch = tester.getRect(find.byKey(TrimStage.pitchGaugeKey));
    final roll = tester.getRect(find.byKey(TrimStage.rollGaugeKey));
    expect(pitch.top, roll.top);
    expect(
      pitch.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(TrimStage.sideTileKey)).bottom,
      ),
    );
    expect(
      roll.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(TrimStage.rearTileKey)).bottom,
      ),
    );
    expect(pitch.right, lessThanOrEqualTo(roll.left));
    expect(find.text('From the side'), findsOneWidget);
    expect(find.text('From behind'), findsOneWidget);
    // The captions are level too.
    expect(
      tester.getTopLeft(find.text('From the side')).dy,
      tester.getTopLeft(find.text('From behind')).dy,
    );
  });

  testWidgets('stacked, each gauge sits right under its own diver', (
    tester,
  ) async {
    await pump(tester, width: 390, stacked: true);
    final side = tester.getRect(find.byKey(TrimStage.sideTileKey));
    final rear = tester.getRect(find.byKey(TrimStage.rearTileKey));
    final pitch = tester.getRect(find.byKey(TrimStage.pitchGaugeKey));
    final roll = tester.getRect(find.byKey(TrimStage.rollGaugeKey));
    expect(pitch.top, greaterThanOrEqualTo(side.bottom));
    expect(pitch.bottom, lessThan(rear.top));
    expect(roll.top, greaterThanOrEqualTo(rear.bottom));
  });

  testWidgets('Arms and Knees sit under the side tile, Cylinder height under '
      'the rear', (tester) async {
    await pump(tester);
    final sideTile = tester.getRect(find.byKey(TrimStage.sideTileKey));
    final rearTile = tester.getRect(find.byKey(TrimStage.rearTileKey));
    for (final key in [TrimTryoutSliders.armsKey, TrimTryoutSliders.kneesKey]) {
      final r = tester.getRect(find.byKey(key));
      expect(r.top, greaterThan(sideTile.bottom - 1));
      expect(r.right, lessThanOrEqualTo(sideTile.right + 1));
    }
    final tank = tester.getRect(find.byKey(TrimTryoutSliders.tankKey));
    expect(tank.top, greaterThan(rearTile.bottom - 1));
    expect(tank.left, greaterThanOrEqualTo(rearTile.left - 1));
    // Time runs under both.
    final time = tester.getRect(find.byKey(TrimTryoutSliders.timeKey));
    expect(time.top, greaterThan(tank.bottom - 1));
    expect(time.width, greaterThan(sideTile.width));
  });

  testWidgets('with no back cylinder there is no Cylinder height', (
    tester,
  ) async {
    await pump(tester, elements: rig.take(2).toList());
    expect(find.byKey(TrimTryoutSliders.tankKey), findsNothing);
  });

  testWidgets('stacked, the order is side view, Arms and Knees, rear view, '
      'Cylinder and Time', (tester) async {
    await pump(tester, width: 390, stacked: true);
    final order = [
      top(tester, find.byKey(TrimStage.sideTileKey)),
      top(tester, find.byKey(TrimTryoutSliders.armsKey)),
      top(tester, find.byKey(TrimStage.rearTileKey)),
      top(tester, find.byKey(TrimTryoutSliders.tankKey)),
      top(tester, find.byKey(TrimTryoutSliders.timeKey)),
    ];
    expect(order, [...order]..sort());
    expect(order.toSet(), hasLength(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a chip selects the piece and leaves its side alone', (
    tester,
  ) async {
    await pump(tester);
    final before = sideOf('hip');
    await tester.tapAt(chipCentre(tester, 'hip'));
    await tester.pump();
    expect(controller.selectedId, 'hip');
    expect(sideOf('hip'), before);
  });

  testWidgets('tapping a rear mark selects the piece and leaves its side '
      'alone', (tester) async {
    await pump(tester);
    await tester.tapAt(markCentre(tester, 'hip'));
    await tester.pump();
    expect(controller.selectedId, 'hip');
    expect(sideOf('hip'), TrimLateral.left);
  });

  testWidgets('the picked piece is highlighted on both divers', (tester) async {
    await pump(tester);
    controller.select('hip');
    await tester.pump();
    expect(side(tester).selectedElementId, 'hip');
    expect(rear(tester).selectedElementId, 'hip');
  });

  testWidgets('tapping empty stage clears the pick', (tester) async {
    await pump(tester);
    controller.select('hip');
    await tester.pump();
    final tile = tester.getRect(find.byKey(TrimStage.sideTileKey));
    await tester.tapAt(tile.bottomLeft + const Offset(6, -60));
    await tester.pump();
    expect(controller.selectedId, isNull);
  });

  testWidgets('dragging a chip to another pocket still moves it', (
    tester,
  ) async {
    await pump(tester);
    final from = chipCentre(tester, 'hip');
    final to =
        tester.getTopLeft(paintOf<TrimFigurePainter>()) +
        side(tester).geometry.anchorOf(TrimSpot.trimPockets);
    await tester.dragFrom(from, to - from);
    await tester.pumpAndSettle();
    expect(spotOf('hip'), TrimSpot.trimPockets);
    // A drag is not a pick.
    expect(controller.selectedId, isNull);
  });

  testWidgets('dragging a mark across the spine still changes its side', (
    tester,
  ) async {
    await pump(tester);
    final from = markCentre(tester, 'hip');
    final canvas = tester.getRect(paintOf<TrimBehindPainter>());
    await tester.dragFrom(from, Offset(canvas.right - 8, from.dy) - from);
    await tester.pumpAndSettle();
    expect(sideOf('hip'), TrimLateral.right);
  });

  testWidgets('the time value says safety stop at the opening moment only', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('safety stop'), findsOneWidget);
    controller.setTimestamp(120);
    await tester.pump();
    expect(find.textContaining('safety stop'), findsNothing);
  });

  testWidgets('it says nothing is saved', (tester) async {
    await pump(tester);
    expect(find.textContaining('Try-out: nothing is saved.'), findsOneWidget);
  });

  // Measured 2026-12-01: the reach is -103 to 397 across, of a viewport
  // -130 to 420, so about 6% of its width is spare once a margin is kept:
  // too little to be worth narrowing it. Down the page the reach runs past
  // the viewport (a hand-held piece on a hanging arm at full tilt), into
  // the room the chips are set in, as it did before this stage.
  test('every pose at full tilt, with every piece of artwork, stays inside '
      'the width of the viewport', () {
    const box = TrimFigureGeometry.viewport;
    Rect? found;
    for (final armReach in [0.0, 0.25, 0.5, 0.75, 1.0]) {
      for (final knee in [0.0, 45.0, 90.0]) {
        for (final tilt in [-kMaxTiltDeg, 0.0, kMaxTiltDeg]) {
          final pose = TrimPose(armReach: armReach, kneeBendDeg: knee);
          final g = TrimFigureGeometry(
            box: Rect.fromLTWH(0, 0, box.width, box.height),
            body: body,
            pose: pose,
            tiltDeg: tilt,
          );
          // Where a point drawn on [segment] in the straight pose lands.
          Offset posed(TrimSegment segment, Offset p) {
            Offset about(Offset pivot, double angle) {
              final d = p - pivot;
              return pivot +
                  Offset(
                    d.dx * math.cos(angle) - d.dy * math.sin(angle),
                    d.dx * math.sin(angle) + d.dy * math.cos(angle),
                  );
            }

            return switch (segment) {
              TrimSegment.torso => p,
              TrimSegment.arm || TrimSegment.farArm => about(
                kTrimShoulder,
                -body.segmentAngle(segment, pose),
              ),
              TrimSegment.shin || TrimSegment.farShin => about(
                kTrimKnee,
                -body.segmentAngle(segment, pose),
              ),
              TrimSegment.foot || TrimSegment.farFoot =>
                p + trimSpaceOf(body.ankle(pose), body) - kTrimAnkle,
            };
          }

          for (final art in trimArtwork.values) {
            for (final path in TrimFigurePaths.of(art.id)) {
              final b = path.getBounds();
              for (final corner in [
                b.topLeft,
                b.topRight,
                b.bottomLeft,
                b.bottomRight,
              ]) {
                // The far limbs are drawn set back.
                for (final set in [Offset.zero, TrimFigurePainter.farOffset]) {
                  final at =
                      g.toCanvas(posed(art.segment, corner) + set) +
                      box.topLeft;
                  final point = Rect.fromPoints(at, at);
                  found = found?.expandToInclude(point) ?? point;
                }
              }
            }
          }
        }
      }
    }
    final reach = found!;
    expect(box.left, lessThanOrEqualTo(reach.left));
    expect(box.right, greaterThanOrEqualTo(reach.right));
    // And not so much room that the diver is drawn small for nothing.
    expect(reach.width / box.width, greaterThan(0.85));
  });

  testWidgets('each gauge shows its turning force in the diver unit', (
    tester,
  ) async {
    await pump(tester);
    final result = controller.result;
    for (final (key, kgM) in [
      (TrimStage.pitchGaugeKey, result.pitchKgM),
      (TrimStage.rollGaugeKey, result.rollKgM),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(key),
          matching: find.textContaining(formatTrimMoment(metric, kgM)),
        ),
        findsOneWidget,
        reason: '$key',
      );
    }
  });

  testWidgets('it says a weight can be dragged on either diver', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.textContaining('Drag a weight on either diver'),
      findsOneWidget,
    );
  });
}
