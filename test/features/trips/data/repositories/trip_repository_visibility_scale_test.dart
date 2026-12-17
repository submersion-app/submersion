import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// A trip's own visibility scale (issue #5543) round-trips through both
/// trip mappers, and moving off Custom keeps the custom thresholds.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Trip trip({VisibilityScalePreset? preset}) => Trip(
    id: '',
    name: 'Red Sea',
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: preset,
  );

  test('a preset round-trips through both mappers', () async {
    final repo = TripRepository();
    final created = await repo.createTrip(
      trip(preset: VisibilityScalePreset.coldWater),
    );
    final byId = await repo.getTripById(created.id);
    expect(byId!.visibilityScalePreset, VisibilityScalePreset.coldWater);
    final withStats = await repo.getAllTripsWithStats();
    expect(
      withStats.single.trip.visibilityScalePreset,
      VisibilityScalePreset.coldWater,
    );
  });

  test('custom thresholds survive a move to a preset', () async {
    final repo = TripRepository();
    final created = await repo.createTrip(trip());
    await repo.updateTrip(
      created.copyWith(
        visibilityScalePreset: VisibilityScalePreset.custom,
        visibilityExcellentM: 8,
        visibilityGoodM: 4,
        visibilityModerateM: 1.5,
      ),
    );
    final custom = await repo.getTripById(created.id);
    expect(custom!.visibilityScalePreset, VisibilityScalePreset.custom);
    expect(custom.visibilityExcellentM, 8);
    expect(custom.visibilityGoodM, 4);
    expect(custom.visibilityModerateM, 1.5);

    await repo.updateTrip(
      custom.copyWith(visibilityScalePreset: VisibilityScalePreset.tropical),
    );
    final tropical = await repo.getTripById(created.id);
    expect(tropical!.visibilityScalePreset, VisibilityScalePreset.tropical);
    expect(tropical.visibilityModerateM, 1.5);

    await repo.updateTrip(tropical.copyWith(visibilityScalePreset: null));
    expect((await repo.getTripById(created.id))!.visibilityScalePreset, isNull);
  });

  test('an unknown stored preset reads as none', () async {
    final repo = TripRepository();
    final created = await repo.createTrip(trip());
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "UPDATE trips SET visibility_scale = 'abyssal' WHERE id = ?",
      [created.id],
    );
    expect((await repo.getTripById(created.id))!.visibilityScalePreset, isNull);
    final withStats = await repo.getAllTripsWithStats();
    expect(withStats.single.trip.visibilityScalePreset, isNull);
  });
}
