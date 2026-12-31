import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  const labels = ['Dives', 'Sites', 'First seen', 'Last seen'];

  Future<void> pumpAt(
    WidgetTester tester, {
    required double width,
    double scale = 1,
  }) => pumpPictures(
    tester,
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Center(
        child: SizedBox(
          width: width,
          child: SpeciesFactsRow(
            insights: insights,
            rarity: SpeciesRarity.mastered,
          ),
        ),
      ),
    ),
  );

  double top(WidgetTester tester, String label) =>
      tester.getTopLeft(find.text(label)).dy;

  void expectLabelsWhole(WidgetTester tester) {
    for (final label in labels) {
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(label))
            .didExceedMaxLines,
        isFalse,
        reason: '"$label" is cut',
      );
    }
  }

  testWidgets('four cells share one row where every label fits', (
    tester,
  ) async {
    await pumpAt(tester, width: 600);
    expect({for (final label in labels) top(tester, label)}, hasLength(1));
    expectLabelsWhole(tester);
    // The badge sits under the row.
    expect(
      tester.getTopLeft(find.text('Mastered')).dy,
      greaterThan(tester.getBottomLeft(find.text('Nov 22, 2026')).dy),
    );
  });

  testWidgets('two by two where four in a row would cut a label', (
    tester,
  ) async {
    await pumpAt(tester, width: 358);
    expect(tester.takeException(), isNull);
    expect(top(tester, 'Sites'), top(tester, 'Dives'));
    expect(top(tester, 'Last seen'), top(tester, 'First seen'));
    expect(top(tester, 'First seen'), greaterThan(top(tester, 'Dives')));
    expectLabelsWhole(tester);
  });

  testWidgets('one cell per row at 200% text, every label whole', (
    tester,
  ) async {
    await pumpAt(tester, width: 288, scale: 2);
    expect(tester.takeException(), isNull);
    expect({for (final label in labels) top(tester, label)}, hasLength(4));
    expectLabelsWhole(tester);
  });

  testWidgets('a long date scales down rather than wrap', (tester) async {
    await pumpAt(tester, width: 600);
    expect(tester.takeException(), isNull);
    expect({for (final label in labels) top(tester, label)}, hasLength(1));
    // Drawn scaled down inside its cell, not at its full width.
    final cell = find.ancestor(
      of: find.text('Nov 22, 2026'),
      matching: find.byType(FittedBox),
    );
    expect(tester.getSize(cell).width, lessThan(600 / 4));
    expect(
      tester.getSize(find.text('Nov 22, 2026')).width,
      greaterThan(tester.getSize(cell).width),
    );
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
