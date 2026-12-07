import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_header_card_editor.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The trip's cover photo on its locked header (issue #2023).
void main() {
  final at = DateTime.utc(2027, 3, 6);
  final trip = Trip(
    id: 't1',
    name: 'Bonaire 2027',
    startDate: at,
    endDate: at.add(const Duration(days: 6)),
    tripType: TripType.liveaboard,
    createdAt: at,
    updatedAt: at,
  );

  Future<void> pump(WidgetTester tester, Trip trip, {MediaItem? cover}) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [coverMediaProvider.overrideWith((ref, key) async => cover)],
        home: Scaffold(body: TripHeaderRows(trip: trip)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('no cover draws the header as before', (tester) async {
    await pump(tester, trip);
    expect(find.byType(CoverBand), findsNothing);
  });

  testWidgets('a cover shows the band with the trip name, even with no '
      'header values', (tester) async {
    await pump(
      tester,
      trip.copyWith(coverMediaId: 'm1'),
      cover: testMediaItem(id: 'm1', diveId: 'd1'),
    );
    expect(find.byType(CoverBand), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CoverBand),
        matching: find.text('Bonaire 2027'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a cover that no longer qualifies draws nothing', (tester) async {
    await pump(tester, trip.copyWith(coverMediaId: 'm1'));
    expect(find.byType(CoverBand), findsNothing);
  });
}
