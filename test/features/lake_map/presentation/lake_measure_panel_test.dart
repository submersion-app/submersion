import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_measure_panel.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_profile_chart.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_spot_readout.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

void main() {
  const spot = LakeSpot(longitude: 9, latitude: 47, elevationMeters: -5);
  final chart = find.byKey(const ValueKey('lakeProfileChart'));

  /// A line of [stops] metres, sloping down 1 m every 10 m.
  LakeProfile slope(List<double> stops) => LakeProfile(
    stops: stops,
    samples: [
      for (var i = 0; i <= 20; i++)
        (distance: stops.last * i / 20, elevation: -stops.last * i / 200),
    ],
  );

  late LakeSceneTools tools;

  void measure(List<double> stops, {LakeProfile? profile}) {
    tools.measure.value = LakeMeasure([for (final _ in stops) spot]);
    tools.profile.value = profile ?? slope(stops);
  }

  Future<void> pump(
    WidgetTester tester, {
    bool folded = false,
    AppSettings settings = const AppSettings(),
    Size size = const Size(360, 640),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    tools = LakeSceneTools();
    addTearDown(tools.dispose);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          unitFormatterProvider.overrideWithValue(UnitFormatter(settings)),
        ],
        child: Align(
          alignment: Alignment.bottomCenter,
          child: LakeMeasurePanel(tools: tools, startsFolded: folded),
        ),
      ),
    );
  }

  testWidgets('shows nothing until someone measures', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('lakeMeasurePanel')), findsNothing);
    tools.startMeasuring(spot);
    await tester.pump();
    expect(find.text('Tap the terrain to set the next point'), findsOneWidget);
    expect(chart, findsNothing);
  });

  testWidgets('shows the distances and the greatest depth', (tester) async {
    await pump(tester);
    measure([0, 120, 300]);
    await tester.pump();
    expect(find.text('Horizontal: 300 m'), findsOneWidget);
    expect(find.text('Along the bottom: 301 m'), findsOneWidget);
    expect(find.text('Straight line: 301 m'), findsOneWidget);
    expect(find.textContaining('Depth difference'), findsNothing);
    expect(find.text('1–2: 120 m (121 m along the bottom)'), findsOneWidget);
    expect(find.text('2–3: 180 m (181 m along the bottom)'), findsOneWidget);
    expect(find.text('Greatest depth: 30.0m'), findsOneWidget);
    expect(chart, findsOneWidget);
  });

  testWidgets('long distances still tell the ways apart', (tester) async {
    await pump(tester);
    measure([0, 1234]);
    await tester.pump();
    expect(find.text('Horizontal: 1.23 km'), findsOneWidget);
    expect(find.text('Along the bottom: 1.24 km'), findsOneWidget);
  });

  testWidgets('in the diver\'s units', (tester) async {
    await pump(
      tester,
      settings: const AppSettings(
        depthUnit: DepthUnit.feet,
        distanceUnit: DistanceUnit.miles,
      ),
    );
    measure([0, 300]);
    await tester.pump();
    expect(find.text('Horizontal: 984 ft'), findsOneWidget);
    expect(find.text('Depth difference: 98.4ft'), findsOneWidget);
    expect(find.text('Greatest depth: 98.4ft'), findsOneWidget);
  });

  testWidgets('takes back the last point, all of them, and ends', (
    tester,
  ) async {
    await pump(tester);
    measure([0, 120, 300]);
    await tester.pump();
    await tester.tap(find.byTooltip('Remove the last point'));
    expect(tools.measure.value!.points, hasLength(2));
    await tester.tap(find.byTooltip('Remove all points'));
    await tester.pump();
    expect(tools.measure.value!.points, isEmpty);
    expect(find.text('Tap the terrain to set the first point'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(tools.measure.value, isNull);
    expect(find.byKey(const ValueKey('lakeMeasurePanel')), findsNothing);
  });

  testWidgets('the cross-section folds away', (tester) async {
    await pump(tester, folded: true);
    measure([0, 300]);
    await tester.pump();
    expect(chart, findsNothing);
    await tester.tap(find.byTooltip('Show the cross-section'));
    await tester.pump();
    expect(chart, findsOneWidget);
    await tester.tap(find.byTooltip('Hide the cross-section'));
    await tester.pump();
    expect(chart, findsNothing);
  });

  testWidgets('moving along the cross-section looks the spot up', (
    tester,
  ) async {
    await pump(tester);
    measure([0, 300]);
    await tester.pump();
    final box = tester.getRect(chart);
    await tester.tapAt(box.center);
    expect(tools.cursor.value, closeTo(150, 1));
    await tester.dragFrom(box.center, Offset(box.width, 0));
    expect(tools.cursor.value, 300);
    await tester.pump();
    final painter =
        tester.widget<CustomPaint>(chart).painter! as LakeProfilePainter;
    expect(painter.readOut, '300 m · 30.0m');
  });

  testWidgets('draws a filled triangle for two points, dashes for more', (
    tester,
  ) async {
    await pump(tester);
    measure([0, 300]);
    await tester.pump();
    final triangle = Path()
      ..addPolygon(const [
        Offset(1, 20),
        Offset(335, 20),
        Offset(335, 110),
      ], true);
    expect(
      find.byKey(const ValueKey('lakeProfileChart')),
      paints..something((method, arguments) {
        if (method != #drawPath) return false;
        final path = arguments.first as Path;
        final box = path.getBounds();
        return box == triangle.getBounds() &&
            path.contains(const Offset(300, 30)) &&
            !path.contains(const Offset(30, 90));
      }),
    );
    // Down to the second and the third point, none for two points.
    int dashes() {
      final canvas = TestRecordingCanvas();
      tester
          .widget<CustomPaint>(chart)
          .painter!
          .paint(canvas, const Size(336, 120));
      return canvas.invocations
          .where((i) => i.invocation.memberName == #drawLine)
          .map((i) => i.invocation.positionalArguments)
          .where((a) => (a[0] as Offset).dx == (a[1] as Offset).dx)
          .where((a) => ((a[1] as Offset).dy - (a[0] as Offset).dy) == 4)
          .length;
    }

    expect(dashes(), 0);
    measure([0, 150, 300]);
    await tester.pump();
    expect(dashes(), greaterThan(10));
  });

  testWidgets('fits short and long lines, gaps, land and large text', (
    tester,
  ) async {
    final gap = LakeProfile(
      stops: const [0, 50, 100],
      samples: [
        for (var i = 0; i <= 10; i++)
          (
            distance: i * 10.0,
            elevation: i > 3 && i < 7 ? null : 40 - i * 30.0,
          ),
      ],
    );
    const unknown = LakeProfile(
      stops: [0, 10],
      samples: [
        (distance: 0, elevation: null),
        (distance: 10, elevation: null),
      ],
    );
    for (final locale in const [Locale('en'), Locale('de'), Locale('ar')]) {
      for (final scale in [1.0, 2.0]) {
        await pump(
          tester,
          size: const Size(320, 640),
          textScale: scale,
          locale: locale,
        );
        for (final profile in [
          slope([0, 0]),
          slope([0, 0.4]),
          slope([0, 48000]),
          slope([for (var i = 0; i < 60; i++) i * 20.0]),
          gap,
          unknown,
        ]) {
          measure(profile.stops, profile: profile);
          tools.cursor.value = profile.length / 2;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$locale $scale');
        }
      }
    }
  });

  testWidgets('leaves the scene its room on a phone held sideways', (
    tester,
  ) async {
    for (final (size, scale) in [
      (const Size(640, 224), 1.0),
      (const Size(640, 150), 2.0),
      (const Size(360, 300), 2.0),
      (const Size(1400, 900), 1.0),
    ]) {
      await pump(tester, size: size, textScale: scale);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            unitFormatterProvider.overrideWithValue(
              const UnitFormatter(AppSettings()),
            ),
          ],
          child: LakeMeasureFrame(
            key: ValueKey(size),
            tools: tools,
            scene: const ColoredBox(key: ValueKey('scene'), color: Colors.blue),
          ),
        ),
      );
      final whole = tester.getSize(find.byKey(const ValueKey('scene'))).height;
      measure([0, 120, 300]);
      await tester.pump();
      final low = size.height < 400;
      expect(chart, low ? findsNothing : findsOneWidget, reason: '$size');
      if (low) {
        final unfold = find.byTooltip('Show the cross-section');
        await tester.ensureVisible(unfold);
        await tester.tap(unfold);
        await tester.pump();
      }
      expect(tester.takeException(), isNull, reason: '$size');
      expect(
        tester.getSize(find.byKey(const ValueKey('scene'))).height,
        greaterThanOrEqualTo(whole * 0.39),
        reason: '$size',
      );
    }
  });

  test('the scale spans land and bed, and a flat bed stays flat', () {
    LakeProfile of(List<double?> heights) => LakeProfile(
      stops: const [0, 10],
      samples: [
        for (final (i, h) in heights.indexed)
          (distance: i.toDouble(), elevation: h),
      ],
    );
    final wall = LakeProfileScale(of([12, null, -40]));
    expect((wall.top, wall.bottom), (12, -40));
    expect(wall.share(-40), 1);
    final flat = LakeProfileScale(of([-0.5, -0.6]));
    expect((flat.top, flat.bottom), (0, -5));
    final mountain = LakeProfileScale(of([300, -40]));
    expect((mountain.top, mountain.bottom), (16, -40));
    final ashore = LakeProfileScale(of([-1, 50, 60, 70, 80, 90]));
    expect((ashore.top, ashore.bottom), (90, -5));
    final hill = LakeProfileScale(of([30, 50]));
    expect((hill.top, hill.bottom), (50, 0));
    final unknown = LakeProfileScale(of([null]));
    expect((unknown.top, unknown.bottom), (0, -5));
  });

  testWidgets('the depth display starts a measurement', (tester) async {
    var started = 0;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings()),
          ),
        ],
        child: LakeSpotReadout(
          spot: spot,
          onClose: () {},
          onMeasure: () => started++,
        ),
      ),
    );
    await tester.tap(find.text('Measure from here'));
    expect(started, 1);
  });
}
