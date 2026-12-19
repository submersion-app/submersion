import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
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

  Future<void> pump(
    WidgetTester tester,
    Trip trip, {
    MediaItem? cover,
    Widget? footer,
    MediaSourceData? resolverData,
  }) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [coverMediaProvider.overrideWith((ref, key) async => cover)],
        resolverData: resolverData,
        home: Scaffold(
          body: TripHeaderRows(trip: trip, footer: footer),
        ),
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

  // One card for the cover and what is said under it, as on the dive
  // header (issue #5909).
  group('the cover card', () {
    final located = trip.copyWith(
      tripType: TripType.shore,
      location: 'Kralendijk',
    );
    final cover = testMediaItem(id: 'm1', diveId: 'd1');
    final card = find.byKey(TripHeaderRows.coverCardKey);

    testWidgets('a cover puts the band, the rows and the footer in one card', (
      tester,
    ) async {
      await pump(
        tester,
        located.copyWith(coverMediaId: 'm1'),
        cover: cover,
        footer: const Text('TOTALS'),
      );
      expect(card, findsOneWidget);
      for (final part in [
        find.byType(CoverBand),
        find.text('Kralendijk'),
        find.text('TOTALS'),
      ]) {
        expect(find.descendant(of: card, matching: part), findsOneWidget);
      }
      // The band runs across the card's top edge.
      expect(
        tester.getTopLeft(find.byType(CoverBand)).dy,
        tester.getTopLeft(card).dy,
      );
    });

    testWidgets('no cover draws no card and the footer below the rows', (
      tester,
    ) async {
      await pump(tester, located, footer: const Text('TOTALS'));
      expect(card, findsNothing);
      expect(find.byType(Card), findsNothing);
      expect(
        tester.getTopLeft(find.text('TOTALS')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Kralendijk')).dy),
      );
    });

    testWidgets('no cover and no values still draws the footer', (
      tester,
    ) async {
      await pump(tester, trip, footer: const Text('TOTALS'));
      expect(find.text('TOTALS'), findsOneWidget);
    });

    testWidgets('a cover with no values and no footer is a card holding the '
        'band alone', (tester) async {
      await pump(tester, trip.copyWith(coverMediaId: 'm1'), cover: cover);
      expect(card, findsOneWidget);
      expect(find.byKey(const Key('trip-header-rows')), findsNothing);
    });

    testWidgets('a cover that cannot draw keeps the card and the band height', (
      tester,
    ) async {
      await pump(
        tester,
        located.copyWith(coverMediaId: 'm1'),
        cover: cover,
        resolverData: const UnavailableData(kind: UnavailableKind.notFound),
      );
      expect(card, findsOneWidget);
      expect(
        tester.getSize(find.byType(CoverBand)).height,
        CoverBand.heightFor(tester.getSize(card).width),
      );
    });

    testWidgets('tapping the photo opens it in the viewer', (tester) async {
      await pump(tester, located.copyWith(coverMediaId: 'm1'), cover: cover);

      await tester.tap(find.byType(CoverBand));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final viewer = tester.widget<MediaViewerPage>(
        find.byType(MediaViewerPage),
      );
      expect(viewer.mediaList.map((m) => m.id), ['m1']);
    });
  });
}
