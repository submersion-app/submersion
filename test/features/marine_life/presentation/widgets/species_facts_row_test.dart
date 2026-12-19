import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_facts_row.dart';

import 'species_picture_test_support.dart';

void main() {
  testWidgets('shows dives, sites, dates and the badge', (tester) async {
    await pumpPictures(
      tester,
      SpeciesFactsRow(
        insights: SpeciesInsights(
          totalSightings: 5,
          diveCount: 5,
          siteCount: 3,
          firstSeen: DateTime.utc(2024, 1, 10),
          lastSeen: DateTime.utc(2026, 5, 7),
        ),
        rarity: SpeciesRarity.notSeenLately,
      ),
    );
    expect(find.text('5'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('2024'), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
    expect(find.text('Not seen lately'), findsOneWidget);
  });

  final insights = SpeciesInsights(
    totalSightings: 41,
    diveCount: 24,
    siteCount: 7,
    firstSeen: DateTime.utc(2021, 3, 14),
    lastSeen: DateTime.utc(2026, 11, 22),
  );

  testWidgets('four cells share one row on a phone', (tester) async {
    await pumpPictures(
      tester,
      Center(
        child: SizedBox(
          width: 358,
          child: SpeciesFactsRow(
            insights: insights,
            rarity: SpeciesRarity.mastered,
          ),
        ),
      ),
    );
    final tops = {
      for (final label in ['Dives', 'Sites', 'First seen', 'Last seen'])
        tester.getTopLeft(find.text(label)).dy,
    };
    expect(tops, hasLength(1));
    // The badge sits under the row.
    expect(
      tester.getTopLeft(find.text('Mastered')).dy,
      greaterThan(tester.getBottomLeft(find.text('Nov 22, 2026')).dy),
    );
  });

  testWidgets('a long date scales down at 200% text rather than wrap', (
    tester,
  ) async {
    await pumpPictures(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Center(
          child: SizedBox(
            width: 288,
            child: SpeciesFactsRow(insights: insights),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final tops = {
      for (final label in ['Dives', 'Last seen'])
        tester.getTopLeft(find.text(label)).dy,
    };
    expect(tops, hasLength(1));
    // Drawn scaled down inside its cell, not at its full width.
    final cell = find.ancestor(
      of: find.text('Nov 22, 2026'),
      matching: find.byType(FittedBox),
    );
    expect(tester.getSize(cell).width, lessThanOrEqualTo(288 / 4));
  });

  testWidgets('a species with no sightings says so', (tester) async {
    await pumpPictures(
      tester,
      const SpeciesFactsRow(insights: SpeciesInsights.empty),
    );
    expect(find.text('No sightings recorded yet'), findsOneWidget);
    expect(find.text('Dives'), findsNothing);
  });
}
