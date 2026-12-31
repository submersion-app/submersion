import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';

import 'lake_map_fixtures.dart';

/// A lake scene opened at a bare position (issue #6203).
void main() {
  const entry = GeoPoint(47.05, 9.05);
  const pathRef = (pathId: 'dive-1', source: PathOverlaySource.dive);
  const subject = LakePositionSubject(entry, path: pathRef);
  const harbour = DiveSite(
    id: 'harbour',
    name: 'Harbour',
    location: GeoPoint(47.06, 9.06),
  );
  const path = ReckonedPath(
    points: [
      ReckonedPoint(east: 0, north: 0, depth: 0, timeSeconds: 0),
      ReckonedPoint(east: 20, north: 10, depth: 15, timeSeconds: 600),
    ],
    provenance: PathProvenance.deadReckoned,
    minEast: 0,
    maxEast: 20,
    minNorth: 0,
    maxNorth: 10,
    maxDepth: 15,
    durationSeconds: 600,
  );

  ProviderContainer container({
    bool inLake = true,
    bool unreadable = false,
    GeoPoint? anchor,
    bool hasPath = true,
  }) {
    final c = ProviderContainer(
      overrides: [
        lakeAtProvider.overrideWith((ref, point) async {
          if (unreadable) throw StateError('pack unreadable');
          return inLake ? lakeWater() : null;
        }),
        lakeSitesProvider.overrideWith((ref, id) async => [harbour]),
        sitesProvider.overrideWith((ref) async => [harbour]),
        siteActivePathSourceProvider.overrideWith(
          (ref, request) async => hasPath && request == pathRef
              ? (path: path, anchorPoint: anchor, hasLinkedRoute: false)
              : null,
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('shows the lake around the position with the diver\'s sites', () async {
    final overlay = await container().read(subject.overlay.future);
    expect(overlay!.water?.id, 'ch-test');
    expect(overlay.center, entry);
    expect(overlay.sites, [harbour]);
    expect(overlay.features, isEmpty);
    expect(overlay.paths, isEmpty);
    expect(subject.siteId, isNull);
  });

  test('a position in no lake has the overlay of a place at sea, and an '
      'unreadable pack no lake', () async {
    final atSea = await container(inLake: false).read(subject.overlay.future);
    expect(atSea!.water, isNull);
    expect(atSea.center, entry);
    expect(
      await container(
        unreadable: true,
      ).read(positionLakeProvider(entry).future),
      isNull,
    );
  });

  test('the path starts at its anchor, else at the position', () async {
    final atEntry = await container().read(subject.activePath.future);
    expect(atEntry!.path.points.first.latitude, entry.latitude);
    expect(atEntry.path.id, 'dive-1');
    expect(atEntry.path.active, isTrue);

    final anchored = await container(
      anchor: const GeoPoint(47.07, 9.07),
    ).read(subject.activePath.future);
    expect(anchored!.path.points.first.latitude, 47.07);

    expect(
      await container(hasPath: false).read(subject.activePath.future),
      isNull,
    );
  });

  test('a held path is drawn as it was, at once and in the same '
      'place', () async {
    final c = container();
    final drawn = await c.read(subject.activePath.future);
    for (final held in [HeldLakePath(drawn), const HeldLakePath(null)]) {
      final holding = LakePositionSubject(entry, path: pathRef, held: held);
      final shown = container(
        anchor: const GeoPoint(47.07, 9.07),
      ).read(holding.activePath);
      expect(shown.hasValue, isTrue);
      expect(shown.value, same(held.path));
      expect(holding.place, subject.place);
      expect(holding, isNot(subject));
    }
  });

  testWidgets('a retry reads failed sites again', (tester) async {
    var failing = true;
    late WidgetRef page;
    late AsyncValue<LakeSiteOverlay?> overlay;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          lakeAtProvider.overrideWith((ref, point) async => lakeWater()),
          lakeLocatorProvider.overrideWith(
            () => FixedLakeCoverage(lakeLocator(lakeManifest())),
          ),
          sitesProvider.overrideWith((ref) async {
            if (failing) throw StateError('sites unreadable');
            return [harbour];
          }),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            page = ref;
            overlay = ref.watch(subject.overlay);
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
    failing = false;
    subject.retry(page);
    await settle();
    expect(overlay.hasError, isFalse, reason: '${overlay.error}');
    expect(overlay.value, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 10));
  });
}
