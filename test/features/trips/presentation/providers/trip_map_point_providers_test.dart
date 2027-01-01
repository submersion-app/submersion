import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';

import '../../../../helpers/test_database.dart';

/// The trip maps follow writes to the tables their places come from
/// (issue #5886), with no restart and no manual refresh.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  /// Polls the provider until [settled] holds; the table tick reaches it
  /// through invalidateSelfWhen, a few event loop turns after the write.
  Future<Map<String, List<TripMapPoint>>> settle(
    bool Function(Map<String, List<TripMapPoint>> points) settled,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    var points = await container.read(tripMapPointsProvider.future);
    while (!settled(points) && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      points = await container.read(tripMapPointsProvider.future);
    }
    return points;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('T', 'T', 0, 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, latitude, longitude, created_at, '
      "updated_at) VALUES ('a', 'Blue Magic', -0.5, 130.6, 0, 0)",
    );
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
      ],
    );
    // An active listener keeps the auto-disposed provider and its table
    // subscriptions alive between reads.
    container.listen(tripMapPointsProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  test('a new wish shows without a restart', () async {
    expect(await container.read(tripMapPointsProvider.future), isEmpty);

    await db
        .into(db.tripSiteWishes)
        .insert(
          TripSiteWishesCompanion.insert(
            id: 'w1',
            tripId: 'T',
            siteId: 'a',
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    final points = await settle((p) => p.containsKey('T'));
    expect(points['T']!.single.label, 'Blue Magic');
  });

  test('a new itinerary stop shows without a restart', () async {
    expect(await container.read(tripMapPointsProvider.future), isEmpty);

    await db
        .into(db.tripItineraryDays)
        .insert(
          TripItineraryDaysCompanion.insert(
            id: 's1',
            tripId: 'T',
            dayNumber: 1,
            date: 0,
            portName: const Value('Sorong'),
            latitude: const Value(-0.88),
            longitude: const Value(131.26),
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    final points = await settle((p) => p.containsKey('T'));
    expect(points['T']!.single.label, 'Sorong');
  });

  test('a site given a position shows without a restart', () async {
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, created_at, updated_at) '
      "VALUES ('nowhere', 'Nowhere', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trip_site_wishes (id, trip_id, site_id, created_at, '
      "updated_at) VALUES ('w1', 'T', 'nowhere', 0, 0)",
    );
    expect(await container.read(tripMapPointsProvider.future), isEmpty);

    await (db.update(db.diveSites)..where((s) => s.id.equals('nowhere'))).write(
      const DiveSitesCompanion(latitude: Value(1.0), longitude: Value(2.0)),
    );

    final points = await settle((p) => p.containsKey('T'));
    expect(points['T']!.single.label, 'Nowhere');
  });
}
