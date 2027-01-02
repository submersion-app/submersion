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
    expect(find.text('1–2: 120 m (121 m along the bottom)'), findsOneWidget);
    expect(find.text('2–3: 180 m (181 m along the bottom)'), findsOneWidget);
    expect(find.text('Greatest depth: 30.0m'), findsOneWidget);
    expect(chart, findsOneWidget);
  });

  LakeSpot at(double longitude, double latitude) =>
      LakeSpot(longitude: longitude, latitude: latitude, elevationMeters: -5);

  testWidgets('says where a single section heads', (tester) async {
    for (final (locale, text) in const [
      (Locale('en'), 'Heading: 090° E (true north)'),
      (Locale('de'), 'Kurs: 090° O (geografisch Nord)'),
    ]) {
      await pump(tester, locale: locale);
      tools.measure.value = LakeMeasure([at(9, 47), at(9.01, 47)]);
      tools.profile.value = slope([0, 300]);
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('says where each of several sections heads', (tester) async {
    await pump(tester);
    tools.measure.value = LakeMeasure([
      at(9, 47),
      at(9, 47.01),
      at(9, 47.01),
      at(9, 47),
    ]);
    tools.profile.value = slope([0, 90, 210, 300]);
    await tester.pump();
    expect(find.text('Headings from true north'), findsOneWidget);
    expect(
      find.text('1–2: 000° N · 90 m (90 m along the bottom)'),
      findsOneWidget,
    );
    // Two points on the same place: no heading.
    expect(find.text('2–3: 120 m (121 m along the bottom)'), findsOneWidget);
    expect(
      find.text('3–4: 180° S · 90 m (90 m along the bottom)'),
      findsOneWidget,
    );
  });

  testWidgets('the headings come first, where a phone shows them', (
    tester,
  ) async {
    for (final locale in const [Locale('en'), Locale('de')]) {
      await pump(tester, locale: locale);
      tools.measure.value = LakeMeasure([at(9, 47), at(9, 47.01), at(9, 47)]);
      tools.profile.value = slope([0, 90, 300]);
      await tester.pump();
      double left(Pattern text) =>
          tester.getTopLeft(find.textContaining(text)).dx;
      final note = left(RegExp('true north|geografisch Nord'));
      expect(note, lessThan(20), reason: 'at the edge of the panel');
      expect(left('1–2: 000° N'), greaterThan(note));
      expect(left('2–3: 180° S'), greaterThan(left('1–2: 000° N')));
    }
  });

  testWidgets('a low view shows the headings with the cross-section folded', (
    tester,
  ) async {
    const size = Size(360, 400);
    await pump(tester, size: size);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings()),
          ),
        ],
        child: LakeMeasureFrame(
          tools: tools,
          scene: const ColoredBox(color: Colors.blue),
        ),
      ),
    );
    void inView(Pattern text) {
      final rect = tester.getRect(find.textContaining(text));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(size.height));
      expect(rect.left, lessThan(20));
    }

    tools.measure.value = LakeMeasure([at(9, 47), at(9.01, 47)]);
    tools.profile.value = slope([0, 300]);
    await tester.pump();
    expect(chart, findsNothing);
    inView('Heading: 090° E (true north)');

    tools.measure.value = LakeMeasure([at(9, 47), at(9, 47.01), at(9, 47)]);
    tools.profile.value = slope([0, 90, 300]);
    await tester.pump();
    expect(chart, findsNothing);
    inView('Headings from true north');
    expect(find.textContaining('1–2: 000° N'), findsOneWidget);
    expect(find.textContaining('2–3: 180° S'), findsOneWidget);
  });

  testWidgets('the greatest depth is in view however many points there are', (
    tester,
  ) async {
    final depth = find.textContaining(RegExp('Greatest depth|Größte Tiefe'));
    for (final locale in const [Locale('en'), Locale('de')]) {
      for (final folded in [false, true]) {
        await pump(tester, locale: locale, folded: folded);
        measure([for (var i = 0; i <= 15; i++) i * 2.0]);
        await tester.pump();
        // The cross-section labels its edge 5m even where the line is
        // shallower, so the exact depth must not scroll out of view.
        expect(find.textContaining(': 3.0m'), findsOneWidget);
        final rect = tester.getRect(depth);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360));
        expect(rect.bottom, lessThanOrEqualTo(640));
        expect(
          rect.bottom,
          lessThanOrEqualTo(tester.getRect(find.textContaining('1–2: ')).top),
          reason: 'above the line that scrolls',
        );
      }
    }
  });

  testWidgets('a line on land has no greatest depth', (tester) async {
    await pump(tester);
    measure(
      const [0, 300],
      profile: const LakeProfile(
        stops: [0, 300],
        samples: [(distance: 0, elevation: 4), (distance: 300, elevation: 9)],
      ),
    );
    await tester.pump();
    expect(find.text('Horizontal: 300 m'), findsOneWidget);
    expect(find.textContaining('Greatest depth'), findsNothing);
  });

  testWidgets('points on one place have no heading at all', (tester) async {
    await pump(tester);
    for (final stops in const [
      [0.0, 300.0],
      [0.0, 100.0, 300.0],
    ]) {
      measure(stops);
      await tester.pump();
      expect(find.textContaining('Heading'), findsNothing);
    }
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
    expect(find.bySemanticsLabel(RegExp('Depth difference: 98.4ft')), findsOne);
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

  testWidgets('says how far, how deep and how long each section is', (
    tester,
  ) async {
    await pump(tester);
    measure(
      const [0, 120, 300],
      profile: const LakeProfile(
        stops: [0, 120, 300],
        samples: [
          (distance: 0, elevation: -50),
          (distance: 120, elevation: -80),
          (distance: 300, elevation: -30),
        ],
      ),
    );
    await tester.pump();
    final painter =
        tester.widget<CustomPaint>(chart).painter! as LakeProfilePainter;
    expect(painter.labels, [
      (level: '120 m', straight: '124 m', drop: '1–2: ↓ 30.0m'),
      (level: '180 m', straight: '187 m', drop: '1–3: ↑ 20.0m'),
    ]);
  });

  testWidgets('the buttons are beside the distances on a phone', (
    tester,
  ) async {
    for (final (scale, beside) in [(1.0, true), (2.0, false)]) {
      await pump(tester, textScale: scale, locale: const Locale('de'));
      measure([0, 300]);
      await tester.pump();
      final text = tester.getRect(find.textContaining('Horizontal'));
      final undo = tester.getRect(find.byIcon(Icons.undo));
      expect(undo.left > text.right, beside, reason: '$scale');
      expect(undo.top > text.bottom, !beside, reason: '$scale');
    }
  });

  testWidgets('a tap on a number offers to remove that point', (tester) async {
    await pump(tester);
    LakeSpot at(double lon) =>
        LakeSpot(longitude: lon, latitude: 47, elevationMeters: -5);
    tools.measure.value = LakeMeasure([at(1), at(2), at(3)]);
    tools.profile.value = slope([0, 150, 300]);
    await tester.pump();
    final number = tester.getRect(chart).topCenter + const Offset(3, 8);
    await tester.tapAt(number);
    await tester.pumpAndSettle();
    expect(tools.measure.value!.points, hasLength(3), reason: 'asks first');
    expect(tools.cursor.value, 150);
    await tester.tap(find.text('Remove point 2'));
    await tester.pumpAndSettle();
    expect(tools.measure.value, LakeMeasure([at(1), at(3)]));
  });

  testWidgets('a number offers the points hidden behind it as well', (
    tester,
  ) async {
    await pump(tester, size: const Size(344, 640));
    // 320 pixels for 500 m: the second and third number have no room.
    measure([0, 10, 20, 500]);
    await tester.pump();
    final at = tester.getRect(chart);
    expect(LakeProfilePainter.badges(tools.profile.value, at.width), [
      (0, 8.0),
      (3, at.width - 8),
    ]);
    await tester.tapAt(at.topLeft + const Offset(8, 8));
    await tester.pumpAndSettle();
    for (final n in [1, 2, 3]) {
      expect(find.text('Remove point $n'), findsOneWidget);
    }
    expect(find.text('Remove point 4'), findsNothing);
    final points = [
      for (final e in [1.0, 2.0, 3.0, 4.0])
        LakeSpot(longitude: 9, latitude: 47, elevationMeters: e),
    ];
    tools.measure.value = LakeMeasure(points);
    await tester.tap(find.text('Remove point 2'));
    await tester.pumpAndSettle();
    expect(tools.measure.value!.points, [points[0], points[2], points[3]]);
  });

  testWidgets('works out the ways along the bottom once per build', (
    tester,
  ) async {
    await pump(tester);
    final profile = _CountingProfile(slope([0, 100, 200, 300, 400]));
    measure(profile.stops, profile: profile);
    await tester.pump();
    expect(find.textContaining('4–5: '), findsOneWidget);
    expect(profile.asked, 1);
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
        Offset(335, 130),
      ], true);
    expect(
      find.byKey(const ValueKey('lakeProfileChart')),
      paints..something((method, arguments) {
        if (method != #drawPath) return false;
        final path = arguments.first as Path;
        final box = path.getBounds();
        return box == triangle.getBounds() &&
            path.contains(const Offset(300, 30)) &&
            !path.contains(const Offset(30, 110));
      }),
    );
    // Down to the second and the third point, none for two points.
    int dashes() {
      final canvas = TestRecordingCanvas();
      tester
          .widget<CustomPaint>(chart)
          .painter!
          .paint(canvas, const Size(336, 140));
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

/// Counts how often the ways along the bottom are worked out.
// ignore: must_be_immutable
class _CountingProfile extends LakeProfile {
  _CountingProfile(LakeProfile profile)
    : super(stops: profile.stops, samples: profile.samples);

  int asked = 0;

  @override
  List<double?> get bedSections {
    asked++;
    return super.bedSections;
  }
}
