import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';

import '../../helpers/test_database.dart';
import '../../../tool/demo_data/src/seeders/costs_seeder.dart';
import '../../../tool/demo_data/src/seeders/demo_seeding.dart';
import '../../../tool/demo_data/src/seeders/seed_context.dart';
import 'seed_harness.dart';

/// The demo trips' costs: a package its dives used, and a course paid on a
/// trip (issue #5959).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(tearDownTestDatabase);

  test('a package has its dives and a course its cost line', () async {
    final ctx = await seedContext();
    for (final seeder in demoSeeders()) {
      await seeder.seed(ctx);
      if (seeder is CostsSeeder) break;
    }

    final repository = TripCostRepository();
    final byId = {for (final d in ctx.plan.dives) ctx.diveId(d.number): d};
    var packages = 0;
    for (final trip in ctx.plan.trips.where((t) => t.centerIds.isNotEmpty)) {
      final lines = await repository.getForTrip(
        trip.id,
        diverId: DemoSeedContext.diverId,
        includeSideTrips: false,
      );
      final package = lines.firstWhere((l) => l.kind == PriceKind.divePackage);
      packages++;
      expect(package.divesEach, 10);
      expect(package.diveIds.length, lessThanOrEqualTo(package.divesCovered));
      for (final id in package.diveIds) {
        expect(byId[id]!.tripId, trip.id);
        expect(ctx.centerId(byId[id]!.centerId!), package.diveCenterId);
      }
      expect(package.diveIds, isNotEmpty, reason: trip.id);
    }
    expect(packages, greaterThan(0));

    final courseLines = await repository.getCourseLines();
    expect(courseLines, isNotEmpty);
    expect(courseLines.every((l) => l.isPaid), isTrue);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
