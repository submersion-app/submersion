import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';

import '../../../../helpers/test_app.dart';

/// The try-out's compact sliders (issue #5329): a thumb at either end of
/// its slider is drawn inside the slider, so all of it can be grabbed. The
/// Knees slider opens at its 90 degree end, where the right half of its
/// thumb used to hang outside the slider and take no presses.
void main() {
  const metric = UnitFormatter(AppSettings());
  const moments = [
    TrimMoment(timestamp: 0, depthM: 0),
    TrimMoment(timestamp: 60, depthM: 5),
    TrimMoment(timestamp: 120, depthM: 18),
  ];

  late TrimTryoutController controller;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(
      sceneAt: (t) => TrimScene(
        elements: const [
          TrimElement(
            id: 'belt',
            label: 'Belt',
            kind: TrimElementKind.lead,
            sinkKg: 6,
            spot: TrimSpot.waist,
          ),
          TrimElement(
            id: 'tank',
            label: 'Tank',
            kind: TrimElementKind.tank,
            sinkKg: -1.4,
            spot: TrimSpot.backTank,
          ),
        ],
        modelNetKg: -1,
        liftSpot: TrimSpot.wing,
        body: TrimBody(heightCm: 175, bodyMassKg: 80),
        timestamp: t ?? 60,
        suitLiftKg: 5,
      ),
      openingTimestamp: 60,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (final group in TrimSliderGroup.values)
                  TrimTryoutSliders(
                    controller: controller,
                    moments: moments,
                    units: metric,
                    group: group,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The slider's box, and the track its thumb travels along, both in
  /// global coordinates.
  ({Rect box, Rect track, double thumbRadius}) geometryOf(
    WidgetTester tester,
    Key key,
  ) {
    final finder = find.descendant(
      of: find.byKey(key),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_SliderRenderObjectWidget',
      ),
    );
    final box = tester.renderObject<RenderBox>(finder);
    final theme = SliderTheme.of(tester.element(finder));
    // With no shape in the theme, Slider draws its default rounded track.
    final shape = theme.trackShape ?? const RoundedRectSliderTrackShape();
    final track = shape.getPreferredRect(
      parentBox: box,
      sliderTheme: theme,
      isEnabled: true,
    );
    final origin = box.localToGlobal(Offset.zero);
    return (
      box: origin & box.size,
      track: track.shift(origin),
      thumbRadius: theme.thumbShape!.getPreferredSize(true, false).width / 2,
    );
  }

  testWidgets('the Knees slider opens at its 90 degree end', (tester) async {
    await pump(tester);
    expect(controller.pose.kneeBendDeg, 90);
  });

  for (final key in [
    TrimTryoutSliders.armsKey,
    TrimTryoutSliders.kneesKey,
    TrimTryoutSliders.tankKey,
    TrimTryoutSliders.timeKey,
  ]) {
    testWidgets('$key keeps its thumb inside the slider at both ends', (
      tester,
    ) async {
      await pump(tester);
      final g = geometryOf(tester, key);
      expect(g.track.left - g.thumbRadius, greaterThanOrEqualTo(g.box.left));
      expect(g.track.right + g.thumbRadius, lessThanOrEqualTo(g.box.right));
    });
  }

  testWidgets('the right half of the Knees thumb at 90 degrees can be '
      'dragged', (tester) async {
    await pump(tester);
    final g = geometryOf(tester, TrimTryoutSliders.kneesKey);
    // At 90 degrees the thumb's centre is at the track's right end; press
    // on its right half.
    final onRightHalf = Offset(
      g.track.right + g.thumbRadius * 0.6,
      g.track.center.dy,
    );
    await tester.dragFrom(onRightHalf, const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(controller.pose.kneeBendDeg, lessThan(90));
  });

  testWidgets('the left half of the Arms thumb at 0 can be dragged', (
    tester,
  ) async {
    await pump(tester);
    controller.setPose(controller.pose.copyWith(armReach: 0));
    await tester.pumpAndSettle();
    final g = geometryOf(tester, TrimTryoutSliders.armsKey);
    final onLeftHalf = Offset(
      g.track.left - g.thumbRadius * 0.6,
      g.track.center.dy,
    );
    await tester.dragFrom(onLeftHalf, const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(controller.pose.armReach, greaterThan(0));
  });

  testWidgets('a press on the track still sets the value under it', (
    tester,
  ) async {
    await pump(tester);
    final g = geometryOf(tester, TrimTryoutSliders.kneesKey);
    await tester.tapAt(Offset(g.track.center.dx, g.track.center.dy));
    await tester.pumpAndSettle();
    expect(controller.pose.kneeBendDeg, closeTo(45, 1));
  });

  testWidgets('the default pose is the standard one', (tester) async {
    await pump(tester);
    expect(controller.pose, TrimPose.standard);
  });
}
