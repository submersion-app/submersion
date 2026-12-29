import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

import 'seed_context.dart';

/// Centre price lists, centre tags and each trip's costs (issue #5286): a
/// package bought at the trip's first centre and paid, nitrox still planned.
/// The package holds the trip's dives at that centre, and a course taken on
/// the trip has its own paid line (issue #5959), so this runs after the dives
/// and the courses.
class CostsSeeder implements DemoSeeder {
  @override
  String get name => 'centre prices and trip costs';

  @override
  Future<void> seed(DemoSeedContext ctx) async {
    final created = ctx.plan.dives.first.start;
    final prices = DiveCenterPriceRepository();
    final centerTags = TagLinkRepository(TagScope.centers);
    var c = 0;
    for (final center in ctx.plan.centers) {
      final id = ctx.centerId(center.id);
      final single = 40.0 + 5 * (c % 4);
      var order = 0;
      Future<void> price(
        PriceKind kind,
        double amount, {
        int? dives,
        String? label,
      }) => prices.create(
        DiveCenterPrice(
          id: 'demo-price-$c-$order',
          diveCenterId: id,
          kind: kind,
          label: label,
          diveCount: dives,
          unit: kind.defaultUnit,
          amount: amount,
          currency: 'EUR',
          sortOrder: order++,
          createdAt: created,
          updatedAt: created,
        ),
      );
      await price(PriceKind.singleDive, single);
      await price(PriceKind.divePackage, single * 9, dives: 10);
      await price(PriceKind.nitrox, 8);
      await price(PriceKind.gearRental, 25, label: 'Full kit');
      await centerTags.replaceTags(id, [
        ctx.tags[c.isEven ? 'Go back' : 'Favourite']!,
      ], notify: false);
      c++;
    }

    final costs = TripCostRepository();
    for (final t in ctx.plan.trips) {
      if (t.centerIds.isEmpty) continue;
      final center = ctx.centerId(t.centerIds.first);
      final tripDives = ctx.plan.dives.where((d) => d.tripId == t.id).toList();
      final dives = tripDives.length;
      final paidOn = DateTime.utc(t.start.year, t.start.month, t.start.day);
      final centerPrices = await prices.getForCenter(center);
      final package = centerPrices.firstWhere(
        (p) => p.kind == PriceKind.divePackage,
      );
      final nitrox = centerPrices.firstWhere((p) => p.kind == PriceKind.nitrox);
      final packages = (dives / package.diveCount!).ceil().clamp(1, 99);
      await costs.create(
        TripCost(
          id: 'demo-trip-cost-${t.id}-package',
          tripId: t.id,
          diverId: DemoSeedContext.diverId,
          diveCenterId: center,
          sourcePriceId: package.id,
          kind: PriceKind.divePackage,
          description: '10-dive package',
          quantity: packages.toDouble(),
          divesEach: package.diveCount,
          diveIds: [
            for (final d
                in tripDives
                    .where((d) => d.centerId == t.centerIds.first)
                    .take(packages * package.diveCount!))
              ctx.diveId(d.number),
          ],
          unitAmount: package.amount,
          currency: 'EUR',
          status: TripCostStatus.paid,
          paidOn: paidOn,
          createdAt: t.start,
          updatedAt: t.start,
        ),
      );
      await costs.create(
        TripCost(
          id: 'demo-trip-cost-${t.id}-nitrox',
          tripId: t.id,
          diverId: DemoSeedContext.diverId,
          diveCenterId: center,
          sourcePriceId: nitrox.id,
          kind: PriceKind.nitrox,
          description: 'Nitrox',
          quantity: dives.toDouble(),
          unitAmount: nitrox.amount,
          currency: 'EUR',
          status: TripCostStatus.planned,
          sortOrder: 1,
          createdAt: t.start,
          updatedAt: t.start,
        ),
      );
      final courseIds = {for (final d in tripDives) ?d.courseId};
      var order = 2;
      for (final course in ctx.plan.courses.where(
        (c) => courseIds.contains(c.id),
      )) {
        await costs.create(
          TripCost(
            id: 'demo-trip-cost-${t.id}-${course.id}',
            tripId: t.id,
            diverId: DemoSeedContext.diverId,
            diveCenterId: center,
            kind: PriceKind.course,
            description: course.name,
            unitAmount: 390,
            currency: 'EUR',
            status: TripCostStatus.paid,
            paidOn: paidOn,
            sortOrder: order++,
            courseId: course.id,
            createdAt: t.start,
            updatedAt: t.start,
          ),
        );
      }
    }
  }
}
