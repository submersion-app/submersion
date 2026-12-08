import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/open_trip_sitting_provider.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A photo dropped on a trip page (issue #1746) is held in its open sitting
/// and refused while the trip is locked.
void main() {
  final trip = Trip(
    id: 't1',
    name: 'Bonaire',
    startDate: DateTime(2026, 4, 11),
    endDate: DateTime(2026, 4, 18),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  OpenTripSitting entry(Object page, EditSession<Trip>? session) =>
      OpenTripSitting(
        page: page,
        tripId: 't1',
        session: session,
        showPhotos: () {},
      );

  test('an unlocked trip page holds the drop', () {
    final session = EditSession<Trip>(trip);
    addTearDown(session.dispose);
    final open = entry(Object(), session);
    expect(tripDropSitting(open: open, tripId: 't1'), same(session));
  });

  test('a locked trip page, or none, refuses it', () {
    expect(tripDropSitting(open: entry(Object(), null), tripId: 't1'), isNull);
    expect(tripDropSitting(open: null, tripId: 't1'), isNull);
  });

  test('the newest page on the trip answers', () {
    final below = Object();
    final above = Object();
    final session = EditSession<Trip>(trip);
    addTearDown(session.dispose);
    var pages = withTripPage(
      const [],
      page: below,
      entry: entry(below, session),
    );
    pages = withTripPage(pages, page: above, entry: entry(above, null));

    expect(openTripSittingFor(pages, 't1')!.page, same(above));
    pages = withTripPage(pages, page: above, entry: null);
    expect(openTripSittingFor(pages, 't1')!.page, same(below));
  });
}
