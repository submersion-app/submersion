import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_tracker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_compass.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_spot_readout.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

void main() {
  const english = Locale('en');
  const bed = LakeSpot(longitude: 9.05, latitude: 47.05, elevationMeters: -30);
  const shore = LakeSpot(longitude: 9.05, latitude: 47.05, elevationMeters: 30);

  Widget app(Widget child, {AppSettings settings = const AppSettings()}) =>
      testApp(
        locale: english,
        overrides: [
          unitFormatterProvider.overrideWithValue(UnitFormatter(settings)),
        ],
        child: child,
      );

  testWidgets('shows depth and coordinates in the diver\'s units', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const LakeSpotReadout(spot: bed),
        settings: const AppSettings(depthUnit: DepthUnit.feet),
      ),
    );
    expect(find.text('98.4ft'), findsOneWidget);
    expect(find.textContaining('47.05'), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('says how far land is above the water', (tester) async {
    await tester.pumpWidget(app(const LakeSpotReadout(spot: shore)));
    expect(find.textContaining('above the water'), findsOneWidget);
  });

  group('over the scene', () {
    late ValueNotifier<LakeSpot?> spot;
    late LakeSpotTracker spots;

    Future<void> pump(
      WidgetTester tester, {
      double textScale = 1,
      TextDirection direction = TextDirection.ltr,
      double width = 320,
    }) async {
      spot = ValueNotifier(bed);
      spots = LakeSpotTracker(
        frame: LocalFrame(9.05, 47.05),
        exaggeration: 1,
        groundOf: (_, _) => null,
        spot: spot,
        reading: LakeSpotReading(),
      );
      addTearDown(spot.dispose);
      addTearDown(spots.dispose);
      await tester.pumpWidget(
        app(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Center(
              child: SizedBox(
                width: width,
                height: 400,
                child: Directionality(
                  textDirection: direction,
                  child: LakeSpotLayer(
                    spots: spots,
                    builder: (_, spot, onClose) =>
                        LakeSpotReadout(spot: spot, onClose: onClose),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('stays inside the view wherever the spot is', (tester) async {
      for (final scale in [1.0, 2.0]) {
        await pump(tester, textScale: scale);
        final view = tester.getRect(find.byType(LakeSpotLayer));
        for (final at in const [
          Offset(2, 2),
          Offset(318, 2),
          Offset(2, 398),
          Offset(318, 398),
          Offset(160, 200),
        ]) {
          spots.pinned.value = (spot: bed, at: at);
          await tester.pump();
          final box = tester.getRect(find.byType(LakeSpotReadout));
          expect(view.expandToInclude(box), view, reason: '$at at $scale');
          expect(
            tester.getCenter(find.byKey(const ValueKey('lakeSpotDot'))),
            offsetMoreOrLessEquals(view.topLeft + at),
          );
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('keeps clear of the buttons at the top', (tester) async {
      await pump(tester);
      final view = tester.getRect(find.byType(LakeSpotLayer));
      for (final y in [60.0, 100.0, 130.0, 160.0]) {
        spots.pinned.value = (spot: bed, at: Offset(160, y));
        await tester.pump();
        final box = tester.getRect(find.byType(LakeSpotReadout));
        expect(box.top - view.top, greaterThanOrEqualTo(72), reason: '$y');
      }
    });

    testWidgets('keeps clear of the compass', (tester) async {
      for (final scale in [1.0, 2.0]) {
        await pump(tester, textScale: scale);
        final view = tester.getRect(find.byType(LakeSpotLayer));
        for (final at in const [Offset(40, 370), Offset(10, 300)]) {
          spots.pinned.value = (spot: bed, at: at);
          await tester.pump();
          final box = tester.getRect(find.byType(LakeSpotReadout));
          final compass = Rect.fromLTWH(
            view.left + 8,
            view.bottom - 8 - 48 - 4 - LakeCompass.size,
            LakeCompass.size,
            LakeCompass.size,
          );
          expect(box.overlaps(compass), isFalse, reason: '$at at $scale');
        }
      }
    });

    testWidgets('keeps clear of it where the text runs right to left', (
      tester,
    ) async {
      for (final scale in [1.0, 2.0]) {
        await pump(
          tester,
          textScale: scale,
          direction: TextDirection.rtl,
          width: 600,
        );
        final view = tester.getRect(find.byType(LakeSpotLayer));
        for (final at in const [Offset(560, 370), Offset(590, 300)]) {
          spots.pinned.value = (spot: bed, at: at);
          await tester.pump();
          final box = tester.getRect(find.byType(LakeSpotReadout));
          final compass = Rect.fromLTWH(
            view.right - 8 - LakeCompass.size,
            view.bottom - 8 - 48 - 4 - LakeCompass.size,
            LakeCompass.size,
            LakeCompass.size,
          );
          expect(box.overlaps(compass), isFalse, reason: '$at at $scale');
          expect(view.expandToInclude(box), view, reason: '$at at $scale');
        }
      }
      // The bottom left is free there: nothing to move aside for.
      await pump(tester, direction: TextDirection.rtl, width: 600);
      spots.pinned.value = (spot: bed, at: const Offset(2, 398));
      await tester.pump();
      final view = tester.getRect(find.byType(LakeSpotLayer));
      final box = tester.getRect(find.byType(LakeSpotReadout));
      expect(box.left - view.left, 8);
    });

    testWidgets('the close button removes the spot', (tester) async {
      await pump(tester);
      spots.pinned.value = (spot: bed, at: const Offset(160, 200));
      await tester.pump();
      await tester.tap(find.byTooltip('Close the depth display'));
      expect(spot.value, isNull);
    });

    testWidgets('the one under the pointer has no button', (tester) async {
      await pump(tester);
      spots.hovered.value = (spot: bed, at: const Offset(160, 200));
      await tester.pump();
      expect(find.byType(LakeSpotReadout), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byKey(const ValueKey('lakeSpotDot')), findsNothing);
    });
  });

  group('the compass', () {
    testWidgets('turns the view north when tapped', (tester) async {
      final heading = ValueNotifier<LakeHeading?>(null);
      addTearDown(heading.dispose);
      var taps = 0;
      await tester.pumpWidget(
        app(
          Center(
            child: LakeCompass(heading: heading, onTap: () => taps++),
          ),
        ),
      );
      final rose = find.byKey(const ValueKey('lakeCompassRose'));
      expect(rose, findsNothing, reason: 'no camera yet');
      heading.value = const LakeHeading(bearing: 1, tilt: 0.5);
      await tester.pump();
      await tester.tap(rose);
      expect(taps, 1);
      expect(
        find.bySemanticsLabel('Reset map orientation to north'),
        findsOneWidget,
      );
    });

    testWidgets('is only a sign in the chart', (tester) async {
      final heading = ValueNotifier<LakeHeading?>(
        const LakeHeading(bearing: 0, tilt: 1.5),
      );
      addTearDown(heading.dispose);
      await tester.pumpWidget(
        app(Center(child: LakeCompass(heading: heading))),
      );
      expect(find.byKey(const ValueKey('lakeCompassRose')), findsOneWidget);
      expect(find.byType(GestureDetector), findsNothing);
    });
  });
}
