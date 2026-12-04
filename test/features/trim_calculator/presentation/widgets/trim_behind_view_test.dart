import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_labels.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';

import '../../../../helpers/test_app.dart';

/// The behind view (issue #5028): the diver from the fins, leaning with
/// roll; drag a piece across to change its side.
void main() {
  const metric = UnitFormatter(AppSettings());

  // A rig with many pieces on each side, for the labels.
  const crowded = [
    TrimElement(
      id: 'trim-l',
      label: 'Trim pocket',
      kind: TrimElementKind.lead,
      sinkKg: 1,
      spot: TrimSpot.trimPockets,
      lateral: TrimLateral.left,
    ),
    TrimElement(
      id: 'hip-l',
      label: 'Hip pocket',
      kind: TrimElementKind.lead,
      sinkKg: 3,
      spot: TrimSpot.hipPockets,
      lateral: TrimLateral.left,
    ),
    TrimElement(
      id: 'belt-l',
      label: 'Belt weight',
      kind: TrimElementKind.lead,
      sinkKg: 1,
      spot: TrimSpot.waist,
      lateral: TrimLateral.left,
    ),
    TrimElement(
      id: 'thigh-l',
      label: 'Thigh pocket',
      kind: TrimElementKind.lead,
      sinkKg: 0.5,
      spot: TrimSpot.thigh,
      lateral: TrimLateral.left,
    ),
    TrimElement(
      id: 'ankle-l',
      label: 'Ankle weight',
      kind: TrimElementKind.lead,
      sinkKg: 0.5,
      spot: TrimSpot.ankles,
      lateral: TrimLateral.left,
    ),
    TrimElement(
      id: 'belt',
      label: 'Belt',
      kind: TrimElementKind.lead,
      sinkKg: 2,
      spot: TrimSpot.waist,
    ),
    TrimElement(
      id: 'light',
      label: 'Canister light',
      kind: TrimElementKind.gear,
      sinkKg: 0.6,
      spot: TrimSpot.hand,
      lateral: TrimLateral.right,
    ),
  ];

  List<TrimElement> elements = const [];

  TrimScene sceneAt(int? t) => TrimScene(
    elements: elements.isNotEmpty
        ? elements
        : const [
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

  /// What a tap picked last.
  String? picked;

  Future<void> pump(
    WidgetTester tester, {
    UnitFormatter units = metric,
    double width = 260,
    List<TrimElement> rig = const [],
  }) async {
    elements = rig;
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 0);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Center(
          child: SizedBox(
            width: width,
            // As the try-out sheet does, rebuilt as the controller changes.
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => TrimBehindView(
                controller: controller,
                units: units,
                onSelect: (id) => picked = id,
              ),
            ),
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

  testWidgets('it has no gauge, title or weight totals of its own', (
    tester,
  ) async {
    await pump(tester);
    // The stage that hosts it supplies the caption and the roll gauge.
    expect(find.byType(TrimGauge), findsNothing);
    expect(find.text('From behind'), findsNothing);
    expect(find.textContaining('Left ${metric.formatWeight(3)}'), findsNothing);
  });

  testWidgets('the body is drawn in onSurface, not a container colour', (
    tester,
  ) async {
    await pump(tester);
    final scheme = Theme.of(
      tester.element(find.byKey(TrimBehindView.canvasKey)),
    ).colorScheme;
    final colors = painter(tester).colors;
    expect(colors.body, scheme.onSurface.withValues(alpha: 0.22));
    expect(colors.bodyEdge, scheme.onSurface.withValues(alpha: 0.7));
    expect(colors.fin, scheme.onSurface.withValues(alpha: 0.45));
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

  testWidgets('tapping a piece picks it and leaves its side alone', (
    tester,
  ) async {
    picked = null;
    await pump(tester);
    await tester.tapAt(onScreen(tester, 'right'));
    await tester.pumpAndSettle();
    expect(picked, 'right');
    expect(sideOf('right'), TrimLateral.right);
  });

  testWidgets('a piece picked elsewhere is drawn highlighted', (tester) async {
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 0);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Center(
          child: SizedBox(
            width: 260,
            child: TrimBehindView(
              controller: controller,
              units: metric,
              selectedElementId: 'left',
            ),
          ),
        ),
      ),
    );
    expect(painter(tester).selectedElementId, 'left');
  });

  testWidgets('each piece is labelled with its name and weight', (
    tester,
  ) async {
    await pump(tester);
    final texts = painter(tester).labels.values;
    expect(
      texts.any((t) => t.contains('Left pocket') && t.contains('3')),
      isTrue,
    );
    expect(texts.any((t) => t.contains('Right pocket')), isTrue);
  });

  testWidgets('reads out its roll to a screen reader', (tester) async {
    await pump(tester);
    expect(
      find.bySemanticsLabel(RegExp('From behind: Rolls left')),
      findsOneWidget,
    );
  });

  testWidgets(
    'a crowded side gets a canvas tall enough that no labels overlap',
    (tester) async {
      await pump(tester, width: 220, rig: crowded);
      final p = painter(tester);
      final g = p.geometry;
      final canvas = tester.getSize(find.byKey(TrimBehindView.canvasKey));
      final painters = {
        for (final MapEntry(key: m, value: text) in p.labels.entries)
          m: trimBehindLabelPainter(
            text: text,
            style: p.textStyle,
            side: m.side,
            column: g.labelColumn,
            textScaler: p.textScaler,
            textDirection: p.textDirection,
          ),
      };
      addTearDown(() {
        for (final tp in painters.values) {
          tp.dispose();
        }
      });
      final placed = layoutTrimBehindLabels(g, {
        for (final MapEntry(key: m, value: tp) in painters.entries) m: tp.size,
      });
      expect(placed, hasLength(p.labels.length));
      for (final l in placed) {
        expect(l.rect.top, greaterThanOrEqualTo(-1e-6));
        expect(l.rect.bottom, lessThanOrEqualTo(canvas.height + 1e-6));
      }
      for (var i = 0; i < placed.length; i++) {
        for (var j = i + 1; j < placed.length; j++) {
          expect(
            placed[i].rect.overlaps(placed[j].rect),
            isFalse,
            reason: '${placed[i].mark.elementId} / ${placed[j].mark.elementId}',
          );
        }
      }
    },
  );

  testWidgets('moving a piece across never resizes the canvas', (tester) async {
    await pump(tester, width: 220, rig: crowded);
    final before = tester.getSize(find.byKey(TrimBehindView.canvasKey));
    // Every left piece over to the right, one at a time.
    for (final id in ['trim-l', 'hip-l', 'belt-l', 'thigh-l', 'ankle-l']) {
      controller.setSide(id, TrimLateral.right);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(TrimBehindView.canvasKey)),
        before,
        reason: id,
      );
    }
    controller.cycleSide('light');
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(TrimBehindView.canvasKey)), before);
  });

  testWidgets('a font that finishes loading sets the labels again', (
    tester,
  ) async {
    await pump(tester, rig: crowded);
    final before = painter(tester);
    // What the engine sends once a font (a Google font, say) has loaded.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.system.name,
      SystemChannels.system.codec.encodeMessage(<String, Object?>{
        'type': 'fontsChange',
      }),
      (_) {},
    );
    await tester.pump();
    expect(identical(painter(tester), before), isFalse);
  });

  testWidgets('labels are laid out in the reading direction', (tester) async {
    await pump(tester);
    expect(painter(tester).textDirection, TextDirection.ltr);
  });

  testWidgets('the diver from behind follows the arms and knees sliders', (
    tester,
  ) async {
    await pump(tester, rig: crowded);
    final before = painter(tester).geometry;
    controller.setPose(TrimPose(armReach: 1, kneeBendDeg: 0));
    await tester.pumpAndSettle();
    final after = painter(tester).geometry;
    expect(
      after.silhouette.leftArm.last.dy,
      lessThan(before.silhouette.leftArm.last.dy),
    );
    expect(
      after.silhouette.leftLeg.last.dy,
      greaterThan(before.silhouette.leftLeg.last.dy),
    );
    // The figure keeps its size while it is posed.
    expect(after.scale, before.scale);
  });

  testWidgets('repaints when only the label text changes', (tester) async {
    await pump(tester);
    final p = painter(tester);
    TrimBehindPainter withLabels(Map<TrimBehindMark, String> labels) =>
        TrimBehindPainter(
          geometry: p.geometry,
          colors: p.colors,
          labels: labels,
          textStyle: p.textStyle,
          textScaler: p.textScaler,
          textDirection: p.textDirection,
        );
    // The same labels, in a new map: nothing to repaint.
    expect(withLabels({...p.labels}).shouldRepaint(p), isFalse);
    // Units or language changed: the same pieces, new text.
    final relabelled = {
      for (final MapEntry(key: m, value: text) in p.labels.entries) m: '$text!',
    };
    expect(withLabels(relabelled).shouldRepaint(p), isTrue);
    expect(withLabels(const {}).shouldRepaint(p), isTrue);
  });

  group('what is named (issue #5249)', () {
    TrimElement piece(
      String id,
      double kg,
      TrimSpot spot,
      TrimLateral side, {
      TrimElementKind kind = TrimElementKind.gear,
    }) => TrimElement(
      id: id,
      label: id,
      kind: kind,
      sinkKg: kg,
      spot: spot,
      lateral: side,
    );
    Set<String> named(WidgetTester tester) => {
      for (final m in painter(tester).labels.keys) m.elementId,
    };

    testWidgets('gear too light to roll the diver gets no label', (
      tester,
    ) async {
      await pump(
        tester,
        rig: [
          piece(
            'hip-l',
            3,
            TrimSpot.hipPockets,
            TrimLateral.left,
            kind: TrimElementKind.lead,
          ),
          piece('cutter', 0, TrimSpot.chestClip, TrimLateral.left),
          piece('torch', 0.05, TrimSpot.hipPockets, TrimLateral.right),
          piece('light', 0.6, TrimSpot.hand, TrimLateral.right),
        ],
      );
      expect(named(tester), {'hip-l', 'light'});
      expect(find.text('2 light items not shown'), findsOneWidget);
      // They are still drawn.
      expect(
        painter(tester).geometry.marks.map((m) => m.elementId),
        containsAll(['cutter', 'torch']),
      );
    });

    testWidgets('one hidden item is counted in the singular', (tester) async {
      await pump(
        tester,
        rig: [
          piece('cutter', 0, TrimSpot.chestClip, TrimLateral.left),
          piece('light', 0.6, TrimSpot.hand, TrimLateral.right),
        ],
      );
      expect(find.text('1 light item not shown'), findsOneWidget);
    });

    testWidgets('a light lead weight is still named', (tester) async {
      await pump(
        tester,
        rig: [
          piece(
            'shot',
            0.1,
            TrimSpot.hipPockets,
            TrimLateral.left,
            kind: TrimElementKind.lead,
          ),
          piece(
            'try',
            0.1,
            TrimSpot.waist,
            TrimLateral.right,
            kind: TrimElementKind.test,
          ),
        ],
      );
      expect(named(tester), {'shot', 'try'});
      expect(find.textContaining('not shown'), findsNothing);
    });

    testWidgets('buoyant gear is named by how much it lifts', (tester) async {
      await pump(
        tester,
        rig: [piece('float', -0.5, TrimSpot.hipPockets, TrimLateral.left)],
      );
      expect(named(tester), {'float'});
    });
  });
}
