import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_dive_choice.dart';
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

  /// How many more dives at the line's centre could go on it: those with no
  /// cost of their own and on no other line, up to what it has left.
  final int moreAtCenter;

  const TripCostLineEntry(
    this.cost, {
    this.sideTripName,
    this.moreAtCenter = 0,
  });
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

/// A dive on a side trip that a paid line on its larger trip covers (issue
/// #5959). Shown so the dive is not missed, with no amount: the money is
/// counted on the larger trip.
class TripCostCoveredDiveEntry extends TripCostEntry {
  final String diveId;
  final int? diveNumber;
  final TripCost line;

  /// The larger trip, or null when the diver cannot see it.
  final String? tripName;

  const TripCostCoveredDiveEntry({
    required this.diveId,
    required this.diveNumber,
    required this.line,
    required this.tripName,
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

  /// How many dives the paid lines still have left between them.
  final int packageDivesLeft;

  const TripCostSummary({
    required this.entries,
    required this.totals,
    this.packageDivesLeft = 0,
  });
}

/// The Costs list of the trip [tabTripId] from the active diver's [lines],
/// the trip's [fills] and its logged [dives] (side trips' included, as the
/// caller gathers them). A blank or missing currency is [defaultCurrency].
///
/// A dive on a paid line has no cost of its own here: the line's price
/// already holds it, so it counts once however many of its dives are used
/// (issue #5959). On a planned line its typed cost still counts. For a side
/// trip, [parentLines] are the lines on its larger trip, [parentTripName].
///
/// The lines come in [sortedTripCosts] order, alphabetised by [titleOf]
/// (the title each row shows), ahead of the fills and dives rows.
TripCostSummary buildTripCostSummary({
  required List<TripCost> lines,
  required List<TripCylinderEvent> fills,
  required List<TripCostDive> dives,
  required String tabTripId,
  required String defaultCurrency,
  List<TripCost> parentLines = const [],
  String? parentTripName,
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

  final onOwnLine = {for (final line in lines) ...line.diveIds};
  final covered = {
    for (final line in lines)
      if (line.setsDiveCost) ...line.diveIds,
  };
  // A dive moved to a line here is no longer on the larger trip's, though
  // the store says so until the page is saved.
  final parentLineOf = {
    for (final line in parentLines)
      if (line.setsDiveCost)
        for (final id in line.diveIds)
          if (!onOwnLine.contains(id)) id: line,
  };
  final costed = [
    for (final dive in dives)
      if (dive.cost != null &&
          !covered.contains(dive.id) &&
          !parentLineOf.containsKey(dive.id))
        dive,
  ];
  for (final dive in costed) {
    add(paid, code(dive.currency), dive.cost!);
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
        TripCostLineEntry(
          line,
          sideTripName: sideTripNames[line.tripId],
          moreAtCenter: suggestedPackageDives(
            line: line,
            assignable: assignableDives(line, dives, tabTripId: tabTripId),
            otherLines: [
              for (final other in [...lines, ...parentLines])
                if (other.id != line.id) other,
            ],
          ).length,
        ),
      for (final entry in fillTotals)
        TripCostFillEntry(
          fills: fillCounts[entry.key] ?? 0,
          amount: entry.value,
          currency: entry.key,
        ),
      for (final dive in costed)
        TripCostDiveEntry(
          diveId: dive.id,
          diveNumber: dive.number,
          amount: dive.cost!,
          currency: code(dive.currency),
        ),
      for (final dive in dives)
        if (parentLineOf[dive.id] case final line?)
          TripCostCoveredDiveEntry(
            diveId: dive.id,
            diveNumber: dive.number,
            line: line,
            tripName: parentTripName,
          ),
    ],
    packageDivesLeft: lines
        .where((line) => line.isPaid)
        .fold(0, (sum, line) => sum + line.divesLeft),
    totals: [
      for (final c in currencies)
        TripCurrencyTotal(
          currency: c,
          paid: paid[c] ?? 0,
          planned: planned[c] ?? 0,
          perDive: dives.isNotEmpty && (paid[c] ?? 0) > 0
              ? paid[c]! / dives.length
              : null,
        ),
    ],
  );
}
