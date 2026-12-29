import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/domain/services/trip_site_wish_status.dart';

final _t0 = DateTime(2026, 12, 1);

TripSiteWish _wish(
  String id,
  String siteId, {
  DateTime? checkedOffAt,
  int addedDay = 0,
}) => TripSiteWish(
  id: id,
  tripId: 'trip',
  siteId: siteId,
  checkedOffAt: checkedOffAt,
  createdAt: _t0.add(Duration(days: addedDay)),
  updatedAt: _t0,
);

Dive _dive(String id, String siteId, int day, {bool planned = false}) => Dive(
  id: id,
  dateTime: _t0.add(Duration(days: day)),
  site: DiveSite(id: siteId, name: siteId),
  isPlanned: planned,
);

void main() {
  group('tripSiteWishStatus', () {
    test('a site with no dive on the trip is wished', () {
      final status = tripSiteWishStatus(_wish('w', 'reef'), [
        _dive('d', 'wall', 1),
      ], const {});
      expect(status.state, TripSiteWishState.wished);
      expect(status.state.isDone, isFalse);
    });

    test('an undived plan at the site plans it', () {
      final status = tripSiteWishStatus(
        _wish('w', 'reef'),
        [_dive('p', 'reef', 2, planned: true)],
        const {'p'},
      );
      expect(status.state, TripSiteWishState.planned);
      expect(status.plannedDives.map((d) => d.id), ['p']);
      expect(status.loggedDives, isEmpty);
    });

    test('a logged dive at the site meets it, ahead of a plan', () {
      final status = tripSiteWishStatus(
        _wish('w', 'reef'),
        [
          _dive('later', 'reef', 3),
          _dive('p', 'reef', 4, planned: true),
          _dive('first', 'reef', 1),
        ],
        const {'p'},
      );
      expect(status.state, TripSiteWishState.dived);
      expect(status.state.isDone, isTrue);
      expect(status.loggedDives.map((d) => d.id), ['first', 'later']);
    });

    test('a plan the read does not name undived counts as dived', () {
      // A plan mirrored from a buddy's logged dive happened (issue #3924).
      final status = tripSiteWishStatus(_wish('w', 'reef'), [
        _dive('m', 'reef', 1, planned: true),
      ], const {});
      expect(status.state, TripSiteWishState.dived);
    });

    test('a tick meets a wish with no logged dive, over a plan', () {
      final status = tripSiteWishStatus(
        _wish('w', 'reef', checkedOffAt: _t0),
        [_dive('p', 'reef', 2, planned: true)],
        const {'p'},
      );
      expect(status.state, TripSiteWishState.checkedOff);
      expect(status.state.isDone, isTrue);
    });

    test('a logged dive outranks a tick', () {
      final status = tripSiteWishStatus(_wish('w', 'reef', checkedOffAt: _t0), [
        _dive('d', 'reef', 2),
      ], const {});
      expect(status.state, TripSiteWishState.dived);
    });
  });

  test('orderTripSiteWishes puts open wishes first, each in added order', () {
    final wishes = [
      _wish('c', 'c', addedDay: 2),
      _wish('a', 'a', addedDay: 0),
      _wish('b', 'b', addedDay: 1),
      _wish('d', 'd', addedDay: 3),
    ];
    final done = {'a', 'd'};
    final ordered = orderTripSiteWishes(
      wishes,
      (w) => done.contains(w.id)
          ? TripSiteWishState.dived
          : TripSiteWishState.wished,
    );
    expect(ordered.map((w) => w.id), ['b', 'c', 'a', 'd']);
  });

  group('wishPlanDate', () {
    final trip = (
      startDate: DateTime(2026, 12, 5),
      endDate: DateTime(2026, 12, 12),
    );

    test('before the trip, its first day', () {
      expect(
        wishPlanDate(trip, DateTime(2026, 11, 28, 9)),
        DateTime(2026, 12, 5),
      );
    });

    test('during the trip, today', () {
      expect(
        wishPlanDate(trip, DateTime(2026, 12, 8, 17, 30)),
        DateTime(2026, 12, 8),
      );
    });

    test('after the trip, its first day', () {
      expect(wishPlanDate(trip, DateTime(2027, 1, 2)), DateTime(2026, 12, 5));
    });
  });
}
