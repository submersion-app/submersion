import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/presentation/providers/open_trip_sitting_provider.dart';

import 'trip_detail_page_unlock_harness.dart';

/// A photo dropped on a trip finds the page on top (issue #1746): a locked
/// page tells the drop slot it is there from the time it is built, so a
/// drop on it is refused rather than held in an unlocked page beneath it.
void main() {
  List<OpenTripSitting> slot(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(openTripSittingsProvider);

  testWidgets('a locked trip page is in the drop slot once built', (
    tester,
  ) async {
    await pumpTripPage(tester);
    // The page tells the slot after the frame's work.
    await tester.pump();

    final open = openTripSittingFor(slot(tester), redSea.id);
    expect(open, isNotNull);
    expect(open!.session, isNull);
    expect(tripDropSitting(open: open, tripId: redSea.id), isNull);
  });
}
