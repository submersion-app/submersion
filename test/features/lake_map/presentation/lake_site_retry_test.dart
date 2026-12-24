import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_retry.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';

import 'lake_map_fixtures.dart';

void main() {
  const here = DiveSite(
    id: 'site-1',
    name: 'Nordufer',
    location: GeoPoint(47.05, 9.05),
  );
  final dive = Dive(
    id: 'dive-1',
    dateTime: DateTime.utc(2026, 7, 28, 10),
    site: here,
  );
  final route = NavTrack(
    id: 'route-1',
    source: NavTrackSource.seacraftEnc,
    startTime: 0,
    endTime: 60,
    pointCount: 0,
    createdAt: DateTime.utc(2026, 7, 28),
    updatedAt: DateTime.utc(2026, 7, 28),
  );

  // What the overlay is read from, each failing on its own.
  for (final broken in [
    'site',
    'sites',
    'features',
    'dives',
    'dive',
    'profile',
    'routes',
    'route',
  ]) {
    testWidgets('a retry reads the failed source again: $broken', (
      tester,
    ) async {
      var failing = true;
      final reads = <String, int>{};
      T read<T>(String source, T value) {
        reads[source] = (reads[source] ?? 0) + 1;
        if (failing && source == broken) throw StateError('$source unreadable');
        return value;
      }

      const request = (siteId: 'site-1', isolatePaths: false);
      late WidgetRef page;
      late AsyncValue<LakeSiteOverlay?> overlay;
      await tester.pumpWidget(
        ProviderScope(
          // As if the automatic retries were used up.
          retry: (_, _) => null,
          overrides: [
            lakeLocatorProvider.overrideWith(
              () => FixedLakeCoverage(lakeLocator(lakeManifest())),
            ),
            siteProvider.overrideWith((ref, id) async => read('site', here)),
            sitesProvider.overrideWith((ref) async => read('sites', [here])),
            siteFeaturesProvider.overrideWith(
              (ref, id) async => read('features', const []),
            ),
            divesProvider.overrideWith((ref) async => read('dives', [dive])),
            diveProvider.overrideWith((ref, id) async => read('dive', dive)),
            sourceProfilesProvider.overrideWith(
              (ref, id) async => read('profile', const {}),
            ),
            navTracksForDiveProvider.overrideWith(
              (ref, id) async => read('routes', [route]),
            ),
            navTrackByIdProvider.overrideWith(
              (ref, id) async => read('route', route),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              page = ref;
              overlay = ref.watch(lakeSiteOverlayProvider(request));
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump();
        }
      }

      await settle();
      expect(overlay.hasError, isTrue);
      final before = {...reads};

      failing = false;
      retryLakeSiteOverlay(page, request, waterId: 'ch-test');
      await settle();
      expect(overlay.hasError, isFalse, reason: '${overlay.error}');
      expect(overlay.value?.sites, [here]);
      expect(reads[broken], before[broken]! + 1);
      for (final MapEntry(key: source, value: count) in before.entries) {
        if (source == broken) continue;
        expect(reads[source], count, reason: '$source had not failed');
      }
      // The dive's data stays in memory for a while after its last use.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 10));
    });
  }
}
