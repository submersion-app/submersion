import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/presentation/editing/trip_site_wishes_sitting.dart';

final _t0 = DateTime(2026, 12, 1);

TripSiteWish _wish(String id, String siteId, {DateTime? checkedOffAt}) =>
    TripSiteWish(
      id: id,
      tripId: 'trip',
      siteId: siteId,
      checkedOffAt: checkedOffAt,
      createdAt: _t0,
      updatedAt: _t0,
    );

void main() {
  test('withSiteWished adds a wish for a new site', () {
    final now = DateTime(2026, 12, 2);
    final next = withSiteWished(
      [_wish('a', 'reef')],
      tripId: 'trip',
      siteId: 'wall',
      now: now,
    );
    expect(next.map((w) => w.siteId), ['reef', 'wall']);
    // The same id on every device that makes this wish.
    expect(next.last.id, tripSiteWishId('trip', 'wall'));
    expect(next.last.createdAt, now);
    expect(next.last.isCheckedOff, isFalse);
  });

  test('withSiteWished leaves a site already wished for alone', () {
    final wishes = [_wish('a', 'reef')];
    final next = withSiteWished(
      wishes,
      tripId: 'trip',
      siteId: 'reef',
      now: _t0,
    );
    expect(identical(next, wishes), isTrue);
  });

  test('withWishCheckedOff ticks one wish and keeps an earlier tick', () {
    final earlier = DateTime(2026, 11, 30);
    final now = DateTime(2026, 12, 3);
    final next = withWishCheckedOff(
      [_wish('a', 'reef'), _wish('b', 'wall', checkedOffAt: earlier)],
      'a',
      checked: true,
      now: now,
    );
    expect(next[0].checkedOffAt, now);
    expect(next[1].checkedOffAt, earlier);

    final again = withWishCheckedOff(next, 'b', checked: true, now: now);
    expect(again[1].checkedOffAt, earlier);
  });

  test('withWishCheckedOff takes a tick back', () {
    final next = withWishCheckedOff(
      [_wish('a', 'reef', checkedOffAt: _t0)],
      'a',
      checked: false,
      now: _t0,
    );
    expect(next.single.isCheckedOff, isFalse);
  });

  test('withoutWish removes only that wish', () {
    final next = withoutWish([_wish('a', 'reef'), _wish('b', 'wall')], 'a');
    expect(next.map((w) => w.id), ['b']);
  });
}
