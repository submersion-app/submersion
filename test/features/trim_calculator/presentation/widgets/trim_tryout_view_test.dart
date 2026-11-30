import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/buoyancy/trim/trim_body.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_test_item_form.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_lead_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

/// The try-out sheet (issue #5028).
void main() {
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(weightUnit: WeightUnit.pounds));

  TrimScene sceneAt(int? t) => TrimScene(
    elements: const [
      TrimElement(
        id: 'belt',
        label: 'Belt',
        kind: TrimElementKind.lead,
        sinkKg: 6,
        spot: TrimSpot.waist,
      ),
      TrimElement(
        id: 'light',
        label: 'Light',
        kind: TrimElementKind.gear,
        sinkKg: 1,
        spot: TrimSpot.hipPockets,
      ),
    ],
    modelNetKg: -1,
    liftSpot: TrimSpot.wing,
    body: TrimBody(heightCm: 175, bodyMassKg: 80),
    timestamp: t ?? 600,
    suitLiftKg: 5,
  );

  late TrimTryoutController controller;

  Future<void> pump(
    WidgetTester tester, {
    UnitFormatter units = metric,
    TrimSceneAt? at,
    double width = 400,
    List<TrimMoment> moments = const [
      TrimMoment(timestamp: 0, depthM: 0),
      TrimMoment(timestamp: 600, depthM: 18),
      TrimMoment(timestamp: 1200, depthM: 5),
    ],
  }) async {
    tester.view.physicalSize = Size(width * 2, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(
      sceneAt: at ?? sceneAt,
      openingTimestamp: 600,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: TrimTryoutView(
          controller: controller,
          moments: moments,
          units: units,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrimFigurePainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is TrimFigurePainter,
                ),
              )
              .painter!
          as TrimFigurePainter;

  testWidgets('dragging a chip to the trim pockets moves it', (tester) async {
    await pump(tester);
    final p = painter(tester);
    final chip = p.chips.singleWhere((c) => c.elementId == 'belt').rect;
    final figure = tester.getTopLeft(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TrimFigurePainter,
      ),
    );
    final target = p.geometry.anchorOf(TrimSpot.trimPockets);
    await tester.dragFrom(figure + chip.center, target - chip.center);
    await tester.pumpAndSettle();
    expect(
      controller.scene.elements.singleWhere((e) => e.id == 'belt').spot,
      TrimSpot.trimPockets,
    );
  });

  testWidgets('tapping a chip changes its side', (tester) async {
    await pump(tester);
    controller.move('belt', TrimSpot.hipPockets);
    await tester.pumpAndSettle();
    final p = painter(tester);
    final chip = p.chips.singleWhere((c) => c.elementId == 'belt').rect;
    final figure = tester.getTopLeft(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TrimFigurePainter,
      ),
    );
    await tester.tapAt(figure + chip.center);
    await tester.pumpAndSettle();
    expect(
      controller.scene.elements.singleWhere((e) => e.id == 'belt').lateral,
      TrimLateral.left,
    );
  });

  testWidgets('the Arms and Knees sliders change the pose', (tester) async {
    await pump(tester);
    await tester.drag(find.byKey(TrimTryoutView.armsKey), const Offset(200, 0));
    await tester.drag(
      find.byKey(TrimTryoutView.kneesKey),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(controller.pose.armReach, greaterThan(0.5));
    expect(controller.pose.kneeBendDeg, lessThan(90));
  });

  testWidgets('the time slider shows run time and depth', (tester) async {
    await pump(tester);
    expect(find.text('10:00, ${metric.formatDepth(18)}'), findsOneWidget);
  });

  testWidgets('no profile, no time slider', (tester) async {
    await pump(tester, moments: const []);
    expect(find.byKey(TrimTryoutView.timeKey), findsNothing);
  });

  testWidgets('the test item form checks its fields inline', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Add test item'));
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    await tester.enterText(find.byKey(TrimTestItemForm.nameKey), 'Canister');
    await tester.enterText(find.byKey(TrimTestItemForm.weightKey), '25');
    await tester.tap(find.text('Add test item'));
    await tester.pump();
    expect(find.text('Enter a weight from 0.1 kg to 20.0 kg'), findsOneWidget);
    expect(
      controller.scene.elements.where((e) => e.kind == TrimElementKind.test),
      isEmpty,
    );
  });

  testWidgets('an imperial diver adds pounds', (tester) async {
    await pump(tester, units: imperial);
    await tester.enterText(find.byKey(TrimTestItemForm.nameKey), 'Canister');
    await tester.enterText(find.byKey(TrimTestItemForm.weightKey), '5');
    await tester.tap(find.text('Add test item'));
    await tester.pumpAndSettle();
    final item = controller.scene.elements.last;
    expect(item.sinkKg, closeTo(5 * 0.45359237, 1e-4));
    expect(painter(tester).chipTexts[item.id], 'Canister 5.0 lbs');
  });

  testWidgets('pitch and roll read in kg m, lb ft for imperial', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('kg·m'), findsOneWidget);
    await pump(tester, units: imperial);
    expect(find.textContaining('lb·ft'), findsOneWidget);
  });

  testWidgets('lead is in Your lead, the rest in Gear on this rig', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Pieces'), findsNothing);
    expect(find.byKey(TrimLeadCard.rowKey('belt')), findsOneWidget);
    expect(find.byKey(TrimGearCard.rowKey('light')), findsOneWidget);
    expect(find.byKey(TrimGearCard.rowKey('belt')), findsNothing);
  });

  testWidgets('each slider is compact: name and value over a short slider', (
    tester,
  ) async {
    await pump(tester, width: 1100);
    final slider = tester.getRect(find.byKey(TrimTryoutView.armsKey));
    final name = tester.getRect(find.text('Arms'));
    final percent = (TrimPose.standard.armReach * 100).round();
    final value = tester.getRect(find.text('$percent% forward'));
    expect(name.bottom, lessThanOrEqualTo(slider.top + 1));
    expect((value.center.dy - name.center.dy).abs(), lessThan(4));
    expect(value.right, greaterThan(name.right));
    expect(slider.height, lessThanOrEqualTo(32));
  });

  testWidgets('a phone stacks the views, then the time under both', (
    tester,
  ) async {
    await pump(tester, width: 390);
    final side = tester.getRect(find.byType(TrimFigure));
    final behind = tester.getRect(find.byType(TrimBehindView));
    expect(behind.top, greaterThanOrEqualTo(side.bottom));
    final time = tester.getRect(find.byKey(TrimTryoutView.timeKey));
    expect(time.top, greaterThanOrEqualTo(behind.bottom));
  });

  testWidgets('a wide window sets the views side by side', (tester) async {
    await pump(tester, width: 1100);
    final side = tester.getRect(find.byType(TrimFigure));
    final behind = tester.getRect(find.byType(TrimBehindView));
    expect(behind.left, greaterThanOrEqualTo(side.right));
    expect(behind.top, lessThan(side.bottom));
  });

  testWidgets('each part of the page is a titled card', (tester) async {
    await pump(tester);
    for (final title in [
      'Your lead',
      'Your diver',
      'Trim',
      'Gear on this rig',
    ]) {
      expect(
        find.ancestor(of: find.text(title), matching: find.byType(Card)),
        findsOneWidget,
        reason: title,
      );
    }
    expect(find.text('Reset'), findsNothing);
  });

  Finder cardOf(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(Card));

  TrimScene withBackTank(int? t) {
    final base = sceneAt(t);
    return base.copyWith(
      elements: [
        ...base.elements,
        const TrimElement(
          id: 'tank',
          label: 'AL80',
          kind: TrimElementKind.tank,
          sinkKg: -1,
          spot: TrimSpot.backTank,
        ),
      ],
    );
  }

  testWidgets('every slider sits in the diver card, none in the gear card', (
    tester,
  ) async {
    await pump(tester, width: 390, at: withBackTank);
    for (final key in [
      TrimTryoutView.armsKey,
      TrimTryoutView.kneesKey,
      TrimTryoutView.tankKey,
      TrimTryoutView.timeKey,
    ]) {
      expect(
        find.descendant(of: cardOf('Your diver'), matching: find.byKey(key)),
        findsOneWidget,
        reason: '$key',
      );
    }
    expect(
      find.descendant(
        of: cardOf('Gear on this rig'),
        matching: find.byType(Slider),
      ),
      findsNothing,
    );
    final side = tester.getRect(find.byType(TrimFigure));
    final arms = tester.getRect(find.byKey(TrimTryoutView.armsKey));
    final behind = tester.getRect(find.byType(TrimBehindView));
    expect(arms.top, greaterThanOrEqualTo(side.bottom));
    expect(arms.bottom, lessThanOrEqualTo(behind.top));
  });

  testWidgets('wide: arms, knees and cylinder in a row, time under both', (
    tester,
  ) async {
    await pump(tester, width: 1100, at: withBackTank);
    final side = tester.getRect(find.byType(TrimFigure));
    final behind = tester.getRect(find.byType(TrimBehindView));
    final arms = tester.getRect(find.byKey(TrimTryoutView.armsKey));
    final knees = tester.getRect(find.byKey(TrimTryoutView.kneesKey));
    final tank = tester.getRect(find.byKey(TrimTryoutView.tankKey));
    expect(knees.top, arms.top);
    expect(tank.top, arms.top);
    expect(arms.top, greaterThanOrEqualTo(side.bottom));
    expect(tank.right, lessThanOrEqualTo(behind.left));
    final time = tester.getRect(find.byKey(TrimTryoutView.timeKey));
    expect(time.top, greaterThanOrEqualTo(behind.bottom));
    expect(time.top, greaterThanOrEqualTo(arms.bottom));
    expect(time.left, lessThanOrEqualTo(side.left + 1));
    expect(time.right, greaterThanOrEqualTo(behind.right - 1));
  });

  testWidgets('the pitch gauge sits under the side view, the roll gauge '
      'under the rear view', (tester) async {
    await pump(tester, width: 390);
    final gauges = find.byType(TrimGauge);
    expect(gauges, findsNWidgets(2));
    final side = tester.getRect(find.byType(TrimFigure));
    final behind = tester.getRect(find.byKey(TrimBehindView.canvasKey));
    final pitch = tester.getRect(gauges.first);
    final roll = tester.getRect(gauges.last);
    final arms = tester.getRect(find.byKey(TrimTryoutView.armsKey));
    expect(pitch.top, greaterThanOrEqualTo(side.bottom));
    expect(arms.top, greaterThanOrEqualTo(pitch.bottom));
    expect(roll.top, greaterThanOrEqualTo(behind.bottom));
  });

  for (final width in [390.0, 1100.0]) {
    testWidgets('the cards come in order at width $width', (tester) async {
      await pump(tester, width: width);
      double top(String title) => tester
          .getRect(
            find.ancestor(of: find.text(title), matching: find.byType(Card)),
          )
          .top;
      final order = [
        'Your lead',
        'Your diver',
        'Trim',
        'Gear on this rig',
      ].map(top).toList();
      expect(order, [...order]..sort());
    });
  }

  testWidgets('a chip drag inside a scrolling sheet moves the chip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 600);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SingleChildScrollView(
          child: TrimTryoutView(
            controller: controller,
            moments: const [],
            units: metric,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final p = painter(tester);
    final chip = p.chips.singleWhere((c) => c.elementId == 'belt').rect;
    final figure = tester.getTopLeft(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TrimFigurePainter,
      ),
    );
    final target = p.geometry.anchorOf(TrimSpot.trimPockets);
    await tester.dragFrom(figure + chip.center, target - chip.center);
    await tester.pumpAndSettle();
    expect(
      controller.scene.elements.singleWhere((e) => e.id == 'belt').spot,
      TrimSpot.trimPockets,
    );
  });

  testWidgets('opened at the rest anchor, the time slider shows it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: null);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: TrimTryoutView(
          controller: controller,
          moments: const [
            TrimMoment(timestamp: 0, depthM: 0),
            TrimMoment(timestamp: 600, depthM: 18),
            TrimMoment(timestamp: 1200, depthM: 0),
          ],
          units: metric,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10:00, ${metric.formatDepth(18)}'), findsOneWidget);
  });

  testWidgets('a dragged chip shows where it will land', (tester) async {
    await pump(tester);
    final p = painter(tester);
    final chip = p.chips.singleWhere((c) => c.elementId == 'belt').rect;
    final figure = tester.getTopLeft(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TrimFigurePainter,
      ),
    );
    final gesture = await tester.startGesture(figure + chip.center);
    await gesture.moveBy(const Offset(-40, -40));
    await tester.pump();
    expect(painter(tester).dragTarget, isNotNull);
    expect(painter(tester).selectedElementId, 'belt');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(painter(tester).dragTarget, isNull);
  });

  testWidgets('imperial range edges as shown are accepted', (tester) async {
    await pump(tester, units: imperial);
    await tester.enterText(find.byKey(TrimTestItemForm.nameKey), 'Low');
    await tester.enterText(find.byKey(TrimTestItemForm.weightKey), '0.2');
    await tester.tap(find.text('Add test item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(TrimTestItemForm.nameKey), 'High');
    await tester.enterText(find.byKey(TrimTestItemForm.weightKey), '44.1');
    await tester.tap(find.text('Add test item'));
    await tester.pumpAndSettle();
    expect(
      controller.scene.elements.where((e) => e.kind == TrimElementKind.test),
      hasLength(2),
    );
  });

  testWidgets('pitch and roll use the locale decimal mark', (tester) async {
    // Displayed numbers follow the process locale, as the app sets it.
    final previous = Intl.defaultLocale;
    Intl.defaultLocale = 'de';
    addTearDown(() => Intl.defaultLocale = previous);
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    controller = TrimTryoutController(sceneAt: sceneAt, openingTimestamp: 600);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('de'),
        child: TrimTryoutView(
          controller: controller,
          moments: const [],
          units: metric,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'\d,\d\d kg·m')), findsWidgets);
  });

  testWidgets('a long dive time slider draws no tick per sample', (
    tester,
  ) async {
    await pump(
      tester,
      moments: [
        for (var i = 0; i < 2000; i++) TrimMoment(timestamp: i * 2, depthM: 10),
      ],
    );
    final slider = tester.widget<Slider>(find.byKey(TrimTryoutView.timeKey));
    expect(slider.divisions, isNull);
    await tester.drag(find.byKey(TrimTryoutView.timeKey), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(controller.timestamp, 3998);
  });

  testWidgets('a cancelled chip drag leaves nothing selected', (tester) async {
    await pump(tester);
    final p = painter(tester);
    final chip = p.chips.singleWhere((c) => c.elementId == 'belt').rect;
    final figure = tester.getTopLeft(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is TrimFigurePainter,
      ),
    );
    final gesture = await tester.startGesture(figure + chip.center);
    await gesture.moveBy(const Offset(-40, -40));
    await tester.pump();
    expect(painter(tester).selectedElementId, 'belt');
    await gesture.cancel();
    await tester.pump();
    expect(painter(tester).selectedElementId, isNull);
    expect(
      controller.scene.elements.singleWhere((e) => e.id == 'belt').spot,
      TrimSpot.waist,
    );
  });

  group('tank height (research C)', () {
    TrimScene withTank(int? t) {
      final base = sceneAt(t);
      return base.copyWith(
        elements: [
          ...base.elements,
          const TrimElement(
            id: 'tank',
            label: 'AL80',
            kind: TrimElementKind.tank,
            sinkKg: -1,
            spot: TrimSpot.backTank,
          ),
        ],
      );
    }

    Slider tankSlider(WidgetTester tester) =>
        tester.widget<Slider>(find.byKey(TrimTryoutView.tankKey));

    testWidgets('no back tank, no slider', (tester) async {
      await pump(tester);
      expect(find.byKey(TrimTryoutView.tankKey), findsNothing);
    });

    testWidgets('slides the tank and says how far', (tester) async {
      await pump(tester, at: withTank);
      expect(find.text('As logged'), findsOneWidget);
      tankSlider(tester).onChanged!(-0.05);
      await tester.pumpAndSettle();
      expect(controller.tankShiftM, closeTo(-0.05, 1e-9));
      expect(find.text('5 cm up'), findsOneWidget);
      tankSlider(tester).onChanged!(0.03);
      await tester.pumpAndSettle();
      expect(find.text('3 cm down'), findsOneWidget);
    });

    testWidgets('in inches with feet for depth', (tester) async {
      await pump(
        tester,
        at: withTank,
        units: const UnitFormatter(AppSettings(depthUnit: DepthUnit.feet)),
      );
      tankSlider(tester).onChanged!(-0.0508);
      await tester.pumpAndSettle();
      expect(find.text('2 in up'), findsOneWidget);
    });
  });

  group('what would level you (research B)', () {
    TrimScene rig(List<TrimElement> lead) => TrimScene(
      elements: [
        const TrimElement(
          id: 'tank',
          label: 'AL80',
          kind: TrimElementKind.tank,
          sinkKg: -1.4,
          spot: TrimSpot.backTank,
          valveSinkKg: 0.7,
        ),
        ...lead,
      ],
      modelNetKg: -1,
      liftSpot: TrimSpot.wing,
      body: TrimBody(heightCm: 175, bodyMassKg: 80),
      timestamp: 600,
      suitLiftKg: 7,
    );

    testWidgets('a feet-heavy rig is shown its fixes', (tester) async {
      await pump(
        tester,
        at: (_) => rig(const [
          TrimElement(
            id: 'belt',
            label: 'Belt',
            kind: TrimElementKind.lead,
            sinkKg: 8,
            spot: TrimSpot.waist,
          ),
          TrimElement(
            id: 'fins',
            label: 'Fins',
            kind: TrimElementKind.gear,
            sinkKg: 1.2,
            spot: TrimSpot.fins,
          ),
        ]),
      );
      expect(find.text('What would level you'), findsOneWidget);
      expect(find.textContaining('Then: '), findsWidgets);
    });

    testWidgets('a level rig is shown none', (tester) async {
      await pump(
        tester,
        at: (_) => rig(const [
          TrimElement(
            id: 'hips',
            label: 'Hips',
            kind: TrimElementKind.lead,
            sinkKg: 4,
            spot: TrimSpot.hipPockets,
          ),
          TrimElement(
            id: 'trim',
            label: 'Trim',
            kind: TrimElementKind.lead,
            sinkKg: 2,
            spot: TrimSpot.trimPockets,
          ),
        ]),
      );
      expect(find.text('What would level you'), findsNothing);
    });
  });

  testWidgets("Gear on this rig weighs a tank whole, valve included", (
    tester,
  ) async {
    await pump(
      tester,
      at: (t) => sceneAt(t).copyWith(
        elements: [
          ...sceneAt(t).elements,
          const TrimElement(
            id: 'tank',
            label: 'AL80',
            kind: TrimElementKind.tank,
            sinkKg: -1.5,
            spot: TrimSpot.backTank,
            valveSinkKg: 0.7,
          ),
        ],
      ),
    );
    expect(find.text('Floats ${metric.formatWeight(0.8)}'), findsOneWidget);
    expect(find.text('Floats ${metric.formatWeight(1.5)}'), findsNothing);
  });
}
