import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// A dive's trip carries the trip's own visibility scale (issue #5543), so
/// the dive form can stand it in while the trip's scale is read.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> seed() async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, visibility_scale, '
      'visibility_excellent_m, visibility_good_m, visibility_moderate_m, '
      'created_at, updated_at) '
      "VALUES ('red', 'Red Sea', 0, 0, 'custom', 25, 12, 5, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, trip_id, created_at, '
      "updated_at) VALUES ('d1', 0, 'red', 0, 0)",
    );
  }

  void expectScale(dynamic trip) {
    expect(trip.visibilityScalePreset, VisibilityScalePreset.custom);
    expect(trip.visibilityExcellentM, 25);
    expect(trip.visibilityGoodM, 12);
    expect(trip.visibilityModerateM, 5);
  }

  test('a dive read by id carries its trip\'s scale', () async {
    await seed();
    final dive = await DiveRepository().getDiveById('d1');
    expectScale(dive!.trip);
  });

  test('a dive read in a list carries its trip\'s scale', () async {
    await seed();
    final dives = await DiveRepository().getAllDives();
    expectScale(dives.single.trip);
  });
}
