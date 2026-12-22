import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_trend_rules.dart';
import 'package:submersion/features/dashboard/presentation/panels/activity_calendar_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/depth_mix_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/distribution_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/dives_per_month_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/ranking_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/sac_trend_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_share_ring.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/presentation/widgets/depth_pie_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'panel_harness.dart';

DiveStatistics _stats({
  List<DepthRangeStat> depths = const [],
  List<TopSiteStat> sites = const [],
}) => DiveStatistics(
  totalDives: 10,
  totalTimeSeconds: 36000,
  maxDepth: 40,
  avgMaxDepth: 20,
  totalSites: 3,
  depthDistribution: depths,
  topSites: sites,
);

final _depths = [
  DepthRangeStat(label: '0-10', minDepth: 0, maxDepth: 10, count: 3),
  DepthRangeStat(label: '10-20', minDepth: 10, maxDepth: 20, count: 8),
  DepthRangeStat(label: '20-30', minDepth: 20, maxDepth: 30, count: 5),
  DepthRangeStat(label: '30-40', minDepth: 30, maxDepth: 40, count: 0),
  DepthRangeStat(label: '40-50', minDepth: 40, maxDepth: 50, count: 0),
];

void main() {
  group('activity calendar', () {
    testWidgets('sums dives and dive days, and opens the log', (tester) async {
      final nav = await pumpPanel(
        tester,
        const ActivityCalendarPanel(),
        width: 800,
        overrides: [
          homeActivityDaysProvider.overrideWith(
            (ref) async => {DateTime(2026, 3, 4): 2, DateTime(2026, 6, 1): 1},
          ),
        ],
      );
      expect(find.text('3 dives · 2 days · 2 of 12 months'), findsOneWidget);
      await tester.tap(find.byType(ActivityCalendarPanel));
      await tester.pumpAndSettle();
      expect(nav.location, '/dives');
    });

    testWidgets('says no count to a screen reader while loading', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const ActivityCalendarPanel(),
        width: 800,
        overrides: [
          homeActivityDaysProvider.overrideWith(
            (ref) => Completer<Map<DateTime, int>>().future,
          ),
        ],
      );
      expect(find.bySemanticsLabel('Activity, 12 months'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('never counts more active months than the window shows', (
      tester,
    ) async {
      // A dive in every calendar month the window touches: the window
      // starts the day after today a year back, so it spans 13 of them.
      final now = DateTime.now();
      await pumpPanel(
        tester,
        const ActivityCalendarPanel(),
        width: 800,
        overrides: [
          homeActivityDaysProvider.overrideWith(
            (ref) async => {
              for (var m = 0; m <= 12; m++)
                // The oldest on the last day of its month, inside the
                // window whenever today is not the month's last day.
                m == 12
                        ? DateTime(now.year, now.month - 11, 0)
                        : DateTime(now.year, now.month - m, 1):
                    1,
              DateTime(now.year, now.month, now.day): 1,
            },
          ),
        ],
      );
      expect(find.textContaining('13 of 12'), findsNothing);
      expect(find.textContaining('12 of 12 months'), findsOneWidget);
    });

    testWidgets('a phone shows six months', (tester) async {
      await pumpPanel(
        tester,
        const ActivityCalendarPanel(),
        width: 390,
        overrides: [homeActivityDaysProvider.overrideWith((ref) async => {})],
      );
      expect(find.text('Activity, 6 months'), findsOneWidget);
    });
  });

  group('dives per month', () {
    testWidgets('shows a bar per month', (tester) async {
      await pumpPanel(
        tester,
        const DivesPerMonthPanel(),
        overrides: [
          homeMonthlyDivesProvider.overrideWith(
            (ref) async => [
              for (var m = 1; m <= 12; m++) MonthCount(2026, m, m % 3),
            ],
          ),
        ],
      );
      expect(find.text('Dives per month'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('heads the bars with the total and the busiest month', (
      tester,
    ) async {
      final counts = [3, 5, 2, 4, 1, 3, 6, 2, 4, 1, 0, 0];
      await pumpPanel(
        tester,
        const DivesPerMonthPanel(),
        width: 600,
        overrides: [
          homeMonthlyDivesProvider.overrideWith(
            (ref) async => [
              for (var m = 1; m <= 12; m++) MonthCount(2026, m, counts[m - 1]),
            ],
          ),
        ],
      );
      expect(
        find.text('31 in the last 12 months · busiest Jul, 6'),
        findsOneWidget,
      );
      // Over the bars at the panel's full width, not squeezed beside the
      // title.
      expect(
        tester
            .getRect(find.text('31 in the last 12 months · busiest Jul, 6'))
            .bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(HomeBars)).top),
      );
    });

    testWidgets('one active month names no busiest month', (tester) async {
      await pumpPanel(
        tester,
        const DivesPerMonthPanel(),
        overrides: [
          homeMonthlyDivesProvider.overrideWith(
            (ref) async => [
              for (var m = 1; m <= 12; m++) MonthCount(2026, m, m == 3 ? 4 : 0),
            ],
          ),
        ],
      );
      expect(find.text('4 in the last 12 months'), findsOneWidget);
    });

    testWidgets('month labels stay distinct where names share a first '
        'character', (tester) async {
      // Chinese abbreviations are 1月 to 12月: a first character would
      // label October, November and December all "1".
      await pumpPanel(
        tester,
        const DivesPerMonthPanel(),
        locale: const Locale('zh'),
        overrides: [
          homeMonthlyDivesProvider.overrideWith(
            (ref) async => [
              for (var m = 1; m <= 12; m++) MonthCount(2026, m, 1),
            ],
          ),
        ],
      );
      expect(find.text('10'), findsOneWidget);
      expect(find.text('11'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });
  });

  testWidgets('dives per month says no total while loading', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPanel(
      tester,
      const DivesPerMonthPanel(),
      overrides: [
        homeMonthlyDivesProvider.overrideWith(
          (ref) => Completer<List<MonthCount>>().future,
        ),
      ],
    );
    expect(find.bySemanticsLabel('Dives per month'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('dives per month with no dives in the year says so', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const DivesPerMonthPanel(),
      overrides: [
        homeMonthlyDivesProvider.overrideWith(
          (ref) async => [for (var m = 1; m <= 12; m++) MonthCount(2026, m, 0)],
        ),
      ],
    );
    expect(find.text('No dives yet'), findsOneWidget);
  });

  group('SAC trend', () {
    testWidgets('one point renders without error', (tester) async {
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        overrides: [
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              TrendDataPoint(date: DateTime(2026), value: 14, label: ''),
            ],
          ),
        ],
      );
      expect(find.text('RMV trend'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('heads the line with its average and the change', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        width: 500,
        overrides: [
          homeSacLaneProvider.overrideWithValue(GasConsumptionLane.rmv),
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              for (var i = 0; i < 10; i++)
                TrendDataPoint(
                  date: DateTime(2026, 1, 1 + i),
                  value: i < 5 ? 16 : 14,
                ),
            ],
          ),
        ],
      );
      expect(find.textContaining(RegExp(r'^avg 15.* · -2')), findsOneWidget);
    });

    testWidgets('a screen reader hears the average in the header', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        width: 500,
        overrides: [
          homeSacLaneProvider.overrideWithValue(GasConsumptionLane.rmv),
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              for (var i = 0; i < 10; i++)
                TrendDataPoint(date: DateTime(2026, 1, 1 + i), value: 15),
            ],
          ),
        ],
      );
      expect(find.bySemanticsLabel(RegExp(r'^avg 15')), findsOneWidget);
      // The title is in the panel's own label, not spoken twice.
      expect(find.bySemanticsLabel('RMV trend'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a change that rounds to nothing is left out', (tester) async {
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        width: 500,
        overrides: [
          homeSacLaneProvider.overrideWithValue(GasConsumptionLane.rmv),
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              for (var i = 0; i < 10; i++)
                TrendDataPoint(
                  date: DateTime(2026, 1, 1 + i),
                  value: i < 5 ? 15.0 : 15.01,
                ),
            ],
          ),
        ],
      );
      expect(find.textContaining(RegExp(r'^avg 15')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^avg 15.* · ')), findsNothing);
    });

    testWidgets('nine points give an average and no change', (tester) async {
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        width: 500,
        overrides: [
          homeSacLaneProvider.overrideWithValue(GasConsumptionLane.rmv),
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              for (var i = 0; i < 9; i++)
                TrendDataPoint(date: DateTime(2026, 1, 1 + i), value: 15),
            ],
          ),
        ],
      );
      expect(find.textContaining(RegExp(r'^avg 15')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^avg 15.* · ')), findsNothing);
    });

    testWidgets('no gas data says so', (tester) async {
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        overrides: [homeSacSeriesProvider.overrideWith((ref) async => [])],
      );
      expect(find.text('No dives with gas data yet'), findsOneWidget);
    });

    testWidgets("reads the latest value in the diver's unit", (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const SacTrendPanel(),
        settings: const AppSettings(volumeUnit: VolumeUnit.cubicFeet),
        overrides: [
          homeSacSeriesProvider.overrideWith(
            (ref) async => [
              TrendDataPoint(date: DateTime(2026), value: 14),
              TrendDataPoint(date: DateTime(2026, 2), value: 16),
            ],
          ),
        ],
      );
      expect(find.bySemanticsLabel('RMV trend, 0.57 cuft/min'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('depth mix', () {
    testWidgets('trims empty deep bands and opens Insights', (tester) async {
      final nav = await pumpPanel(
        tester,
        const DepthMixPanel(),
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(depths: _depths),
          ),
        ],
      );
      // The band edges are labelled, the deepest with the unit.
      expect(find.text('20'), findsOneWidget);
      expect(find.text('30m'), findsOneWidget);
      expect(find.text('40'), findsNothing);
      expect(find.text('50m'), findsNothing);
      // Each band carries its count, and the header names the busiest.
      expect(find.text('8'), findsOneWidget);
      expect(find.textContaining('Most: 10-20'), findsOneWidget);
      await tester.tap(find.byType(DepthMixPanel));
      await tester.pumpAndSettle();
      expect(nav.location, '/insights');
    });

    testWidgets('reads its bands and counts to a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const DepthMixPanel(),
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(depths: _depths),
          ),
        ],
      );
      // The bars are the panel's only numbers, so the label carries them.
      expect(
        find.bySemanticsLabel(RegExp(r'^Depth mix, .*10-20.*: 8')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('a phone half-width panel with thousands of dives shows no '
        'cut-off counts', (tester) async {
      await pumpPanel(
        tester,
        const DepthMixPanel(),
        width: 160,
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(
              depths: [
                for (var i = 0; i < 7; i++)
                  DepthRangeStat(
                    label: '${i * 10}-${i * 10 + 10}',
                    minDepth: i * 10,
                    maxDepth: i * 10 + 10,
                    count: 4512 - i * 600,
                  ),
              ],
            ),
          ),
        ],
      );
      expect(find.text('4512'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // Issue #5817: a log reaching 110 m gave each of its eleven bands a
    // label as wide as its bar, and "100-110m" was cut off on a desktop
    // panel and every label on a phone.
    for (final (name, width, unit) in [
      ('phone', 160.0, DepthUnit.meters),
      ('desktop', 450.0, DepthUnit.meters),
      ('phone in feet', 160.0, DepthUnit.feet),
    ]) {
      testWidgets('a deep log labels its bands whole on a $name', (
        tester,
      ) async {
        await pumpPanel(
          tester,
          const DepthMixPanel(),
          width: width,
          settings: AppSettings(depthUnit: unit),
          overrides: [
            diveStatisticsProvider.overrideWith(
              (ref) async => _stats(
                depths: [
                  for (var i = 0; i < 11; i++)
                    DepthRangeStat(
                      label: '${i * 10}-${i * 10 + 10}',
                      minDepth: i * 10,
                      maxDepth: i * 10 + 10,
                      count: i == 9 ? 1 : 12 - i,
                    ),
                ],
              ),
            ),
          ],
        );
        final bars = find.byType(HomeBars);
        final barsRect = tester.getRect(bars);
        final labels = find.descendant(
          of: bars,
          matching: find.byType(RichText),
        );
        expect(labels, findsWidgets);
        final rects = <Rect>[];
        for (final element in labels.evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse);
          final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
          expect(rect.left, greaterThanOrEqualTo(barsRect.left - 0.5));
          expect(rect.right, lessThanOrEqualTo(barsRect.right + 0.5));
          rects.add(rect);
        }
        // No two labels on one row overlap.
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            if ((rects[i].top - rects[j].top).abs() > 1) continue;
            expect(rects[i].overlaps(rects[j]), isFalse);
          }
        }
        expect(find.text('0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    test('band edges read in the diver\'s unit, an open end unlabelled', () {
      final bands = [
        DepthRangeStat(label: '0-10', minDepth: 0, maxDepth: 10, count: 1),
        DepthRangeStat(label: '10-20', minDepth: 10, maxDepth: 20, count: 1),
      ];
      const metres = UnitFormatter(AppSettings());
      const feet = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));
      expect(depthBandEdgeLabels(bands, metres), ['0', '10', '20']);
      expect(depthBandEdgeLabels(bands, feet), ['0', '33', '66']);
      final open = [
        ...bands,
        DepthRangeStat(
          label: '20m+',
          minDepth: 20,
          maxDepth: 20,
          count: 1,
          openEnded: true,
        ),
      ];
      expect(depthBandEdgeLabels(open, metres), ['0', '10', '20', '']);
      expect(depthBandEdgeLabels(const [], metres), isEmpty);
    });

    testWidgets('labels bands in feet for an imperial diver', (tester) async {
      await pumpPanel(
        tester,
        const DepthMixPanel(),
        settings: const AppSettings(depthUnit: DepthUnit.feet),
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(depths: _depths),
          ),
        ],
      );
      expect(find.textContaining('ft'), findsWidgets);
      expect(find.textContaining(RegExp(r'^Most: .*ft')), findsOneWidget);
    });

    // Shallow to deep in the Insights depth chart's colours. On a dark
    // theme the ramp starts at its lightest, as Insights does; on a light
    // one it starts at the mid shades, whose lightest bar still stands at
    // about 3:1 against the panel.
    for (final (brightness, first) in [
      (Brightness.dark, 0),
      (Brightness.light, 5),
    ]) {
      testWidgets('colours each band shallow to deep (${brightness.name})', (
        tester,
      ) async {
        await pumpPanel(
          tester,
          const DepthMixPanel(),
          theme: ThemeData(brightness: brightness),
          overrides: [
            diveStatisticsProvider.overrideWith(
              (ref) async => _stats(depths: _depths),
            ),
          ],
        );
        final bars = tester.widget<HomeBars>(find.byType(HomeBars));
        expect(bars.colors, depthBucketColors.sublist(first, first + 3));
      });
    }

    // A log reaching the deepest bands has no room for the shifted start:
    // the light ramp starts only as far in as the band count allows, so
    // every band keeps a colour of its own.
    test('every band keeps its own colour however deep the log', () {
      final total = depthBucketColors.length;
      for (final brightness in Brightness.values) {
        for (var bands = 1; bands <= total; bands++) {
          final colours = {
            for (var i = 0; i < bands; i++)
              depthBandColor(i, brightness, bands: bands),
          };
          expect(colours, hasLength(bands), reason: '$brightness $bands');
        }
      }
      // A shallow log on a light theme still starts at the mid shades.
      expect(
        depthBandColor(0, Brightness.light, bands: 3),
        depthBucketColors[5],
      );
      expect(
        depthBandColor(0, Brightness.dark, bands: 3),
        depthBucketColors[0],
      );
    });

    testWidgets('no dives shows the empty text', (tester) async {
      await pumpPanel(
        tester,
        const DepthMixPanel(),
        overrides: [
          diveStatisticsProvider.overrideWith((ref) async => _stats()),
        ],
      );
      expect(find.text('No dives yet'), findsOneWidget);
    });
  });

  group('distributions', () {
    testWidgets('gas mix shows its top three shares', (tester) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Nitrox', count: 6, percentage: 61),
              DistributionSegment(label: 'Air', count: 3, percentage: 33),
              DistributionSegment(label: 'Trimix', count: 1, percentage: 6),
            ],
          ),
        ],
      );
      expect(find.text('Nitrox'), findsOneWidget);
      expect(find.text('61% · 6'), findsOneWidget);
    });

    testWidgets('gas mix says how the top share moved', (tester) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        width: 420,
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Nitrox', count: 6, percentage: 61),
              DistributionSegment(label: 'Air', count: 4, percentage: 39),
            ],
          ),
          homeGasMixShiftProvider.overrideWith(
            (ref) async => const HomeShareShift(label: 'Nitrox', points: 9),
          ),
        ],
      );
      expect(
        find.text('Nitrox up 9 points in the last 12 months'),
        findsOneWidget,
      );
      expect(find.byType(HomeShareRing), findsOneWidget);
    });

    testWidgets('a shift names a gas outside the three shown', (tester) async {
      // The last year's top share need not be among the whole log's top
      // three: it is named all the same, in the diver's language.
      await pumpPanel(
        tester,
        const GasMixPanel(),
        width: 420,
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Air', count: 60, percentage: 60),
              DistributionSegment(label: 'Nitrox', count: 40, percentage: 40),
            ],
          ),
          homeGasMixShiftProvider.overrideWith(
            (ref) async => const HomeShareShift(label: 'Trimix', points: 12),
          ),
        ],
      );
      expect(
        find.text('Trimix up 12 points in the last 12 months'),
        findsOneWidget,
      );
    });

    testWidgets('a fall in share reads as down, without a sign', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Air', count: 6, percentage: 61),
            ],
          ),
          homeGasMixShiftProvider.overrideWith(
            (ref) async => const HomeShareShift(label: 'Air', points: -4),
          ),
        ],
      );
      expect(
        find.text('Air down 4 points in the last 12 months'),
        findsOneWidget,
      );
    });

    testWidgets('no shift, no line, and no ring in a narrow panel', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        width: 240,
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Air', count: 6, percentage: 100),
            ],
          ),
          homeGasMixShiftProvider.overrideWith((ref) async => null),
        ],
      );
      expect(find.textContaining('last 12 months'), findsNothing);
      expect(find.byType(HomeShareRing), findsNothing);
    });

    // The gas names are the app's own strings, not the query's English
    // keys: in German air is Luft, in Chinese 空气.
    testWidgets('gas mix names each gas in the diver\'s language', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        locale: const Locale('de'),
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Nitrox', count: 6, percentage: 61),
              DistributionSegment(label: 'Air', count: 3, percentage: 33),
            ],
          ),
        ],
      );
      expect(find.text('Luft'), findsOneWidget);
      expect(find.text('Air'), findsNothing);
    });

    // Each gas in its colour from the dive profile: air orange, nitrox
    // green, trimix purple.
    testWidgets('gas mix colours each gas as the profile does', (tester) async {
      await pumpPanel(
        tester,
        const GasMixPanel(),
        overrides: [
          homeGasMixProvider.overrideWith(
            (ref) async => [
              DistributionSegment(label: 'Nitrox', count: 6, percentage: 61),
              DistributionSegment(label: 'Air', count: 3, percentage: 33),
              DistributionSegment(label: 'Trimix', count: 1, percentage: 6),
            ],
          ),
        ],
      );
      final rows = tester.widgetList<HomeBarRow>(find.byType(HomeBarRow));
      expect(
        {for (final r in rows) r.label: r.color},
        {
          'Nitrox': GasColors.nitrox,
          'Air': GasColors.air,
          'Trimix': GasColors.trimix,
        },
      );
    });

    testWidgets('dive types name their types', (tester) async {
      await pumpPanel(
        tester,
        const DiveTypesPanel(),
        overrides: [
          homeDiveTypesProvider.overrideWith(
            (ref) async => [
              DistributionSegment(
                label: 'recreational',
                key: 'recreational',
                count: 6,
                percentage: 60,
              ),
            ],
          ),
        ],
      );
      expect(find.text('Dive types'), findsOneWidget);
      expect(find.text('60% · 6'), findsOneWidget);
    });
  });

  testWidgets('every dive type colour stands at 3:1 on the panel in every '
      'theme', (tester) async {
    for (final preset in AppThemeRegistry.presets) {
      for (final b in Brightness.values) {
        final theme = AppThemeRegistry.resolveTheme(preset, b);
        await pumpPanel(
          tester,
          const DiveTypesPanel(),
          width: 420,
          theme: theme,
          overrides: [
            homeDiveTypesProvider.overrideWith(
              (ref) async => [
                DistributionSegment(label: 'reef', count: 6, percentage: 60),
                DistributionSegment(label: 'wreck', count: 3, percentage: 30),
                DistributionSegment(label: 'night', count: 1, percentage: 10),
              ],
            ),
            homeDiveTypesShiftProvider.overrideWith((ref) async => null),
          ],
        );
        // MaterialApp animates from the previous theme: let it land.
        await tester.pump(const Duration(seconds: 1));
        final ring = tester.widget<HomeShareRing>(find.byType(HomeShareRing));
        final fill = homePanelFill(
          Theme.of(tester.element(find.byType(HomeShareRing))),
        );
        for (final c in ring.colors) {
          // As painted: a translucent colour shows the panel through it.
          expect(
            contrastRatio(Color.alphaBlend(c, fill), fill),
            greaterThanOrEqualTo(3.0),
            reason: '${preset.id} ${b.name} $c',
          );
        }
      }
    }
  });

  group('rankings', () {
    testWidgets('top sites lists sites and opens the site list', (
      tester,
    ) async {
      final nav = await pumpPanel(
        tester,
        const TopSitesPanel(),
        width: 390,
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(
              sites: [
                TopSiteStat(
                  siteId: 's1',
                  siteName:
                      'Salt Pier, a very long name that keeps going past the edge',
                  diveCount: 14,
                ),
                TopSiteStat(siteId: 's2', siteName: 'Bari', diveCount: 7),
              ],
            ),
          ),
        ],
      );
      expect(find.text('14'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(TopSitesPanel));
      await tester.pumpAndSettle();
      expect(nav.location, '/sites');
    });

    testWidgets('top sites and buddies say when they were last dived', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const Column(
          children: [
            Expanded(child: TopSitesPanel()),
            Expanded(child: TopBuddiesPanel()),
          ],
        ),
        width: 500,
        height: 400,
        overrides: [
          diveStatisticsProvider.overrideWith(
            (ref) async => _stats(
              sites: [
                TopSiteStat(
                  siteId: 's',
                  siteName: 'Salt Pier',
                  diveCount: 38,
                  lastDiveDate: DateTime.utc(2026, 5, 9),
                ),
              ],
            ),
          ),
          homeTopBuddiesProvider.overrideWith(
            (ref) async => [
              RankingItem(
                id: 'b',
                name: 'Sam',
                count: 21,
                date: DateTime.utc(2026, 4, 3),
              ),
              RankingItem(id: 'c', name: 'Jo', count: 4),
            ],
          ),
        ],
      );
      expect(find.textContaining(RegExp(r'^38 · .*2026')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^21 · .*2026')), findsOneWidget);
      // No date, just the count.
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('top buddies with none says so', (tester) async {
      await pumpPanel(
        tester,
        const TopBuddiesPanel(),
        overrides: [homeTopBuddiesProvider.overrideWith((ref) async => [])],
      );
      expect(find.text('No buddies logged yet'), findsOneWidget);
    });

    testWidgets('a diver with no buddies is offered to add one', (
      tester,
    ) async {
      final nav = await pumpPanel(
        tester,
        const TopBuddiesPanel(),
        overrides: [
          homeTopBuddiesProvider.overrideWith((ref) async => []),
          diveStatisticsProvider.overrideWith((ref) async => _stats()),
          allBuddiesProvider.overrideWith((ref) async => <Buddy>[]),
        ],
      );
      expect(find.widgetWithText(FilledButton, 'Add a buddy'), findsOneWidget);
      await tester.tap(find.text('Add a buddy'));
      await tester.pumpAndSettle();
      expect(nav.location, '/buddies/new');
    });

    testWidgets('buddies on no dive yet are not told to add another', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        const TopBuddiesPanel(),
        overrides: [
          homeTopBuddiesProvider.overrideWith((ref) async => []),
          diveStatisticsProvider.overrideWith((ref) async => _stats()),
          allBuddiesProvider.overrideWith(
            (ref) async => [
              Buddy(
                id: 'b',
                name: 'Sam',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ],
          ),
        ],
      );
      expect(find.text('Add a buddy'), findsNothing);
    });

    testWidgets('top buddies opens the buddy list', (tester) async {
      final nav = await pumpPanel(
        tester,
        const TopBuddiesPanel(),
        overrides: [
          homeTopBuddiesProvider.overrideWith(
            (ref) async => [RankingItem(id: 'b', name: 'Sam', count: 31)],
          ),
        ],
      );
      expect(find.text('Sam'), findsOneWidget);
      await tester.tap(find.byType(TopBuddiesPanel));
      await tester.pumpAndSettle();
      expect(nav.location, '/buddies');
    });
  });

  testWidgets('trend panels survive text scale 2 at phone width', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const Column(
        children: [
          Expanded(child: DepthMixPanel()),
          Expanded(child: TopSitesPanel()),
        ],
      ),
      width: 195,
      height: 360,
      textScale: 2,
      overrides: [
        diveStatisticsProvider.overrideWith(
          (ref) async => _stats(
            depths: _depths,
            sites: [TopSiteStat(siteId: 's', siteName: 'Salt', diveCount: 1)],
          ),
        ),
      ],
    );
    expect(tester.takeException(), isNull);
  });
}
