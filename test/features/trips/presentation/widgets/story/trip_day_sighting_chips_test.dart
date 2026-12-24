import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/trips/domain/entities/trip_story_day.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_day_sections.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issue #656: a day's species chips read by the names shown within each
/// dive, and the day keeps its dives' order.
void main() {
  Sighting shark(String dive, String id, String name) => Sighting(
    id: '$dive-$id',
    diveId: dive,
    speciesId: id,
    speciesName: name,
    speciesCategory: SpeciesCategory.shark,
  );

  testWidgets('each dive reads by the names shown, in dive order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TripDaySightingChips(
            day: TripStoryDay(
              date: DateTime(2026, 3, 8),
              dayNumber: 2,
              kind: TripStoryDayKind.past,
              // As the repository reads them: each dive by English name.
              sightings: [
                shark('d1', 'sp_great_white_shark', 'Great White Shark'),
                shark('d1', 'sp_whale_shark', 'Whale Shark'),
                shark('d2', 'sp_nurse_shark', 'Nurse Shark'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    double left(String text) => tester.getTopLeft(find.textContaining(text)).dx;
    expect(left('Walhai'), lessThan(left('Weißer Hai')));
    // Atlantischer Ammenhai sorts first, but its dive comes second.
    expect(left('Weißer Hai'), lessThan(left('Atlantischer Ammenhai')));
  });

  testWidgets("the day's groups follow every species (issue #5692)", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Sighting group(String dive) => Sighting(
      id: '$dive-turtle',
      diveId: dive,
      speciesId: 'turtle',
      speciesName: 'Turtle',
      speciesCategory: SpeciesCategory.turtle,
      isGroup: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TripDaySightingChips(
            day: TripStoryDay(
              date: DateTime(2026, 3, 8),
              dayNumber: 2,
              kind: TripStoryDayKind.past,
              sightings: [
                group('d1'),
                shark('d2', 'own', 'Zebra Shark'),
                group('d2'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    double left(String text) => tester.getTopLeft(find.textContaining(text)).dx;
    expect(find.byType(Chip), findsNWidgets(2));
    expect(left('Zebra Shark'), lessThan(left('Turtle')));
  });
}
