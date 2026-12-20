import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_depth_season_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'species_picture_test_support.dart';

const _months = [3, 0, 1, 0, 0, 0, 7, 2, 0, 0, 0, 1];

void main() {
  testWidgets('dots from photo depths in feet for an imperial diver', (
    tester,
  ) async {
    await pumpPictures(
      tester,
      const SpeciesDepthSeasonSection(
        photoDepths: [6, 12],
        minDiveDepth: 10,
        maxDiveDepth: 30,
        monthCounts: _months,
      ),
      extra: [
        unitFormatterProvider.overrideWithValue(
          const UnitFormatter(AppSettings(depthUnit: DepthUnit.feet)),
        ),
      ],
    );
    expect(find.text('Photo depths'), findsOneWidget);
    expect(find.text('20ft'), findsOneWidget);
    expect(find.text('39ft'), findsOneWidget);
  });

  testWidgets('falls back to the dive max depth band with its label', (
    tester,
  ) async {
    await pumpPictures(
      tester,
      const SpeciesDepthSeasonSection(
        photoDepths: [],
        minDiveDepth: 18,
        maxDiveDepth: 29.7,
        monthCounts: _months,
      ),
    );
    expect(find.text('Dive max depth'), findsOneWidget);
    expect(find.text('18m'), findsOneWidget);
    expect(find.text('30m'), findsOneWidget);
  });

  testWidgets('twelve bars with the counts', (tester) async {
    await pumpPictures(
      tester,
      const SpeciesDepthSeasonSection(photoDepths: [], monthCounts: _months),
    );
    final chart = tester.widget<BarChart>(find.byType(BarChart));
    expect(chart.data.barGroups, hasLength(12));
    expect(chart.data.barGroups.map((g) => g.barRods.single.toY), [
      for (final m in _months) m.toDouble(),
    ]);
  });

  testWidgets('a short chart under a small title, one step below the last', (
    tester,
  ) async {
    await pumpPictures(
      tester,
      const SpeciesDepthSeasonSection(
        photoDepths: [6, 12],
        monthCounts: _months,
      ),
    );
    final section = tester.getRect(find.byType(SpeciesDepthSeasonSection));
    final title = tester.getRect(find.text('Depth and season'));
    expect(title.top - section.top, Spacing.s16);
    expect(section.height, lessThanOrEqualTo(170));
  });

  testWidgets('a phone at 200% text fits the depth band', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPictures(
      tester,
      const MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SingleChildScrollView(
          child: SpeciesDepthSeasonSection(
            photoDepths: [6, 12, 18],
            monthCounts: _months,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android nonlinear 200% text fits the depth band too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPictures(
      tester,
      const MediaQuery(
        data: MediaQueryData(textScaler: _NonLinearDouble()),
        child: SingleChildScrollView(
          child: SpeciesDepthSeasonSection(
            photoDepths: [6, 12, 18],
            monthCounts: _months,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden when no month has a dive', (tester) async {
    await pumpPictures(
      tester,
      const SpeciesDepthSeasonSection(
        photoDepths: [],
        monthCounts: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      ),
    );
    expect(find.byType(BarChart), findsNothing);
  });
}

/// Android 14's nonlinear font scaling at 200%: text sizes double, while
/// sizes far above any text size are hardly enlarged.
class _NonLinearDouble extends TextScaler {
  const _NonLinearDouble();

  @override
  double scale(double fontSize) => fontSize < 100 ? fontSize * 2 : fontSize;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 2;
}
