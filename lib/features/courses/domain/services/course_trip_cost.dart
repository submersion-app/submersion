import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// What a course's trip cost lines of one status come to: an amount per
/// currency, in code order, and the trips they are on.
class CourseTripCostPart {
  final List<({String currency, double amount})> amounts;
  final List<({String id, String name})> trips;

  const CourseTripCostPart({this.amounts = const [], this.trips = const []});

  bool get isEmpty => amounts.isEmpty;
}

/// What trip cost lines pay for a course (issue #5959). While any is
/// [paid], they are the course's cost and the typed one is set aside.
class CourseTripCosts {
  final CourseTripCostPart paid;
  final CourseTripCostPart planned;

  const CourseTripCosts({
    this.paid = const CourseTripCostPart(),
    this.planned = const CourseTripCostPart(),
  });
}

/// The costs of the course [lines] pay for: a deposit and its balance add
/// up within one currency, and never across two. [tripNames] names the
/// trips by id; a missing currency is [defaultCurrency].
CourseTripCosts courseTripCosts(
  List<TripCost> lines,
  Map<String, String> tripNames,
  String defaultCurrency,
) {
  CourseTripCostPart part(bool paid) {
    final byCurrency = <String, double>{};
    final trips = <String, String>{};
    for (final line in lines) {
      if (line.isPaid != paid) continue;
      final code = normalizeCurrencyCode(
        line.currency ?? '',
        fallback: defaultCurrency,
      );
      byCurrency[code] = (byCurrency[code] ?? 0) + line.total;
      trips[line.tripId] = tripNames[line.tripId] ?? '';
    }
    return CourseTripCostPart(
      amounts: [
        for (final code in byCurrency.keys.toList()..sort())
          (currency: code, amount: byCurrency[code]!),
      ],
      trips: [for (final e in trips.entries) (id: e.key, name: e.value)],
    );
  }

  return CourseTripCosts(paid: part(true), planned: part(false));
}

/// [course] with the cost its paid trip lines set, for a row that shows it:
/// the first currency's, as a row has room for one. Never for saving: the
/// typed cost stays the course's own.
Course courseShowingTripCost(Course course, CourseTripCosts? costs) {
  final first = costs?.paid.amounts.firstOrNull;
  return first == null
      ? course
      : course.copyWith(cost: first.amount, costCurrency: first.currency);
}
