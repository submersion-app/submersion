import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_choice_sections.dart';

void main() {
  final stamp = DateTime(2026, 1, 1);
  Trip trip(
    String id,
    String name,
    DateTime start,
    DateTime end, {
    String? location,
  }) => Trip(
    id: id,
    name: name,
    startDate: start,
    endDate: end,
    location: location,
    createdAt: stamp,
    updatedAt: stamp,
  );

  // Newest first, as the trip list reads them.
  final liveaboard = trip(
    'l',
    'Liveaboard',
    DateTime(2026, 3, 9),
    DateTime(2026, 3, 12),
  );
  final redSea = trip(
    'r',
    'Red Sea',
    DateTime(2026, 3, 7),
    DateTime(2026, 3, 14),
    location: 'Hurghada',
  );
  final bonaire = trip(
    'b',
    'Bonaire',
    DateTime(2025, 6, 1),
    DateTime(2025, 6, 10),
  );
  final all = [liveaboard, redSea, bonaire];

  test('with no dive day, every trip is listed as it came', () {
    final sections = tripChoiceSections(all);
    expect(sections.covering, isEmpty);
    expect(sections.others, all);
  });

  test('trips covering the dive day come first, in their own order', () {
    final sections = tripChoiceSections(all, day: DateTime(2026, 3, 10, 14));
    expect(sections.covering, [liveaboard, redSea]);
    expect(sections.others, [bonaire]);
  });

  test('a day only one trip covers', () {
    final sections = tripChoiceSections(all, day: DateTime(2026, 3, 13));
    expect(sections.covering, [redSea]);
    expect(sections.others, [liveaboard, bonaire]);
  });

  test('a search keeps the trips whose name or place matches', () {
    expect(tripChoiceSections(all, query: 'bon').others, [bonaire]);
    expect(tripChoiceSections(all, query: 'HURG').others, [redSea]);
  });

  test('a search ignores accents', () {
    final cote = trip(
      'c',
      "Côte d'Azur",
      DateTime(2024, 7, 1),
      DateTime(2024, 7, 5),
    );
    expect(tripChoiceSections([...all, cote], query: 'cote').others, [cote]);
  });

  test('a search narrows both sections', () {
    final sections = tripChoiceSections(
      all,
      day: DateTime(2026, 3, 10),
      query: 'red',
    );
    expect(sections.covering, [redSea]);
    expect(sections.others, isEmpty);
  });

  test('a blank search keeps every trip', () {
    expect(tripChoiceSections(all, query: '   ').others, all);
  });

  test('no trips is no sections', () {
    final sections = tripChoiceSections(const [], day: DateTime(2026, 3, 10));
    expect(sections.isEmpty, isTrue);
  });

  test('search is offered once the list is long', () {
    expect(tripSearchOffered(kTripSearchThreshold - 1), isFalse);
    expect(tripSearchOffered(kTripSearchThreshold), isTrue);
  });
}
