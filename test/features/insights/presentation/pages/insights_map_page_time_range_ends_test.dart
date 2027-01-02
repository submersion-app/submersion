import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_strip.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/query/domain/entities/saved_query.dart';
import 'package:submersion/features/query/domain/saved_query_load.dart';
import 'package:submersion/features/query/presentation/providers/saved_query_providers.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../map/site_totals_override.dart';
import 'insights_map_page_fixtures.dart';

/// Everything issue #6431 adds to the Insights map, on at once, for a diver
/// with 5 dives at 2 sites and for one with 15,000 at 2,000.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  SiteMapAggregate site(int i, double lat, double lon, int dives) =>
      SiteMapAggregate(
        siteId: 's$i',
        name: 'The old pier at the far end of the northern bay $i',
        latitude: lat,
        longitude: lon,
        values: SiteMapValues(
          diveCount: dives,
          runtimeSeconds: dives * 3000,
          deepestMeters: 8 + i % 90,
        ),
      );
  final few = (
    sites: [site(0, 12.1, -68.3, 3), site(1, 12.3, -68.5, 2)],
    days: [
      for (var d = 1; d <= 5; d++) MapDiveDay(DateTime.utc(2026, 7, d * 3), 1),
    ],
  );
  final random = math.Random(5);
  final many = (
    sites: [
      for (var i = 0; i < 2000; i++)
        site(
          i,
          random.nextDouble() * 120 - 60,
          random.nextDouble() * 350 - 175,
          1 + random.nextInt(14),
        ),
    ],
    days: [
      for (var i = 0; i < 5000; i++)
        MapDiveDay(DateTime.utc(1994).add(Duration(days: i * 2)), 3),
    ],
  );
  final group = SavedQueryLoad(
    SavedQuery(
      id: 'g',
      subject: 'dives',
      name: 'Wreck dives with the whole Thursday evening club and guests',
      queryJson: '{}',
      createdAt: DateTime.utc(2025),
      updatedAt: DateTime.utc(2025),
    ),
    node: const DiveFilterState(minDepth: 30).toQuery(),
  );

  for (final (name, log) in [('5 dives', few), ('15,000 dives', many)]) {
    for (final (size, scale, locale) in const [
      (Size(360, 740), 1.0, Locale('en')),
      (Size(1400, 900), 1.0, Locale('en')),
      (Size(360, 740), 2.0, Locale('en')),
      (Size(360, 740), 2.0, Locale('ar')),
      (Size(1400, 900), 2.0, Locale('de')),
      // A phone on its side.
      (Size(740, 360), 1.0, Locale('en')),
    ]) {
      testWidgets('$name at ${size.width.toInt()}x${size.height.toInt()}, '
          'text x$scale, $locale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          testApp(
            locale: locale,
            overrides: [
              ...await mapPageOverrides(withSites: false),
              siteTotalsOverride((ref) => log.sites),
              offMapDivesOverride((ref) => const ['a', 'b', 'c']),
              mapDiveDaysReadProvider.overrideWith((ref, diver) => log.days),
              savedQueryLoadsProvider(
                'dives',
              ).overrideWith((ref) async => [group]),
              siteMapCompareReadProvider.overrideWith(
                (ref, key) async => [
                  for (final (i, s) in log.sites.indexed)
                    SiteCompareRow(
                      siteId: s.siteId,
                      name: s.name,
                      latitude: s.latitude,
                      longitude: s.longitude,
                      counts: SiteCompareCounts(s.values.diveCount, i % 9, 0),
                    ),
                ],
              ),
              siteMapCompareOffMapReadProvider.overrideWith((ref, d) => 4),
              siteMapColorByProvider.overrideWith(
                (ref) => const SiteMapColorCompare(),
              ),
              enabledInsightsMapLayersProvider.overrideWith(
                (ref) => {'sites', 'grid', 'areaTotals'},
              ),
              insightsMapLegendOpenProvider.overrideWith((ref) => true),
            ],
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: scale,
              maxScaleFactor: scale,
              child: const Scaffold(body: InsightsMapPage(embedded: true)),
            ),
          ),
        );
        Future<void> settle() async {
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        await settle();
        expect(tester.takeException(), isNull, reason: 'as it opens');
        await tester.tap(
          find.byKey(const ValueKey('insights_map_time_button')),
        );
        await settle();
        expect(find.byType(MapTimeStrip), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'with the strip');
        final c = ProviderScope.containerOf(
          tester.element(find.byType(InsightsMapPage)),
        );
        c.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
          log.days.first.day,
          log.days[log.days.length ~/ 2].day,
        );
        await settle();
        expect(tester.takeException(), isNull, reason: 'narrowed');
      });
    }
  }
}
