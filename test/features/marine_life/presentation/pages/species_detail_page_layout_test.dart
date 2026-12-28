import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_group_badge.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_hero.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_where_seen_section.dart';
import 'package:submersion/features/media/presentation/pages/species_tag_picker_page.dart';
import 'package:submersion/features/media/presentation/widgets/species_photos_section.dart';

import '../widgets/species_picture_test_support.dart';
import 'species_detail_page_unlock_harness.dart';

/// The species page's field-guide layout (issue #5027).
void main() {
  testWidgets('order of sections', (tester) async {
    await pumpSpeciesPage(tester);

    double top(Type type) => tester.getTopLeft(find.byType(type)).dy;
    expect(top(SpeciesHero), lessThan(top(SpeciesWhereSeenSection)));
    expect(top(SpeciesWhereSeenSection), lessThan(top(SpeciesPhotosSection)));
    expect(find.text('Manta'), findsOneWidget);
  });

  testWidgets('the cover keeps 16:10 on a phone', (tester) async {
    await pumpSpeciesPage(tester, size: const Size(390, 1200));
    final hero = tester.getSize(find.byType(SpeciesHero));
    expect(hero.width / hero.height, closeTo(16 / 10, 0.01));
  });

  testWidgets('the cover is no taller than 320 on a wide window', (
    tester,
  ) async {
    await pumpSpeciesPage(tester, size: const Size(1280, 900));
    expect(tester.getSize(find.byType(SpeciesHero)).height, 320);
  });

  testWidgets('a long description folds on the locked page', (tester) async {
    await pumpSpeciesPage(
      tester,
      species: manta.copyWith(description: List.filled(40, 'Big.').join(' ')),
      size: const Size(390, 1200),
    );
    expect(
      find.byKey(const ValueKey('species_description_toggle')),
      findsOneWidget,
    );
  });

  testWidgets('two columns at 1280', (tester) async {
    await pumpSpeciesPage(tester);
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    final hero = tester.getRect(find.byType(SpeciesHero));
    final where = tester.getRect(find.byType(SpeciesWhereSeenSection));
    expect(where.left, greaterThan(hero.right));
    expect(where.top, lessThan(hero.bottom));
  });

  testWidgets('Find photos only with candidates, and it opens the picker', (
    tester,
  ) async {
    await pumpSpeciesPage(tester);
    final find_ = find.byKey(const ValueKey('species_find_photos'));
    expect(find_, findsOneWidget);

    await tester.tap(find_);
    await tester.pumpAndSettle();
    expect(find.byType(SpeciesTagPickerPage), findsOneWidget);
  });

  testWidgets('a species with a picture offers no Find photos', (tester) async {
    await pumpSpeciesPage(
      tester,
      extra: [
        speciesPicturesProvider.overrideWith(
          (ref) async => {'manta': CropPicture(testCrop('i1'))},
        ),
      ],
    );
    expect(find.byKey(const ValueKey('species_find_photos')), findsNothing);
  });

  testWidgets('one column in a 500 point pane on a 1400 point window', (
    tester,
  ) async {
    await pumpSpeciesPage(
      tester,
      embedded: true,
      size: const Size(1400, 900),
      paneWidth: 500,
    );
    final hero = tester.getRect(find.byType(SpeciesHero));
    final where = tester.getRect(find.byType(SpeciesWhereSeenSection));
    expect(where.top, greaterThan(hero.bottom));
  });

  testWidgets('two columns in a 900 point pane', (tester) async {
    await pumpSpeciesPage(
      tester,
      embedded: true,
      size: const Size(1400, 900),
      paneWidth: 900,
    );
    final hero = tester.getRect(find.byType(SpeciesHero));
    final where = tester.getRect(find.byType(SpeciesWhereSeenSection));
    expect(where.left, greaterThan(hero.right));
  });

  testWidgets('the full page keeps one column below the split width', (
    tester,
  ) async {
    // A phone in landscape or an iPad in portrait: the page lays out as it
    // did before the pane existed.
    await pumpSpeciesPage(tester, size: const Size(900, 1200));
    final hero = tester.getRect(find.byType(SpeciesHero));
    final where = tester.getRect(find.byType(SpeciesWhereSeenSection));
    expect(where.top, greaterThan(hero.bottom));
  });

  testWidgets('a group shows its badge, and no rarity, class or Connections '
      '(issue #5692)', (tester) async {
    final now = DateTime.now();
    final seen = SpeciesInsights(
      totalSightings: 1,
      diveCount: 1,
      siteCount: 1,
      firstSeen: now,
      lastSeen: now,
    );
    // Values a sync from an older version could still bring.
    final group = manta.copyWith(isGroup: true, taxonomyClass: 'Fishes');
    await pumpSpeciesPage(
      tester,
      species: group,
      insights: seen,
      extra: [
        seenSpeciesProvider.overrideWith(
          (ref) async => [
            SeenSpecies(
              species: group,
              totalSightings: 1,
              diveCount: 1,
              siteCount: 1,
              firstSeen: now,
              lastSeen: now,
            ),
          ],
        ),
      ],
    );
    expect(find.byType(SpeciesGroupBadge), findsOneWidget);
    expect(find.text('Mobula birostris'), findsNothing);
    expect(find.textContaining('Fishes'), findsNothing);
    expect(find.text('New'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('species_detail_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Open in Connections'), findsNothing);
  });
}
