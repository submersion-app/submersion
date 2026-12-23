import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_order.dart';

/// One row of a trip's Costs list (issue #5286).
sealed class TripCostEntry {
  const TripCostEntry();
}

/// A cost line the diver entered, planned or paid. [sideTripName] names
/// the side trip it belongs to when it is not the trip's own.
class TripCostLineEntry extends TripCostEntry {
  final TripCost cost;
  final String? sideTripName;

  const TripCostLineEntry(this.cost, {this.sideTripName});
}

/// The cylinder fills of the trip that carry a cost, in one currency: read
/// here, edited in Cylinders. Fills bought as a package are left out, as
/// the fill totals leave them out.
class TripCostFillEntry extends TripCostEntry {
  final int fills;
  final double amount;
  final String currency;

  const TripCostFillEntry({
    required this.fills,
    required this.amount,
    required this.currency,
  });
}

/// A dive on the trip with a cost of its own: read here, edited on the dive.
class TripCostDiveEntry extends TripCostEntry {
  final String diveId;
  final int? diveNumber;
  final double amount;
  final String currency;

  const TripCostDiveEntry({
    required this.diveId,
    required this.diveNumber,
    required this.amount,
    required this.currency,
  });
}

/// A dive's own cost as the summary reads it.
typedef TripDiveCost = ({
  String diveId,
  int? diveNumber,
  double amount,
  String? currency,
});

/// A trip's money in one currency. Amounts never add across currencies.
class TripCurrencyTotal {
  final String currency;

  /// Paid lines, fills with a cost and dives' own costs.
  final double paid;

  /// Planned lines: an estimate, never money spent.
  final double planned;

  /// [paid] over the trip's logged dives; null with none logged or nothing
  /// paid.
  final double? perDive;

  const TripCurrencyTotal({
    required this.currency,
    required this.paid,
    required this.planned,
    required this.perDive,
  });
}

/// What a trip's Costs list shows: its rows and a total per currency.
class TripCostSummary {
  final List<TripCostEntry> entries;
  final List<TripCurrencyTotal> totals;

  const TripCostSummary({required this.entries, required this.totals});
}

/// The Costs list of a trip from the active diver's [lines], the trip's
/// [fills] and the [diveCosts] of its dives (side trips' included, as the
/// caller gathers them). A blank or missing currency is [defaultCurrency].
/// The lines come in [sortedTripCosts] order, alphabetised by [titleOf]
/// (the title each row shows), ahead of the fills and dives rows.
TripCostSummary buildTripCostSummary({
  required List<TripCost> lines,
  required List<TripCylinderEvent> fills,
  required List<TripDiveCost> diveCosts,
  required int loggedDives,
  required String defaultCurrency,
  Map<String, String> sideTripNames = const {},
  String Function(TripCost cost)? titleOf,
}) {
  String code(String? c) =>
      normalizeCurrencyCode(c ?? '', fallback: defaultCurrency);
  final costedFills = [
    for (final f in fills)
      if (f.kind == TripCylinderEventKind.fill &&
          !f.isPackage &&
          f.cost != null)
        f,
  ];
  final fillTotals = sumByCurrency(
    costedFills,
    amountOf: (f) => f.cost,
    currencyOf: (f) => f.currency ?? '',
    fallbackCode: defaultCurrency,
  );
  final fillCounts = <String, int>{};
  for (final f in costedFills) {
    fillCounts.update(code(f.currency), (n) => n + 1, ifAbsent: () => 1);
  }

  final paid = <String, double>{};
  final planned = <String, double>{};
  void add(Map<String, double> into, String currency, double amount) =>
      into[currency] = (into[currency] ?? 0) + amount;
  for (final line in lines) {
    add(line.isPaid ? paid : planned, code(line.currency), line.total);
  }
  for (final entry in fillTotals) {
    add(paid, entry.key, entry.value);
  }
  for (final dive in diveCosts) {
    add(paid, code(dive.currency), dive.amount);
  }

  final currencies = {...paid.keys, ...planned.keys}.toList()
    ..sort((a, b) {
      final byPaid = (paid[b] ?? 0).compareTo(paid[a] ?? 0);
      if (byPaid != 0) return byPaid;
      final byPlanned = (planned[b] ?? 0).compareTo(planned[a] ?? 0);
      return byPlanned != 0 ? byPlanned : a.compareTo(b);
    });

  return TripCostSummary(
    entries: [
      for (final line in sortedTripCosts(lines, titleOf: titleOf))
        TripCostLineEntry(line, sideTripName: sideTripNames[line.tripId]),
      for (final entry in fillTotals)
        TripCostFillEntry(
          fills: fillCounts[entry.key] ?? 0,
          amount: entry.value,
          currency: entry.key,
        ),
      for (final dive in diveCosts)
        TripCostDiveEntry(
          diveId: dive.diveId,
          diveNumber: dive.diveNumber,
          amount: dive.amount,
          currency: code(dive.currency),
        ),
    ],
    totals: [
      for (final c in currencies)
        TripCurrencyTotal(
          currency: c,
          paid: paid[c] ?? 0,
          planned: planned[c] ?? 0,
          perDive: loggedDives > 0 && (paid[c] ?? 0) > 0
              ? paid[c]! / loggedDives
              : null,
        ),
    ],
  );
}
