import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import 'trip_detail_page_unlock_harness.dart';

/// The trip page of a trip not dated yet (issue #5287): its Dives tab asks
/// for dates rather than offering a planned dive or a scan, and its
/// Itinerary has no days to plan.
void main() {
  final l = AppLocalizationsEn();
  final undated = Trip(
    id: 't1',
    diverId: 'd1',
    name: 'Raja Ampat',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> showTab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(Tab, name));
    await tester.pumpAndSettle();
  }

  testWidgets('the Dives tab asks for dates and offers no dive', (
    tester,
  ) async {
    await pumpTripPage(tester, trip: undated, size: const Size(1000, 1600));
    await showTab(tester, l.trips_detail_tab_dives);

    expect(find.text(l.trips_detail_dives_undated), findsOneWidget);
    expect(find.byKey(const Key('trip-dives-plan')), findsNothing);
    expect(find.byKey(const Key('trip-dives-scan')), findsNothing);

    await tester.tap(find.byKey(const Key('trip-dives-set-dates')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-edit-dates')), findsOneWidget);
  });

  testWidgets('the Itinerary says to set dates and offers no days', (
    tester,
  ) async {
    await pumpTripPage(tester, trip: undated, size: const Size(1000, 1600));
    await showTab(tester, l.trips_detail_tab_itinerary);

    expect(find.text(l.trips_itinerary_undated), findsOneWidget);
    expect(find.text(l.trips_itinerary_empty), findsNothing);
  });

  testWidgets('a dated trip keeps Plan dive on its Dives tab', (tester) async {
    await pumpTripPage(tester, size: const Size(1000, 1600));
    await showTab(tester, l.trips_detail_tab_dives);

    expect(find.text(l.trips_detail_dives_undated), findsNothing);
    expect(find.byKey(const Key('trip-dives-plan')), findsOneWidget);
  });

  testWidgets('the Photos tab offers no date-based scan', (tester) async {
    await pumpTripPage(tester, trip: undated, size: const Size(1000, 1600));
    await showTab(tester, l.trips_detail_tab_photos);
    // Add photos alone is left: a plain button, no menu holding a scan.
    expect(find.byTooltip(l.trips_photos_addPhotos), findsOneWidget);
    expect(find.byType(PopupMenuButton<int>), findsNothing);
    expect(find.byTooltip(l.trips_photos_tooltip_scan), findsNothing);
  });

  testWidgets('a dated trip keeps its photo scan', (tester) async {
    await pumpTripPage(tester, size: const Size(1000, 1600));
    await showTab(tester, l.trips_detail_tab_photos);
    // The scan sits in the add menu, under Add photos.
    await tester.tap(find.byTooltip(l.trips_photos_addPhotos));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(PopupMenuItem<int>, l.trips_photos_tooltip_scan),
      findsOneWidget,
    );
  });

  testWidgets('unlocked, the Overview shows its Plan row and the strip does '
      'not offer Plan again', (tester) async {
    await pumpTripPage(tester, trip: undated, size: const Size(1000, 1600));
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    expect(find.text(l.trips_overview_plan), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AddStrip),
        matching: find.text(l.trips_overview_plan),
      ),
      findsNothing,
    );
  });

  testWidgets('the pane header of an undated trip says its dates are not set', (
    tester,
  ) async {
    await pumpTripPage(
      tester,
      trip: undated,
      embedded: true,
      size: const Size(1000, 1600),
    );
    expect(find.text('-- - --'), findsNothing);
    expect(find.text(l.trips_list_datesNotSet), findsWidgets);
  });
}
