import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_placement.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_section.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_level_me.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_stage.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weights_section.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench_bar.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_app.dart';

/// The workbench (issue #5249): a pinned bar, the stage, and a panel of
/// what the diver carries, laid out for a wide window, a mid one and a
/// phone.
void main() {
  final l10n = AppLocalizationsEn();
  const metric = UnitFormatter(AppSettings());
  final body = TrimBody(heightCm: 175, bodyMassKg: 80);

  TrimElement piece(
    String id,
    double kg,
    TrimSpot spot, {
    String? label,
    TrimLateral lateral = TrimLateral.centre,
    TrimElementKind kind = TrimElementKind.lead,
  }) => TrimElement(
    id: id,
    label: label ?? id,
    kind: kind,
    sinkKg: kg,
    spot: spot,
    lateral: lateral,
  );
  final tank = piece(
    'tank',
    -1.4,
    TrimSpot.backTank,
    kind: TrimElementKind.tank,
  );
  final fins = piece(
    'fins',
    kVentedFinSinkKg,
    TrimSpot.fins,
    kind: TrimElementKind.gear,
  );
  final small = [tank, piece('belt', 8, TrimSpot.waist), fins];
  final long = [
    tank,
    fins,
    for (var i = 0; i < 12; i++)
      piece(
        'w$i',
        1 + i * 0.5,
        i.isEven ? TrimSpot.hipPockets : TrimSpot.trimPockets,
        label: 'Integrated weight pouch number $i',
        lateral: TrimLateral.values[i % 3],
      ),
    for (var i = 0; i < 30; i++)
      piece(
        'g$i',
        i.isEven ? 0.6 : 0.05,
        i % 3 == 0 ? TrimSpot.hipPockets : TrimSpot.backplate,
        label: 'A long name for a piece of dive gear, number $i',
        lateral: i % 3 == 0 ? TrimLateral.left : TrimLateral.centre,
        kind: TrimElementKind.gear,
      ),
  ];
  const moments = [
    TrimMoment(timestamp: 0, depthM: 0),
    TrimMoment(timestamp: 60, depthM: 5),
  ];

  TrimTryoutController? controller;

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    List<TrimElement>? rig,
    bool scene = true,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final elements = rig ?? small;
    controller = scene
        ? TrimTryoutController(
            sceneAt: (t) => TrimScene(
              elements: elements,
              modelNetKg: -1,
              liftSpot: TrimSpot.wing,
              body: body,
              timestamp: t ?? 60,
              suitLiftKg: 7,
            ),
            openingTimestamp: 60,
          )
        : null;
    if (controller case final c?) addTearDown(c.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: TrimWorkbench(
            startSwitch: const Text('SWITCH'),
            header: const Text('DIVE'),
            rig: const Text('RIG'),
            placeholder: const Text('WAITING'),
            caption: 'CAPTION',
            controller: controller,
            moments: moments,
            units: metric,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const wide = Size(1400, 800);
  const medium = Size(800, 900);
  const phone = Size(390, 844);

  double top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;
  Finder stage() => find.byKey(TrimWorkbench.stageKey);
  Finder panel() => find.byKey(TrimWorkbench.panelKey);

  testWidgets('wide: the panel sits beside the stage and scrolls on its own', (
    tester,
  ) async {
    await pump(tester, size: wide, rig: long);
    final stageTop = top(tester, stage());
    expect(
      tester.getTopLeft(panel()).dx,
      greaterThan(tester.getTopRight(stage()).dx - 1),
    );
    expect(tester.getSize(panel()).width, TrimWorkbench.panelWidth);
    final rowBefore = top(tester, find.byKey(TrimWeightsSection.rowKey('w0')));
    await tester.drag(panel(), const Offset(0, -400));
    await tester.pump();
    expect(top(tester, stage()), stageTop);
    expect(
      top(tester, find.byKey(TrimWeightsSection.rowKey('w0'))),
      lessThan(rowBefore - 300),
    );
  });

  testWidgets('wide: Rig, then Weights, then Gear in the panel', (
    tester,
  ) async {
    await pump(tester, size: wide);
    final order = [
      top(tester, find.text('RIG')),
      top(tester, find.text('Weights')),
      top(tester, find.text('Gear')),
    ];
    expect(order, [...order]..sort());
    for (final t in ['RIG', 'Weights', 'Gear']) {
      expect(find.descendant(of: panel(), matching: find.text(t)), findsOne);
    }
  });

  testWidgets('medium: the divers, their gauges and the sections scroll as '
      'one, with nothing scrolling inside the divers', (tester) async {
    await pump(tester, size: medium, rig: long);
    // No scroll of its own around the divers: nothing is cut off.
    expect(
      find.descendant(of: stage(), matching: find.byType(Scrollable)),
      findsNothing,
    );
    // Both divers side by side, each with its gauge.
    expect(
      top(tester, find.byKey(TrimStage.sideTileKey)),
      top(tester, find.byKey(TrimStage.rearTileKey)),
    );
    for (final key in [TrimStage.pitchGaugeKey, TrimStage.rollGaugeKey]) {
      expect(find.byKey(key), findsOneWidget);
    }
    // The page scrolls, the divers with it.
    final before = top(tester, stage());
    await tester.dragFrom(
      tester.getTopLeft(find.byKey(TrimStage.sideTileKey)) +
          const Offset(24, 8),
      const Offset(0, -200),
    );
    await tester.pump();
    expect(top(tester, stage()), lessThan(before - 150));
  });

  testWidgets('medium: a 10 inch tablet in landscape shows the whole of each '
      'diver and its gauge', (tester) async {
    await pump(
      tester,
      size: const Size(1024, 712),
      rig: [
        tank,
        piece('hips', 4, TrimSpot.hipPockets),
        piece('trim', 2, TrimSpot.trimPockets, lateral: TrimLateral.left),
      ],
    );
    final stageBox = tester.getRect(stage());
    for (final key in [TrimStage.pitchGaugeKey, TrimStage.rollGaugeKey]) {
      expect(
        tester.getRect(find.byKey(key)).bottom,
        lessThanOrEqualTo(stageBox.bottom + 1),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short window scrolls as one', (tester) async {
    // A phone on its side, wide enough for mid width but not tall.
    await pump(tester, size: const Size(800, 400));
    final before = top(tester, stage());
    // From the side view's caption, clear of any chip.
    await tester.dragFrom(
      tester.getTopLeft(find.byKey(TrimStage.sideTileKey)) +
          const Offset(24, 8),
      const Offset(0, -150),
    );
    await tester.pump();
    expect(top(tester, stage()), lessThan(before - 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a very short window does not break', (tester) async {
    await pump(tester, size: const Size(800, 110));
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: one scroll, side view, Arms, rear view, then Weights '
      'and Gear', (tester) async {
    await pump(tester, size: phone);
    final order = [
      top(tester, find.byKey(TrimStage.sideTileKey)),
      top(tester, find.byKey(TrimTryoutSliders.armsKey)),
      top(tester, find.byKey(TrimStage.rearTileKey)),
      top(tester, find.text('RIG', skipOffstage: false)),
      top(tester, find.text('Weights', skipOffstage: false)),
      top(tester, find.text('Gear', skipOffstage: false)),
    ];
    expect(order, [...order]..sort());
    expect(order.toSet(), hasLength(6));
    // The divers scroll with the rest.
    final before = top(tester, stage());
    await tester.drag(stage(), const Offset(0, -200));
    await tester.pump();
    expect(top(tester, stage()), lessThan(before - 150));
  });

  testWidgets('the bar stays put in every layout', (tester) async {
    for (final size in [wide, medium, phone]) {
      await pump(tester, size: size, rig: long);
      final before = tester.getRect(find.text('SWITCH'));
      await tester.drag(
        find.text('Weights', skipOffstage: false).first,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(tester.getRect(find.text('SWITCH')), before, reason: '$size');
      expect(before.top, lessThan(60));
    }
  });

  testWidgets('on a phone at large text the bar scrolls away with the page', (
    tester,
  ) async {
    await pump(tester, size: phone, rig: long, textScale: 2);
    final before = top(tester, find.text('SWITCH'));
    await tester.dragFrom(
      tester.getCenter(find.text('SWITCH')),
      const Offset(0, -300),
    );
    await tester.pump();
    expect(top(tester, find.text('SWITCH')), lessThan(before - 200));
  });

  testWidgets('the bar gives the dive, the verdict in words, and Level me', (
    tester,
  ) async {
    await pump(tester, size: wide);
    expect(find.text('DIVE'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TrimWorkbenchBar),
        matching: find.text(trimVerdictLine(controller!.result, l10n)),
      ),
      findsOneWidget,
    );
    expect(find.byType(TrimLevelMe), findsOneWidget);
  });

  testWidgets('Reset is off until something changes, then Changed shows', (
    tester,
  ) async {
    await pump(tester, size: wide);
    OutlinedButton reset() =>
        tester.widget<OutlinedButton>(find.byKey(TrimWorkbench.resetKey));
    expect(reset().onPressed, isNull);
    expect(find.text('Changed'), findsNothing);
    controller!.setLeadKg('belt', 5);
    await tester.pump();
    expect(reset().onPressed, isNotNull);
    expect(find.text('Changed'), findsOneWidget);
    await tester.tap(find.byKey(TrimWorkbench.resetKey));
    await tester.pump();
    expect(controller!.leadRows.single.kg, 8);
    expect(find.text('Changed'), findsNothing);
  });

  testWidgets('picking a piece scrolls the wide panel to its row', (
    tester,
  ) async {
    await pump(tester, size: const Size(1400, 500), rig: long);
    final row = find.byKey(TrimGearSection.rowKey('g24'), skipOffstage: false);
    expect(tester.getRect(row).top, greaterThan(500));
    controller!.select('g24', fromStage: true);
    await tester.pumpAndSettle();
    final shown = tester.getRect(row);
    expect(shown.top, greaterThanOrEqualTo(0));
    expect(shown.bottom, lessThanOrEqualTo(500 + 1));
  });

  testWidgets('tapping a row in the wide panel leaves it where it is', (
    tester,
  ) async {
    await pump(tester, size: wide, rig: long);
    final row = find.byKey(TrimWeightsSection.rowKey('w2'));
    final before = tester.getRect(row);
    await tester.tap(find.text('Integrated weight pouch number 2'));
    await tester.pumpAndSettle();
    expect(controller!.selectedId, 'w2');
    expect(tester.getRect(row), before);
  });

  testWidgets('a piece picked on a diver whose row is in view does not move '
      'the panel', (tester) async {
    await pump(tester, size: wide, rig: long);
    final row = find.byKey(TrimWeightsSection.rowKey('w1'));
    final before = tester.getRect(row);
    controller!.select('w1', fromStage: true);
    await tester.pumpAndSettle();
    expect(tester.getRect(row), before);
  });

  testWidgets('on a phone picking a piece scrolls nothing', (tester) async {
    await pump(tester, size: phone, rig: long);
    final before = top(tester, stage());
    controller!.select('g24', fromStage: true);
    await tester.pumpAndSettle();
    expect(top(tester, stage()), before);
  });

  testWidgets('with no scene the placeholder shows, and the bar and rig '
      'still do', (tester) async {
    for (final size in [wide, medium, phone]) {
      await pump(tester, size: size, scene: false);
      expect(find.text('WAITING'), findsOneWidget, reason: '$size');
      expect(find.text('SWITCH'), findsOneWidget);
      expect(find.text('RIG'), findsOneWidget);
      expect(find.byType(TrimStage), findsNothing);
      expect(find.text('Weights'), findsNothing);
      expect(find.byKey(TrimWorkbench.resetKey), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a scene with no weights and no gear shows its empty sections', (
    tester,
  ) async {
    await pump(tester, size: wide, rig: const []);
    expect(find.text('No weights yet.'), findsOneWidget);
    expect(find.text('Gear'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it says what the verdict is for', (tester) async {
    await pump(tester, size: wide);
    expect(find.text('CAPTION'), findsOneWidget);
  });

  testWidgets('thirty gear items and twelve weights at 2x text, 360 wide, no '
      'overflow', (tester) async {
    await pump(tester, size: const Size(360, 780), rig: long, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(TrimGearSection.tryKey),
      600,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(TrimGearSection.tryKey), findsOneWidget);
  });

  testWidgets('no layout overflows with a long rig', (tester) async {
    for (final size in [wide, medium, phone, const Size(1100, 700)]) {
      await pump(tester, size: size, rig: long);
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
