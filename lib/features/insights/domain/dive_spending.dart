import 'package:submersion/core/utils/currency.dart';

/// One sum of money a diver spent on diving (issue #5286): a paid trip
/// line, a trip fill with a cost, a fill card, or a dive's own cost. Planned
/// lines are never sources.
class SpendingSource {
  final double amount;

  /// ISO 4217 code; null is the diver's default currency.
  final String? currency;

  /// What files it under a year: a line's paid-on date, a fill's date, a
  /// dive's date.
  final DateTime date;
  final String? centerId;

  /// The trip it was spent on, if any.
  final String? tripId;

  /// The dive it is the own cost of, for a dive cost.
  final String? diveId;

  /// For a trip line that covers dives, how many (issue #5959); 0 otherwise.
  final int divesCovered;

  /// The dives that used the line. Their own costs are not sources: the
  /// line's amount already holds them.
  final List<String> lineDiveIds;

  /// The price of a fill card (issue #6093). It pays for fills on many dives,
  /// some not dived yet, and using a card does not make a dive count here, so
  /// it is in the totals and never in the per-dive figure.
  final bool isFillCard;

  const SpendingSource({
    required this.amount,
    required this.currency,
    required this.date,
    this.centerId,
    this.tripId,
    this.diveId,
    this.divesCovered = 0,
    this.lineDiveIds = const [],
    this.isFillCard = false,
  });
}

/// What diving cost in one currency.
class CurrencySpending {
  final String currency;
  final double total;

  /// [total] less any fill cards, over the dives that have a cost behind
  /// them; null with none.
  final double? perDive;

  /// Spending per year, oldest first.
  final List<(int, double)> byYear;

  /// Spending per centre (null: no centre), largest first.
  final List<(String?, double)> byCenter;

  const CurrencySpending({
    required this.currency,
    required this.total,
    required this.perDive,
    required this.byYear,
    required this.byCenter,
  });
}

/// The Dive spending report: one entry per currency, the largest total
/// first, because amounts never add across currencies.
class DiveSpending {
  final List<CurrencySpending> byCurrency;

  const DiveSpending({required this.byCurrency});
}

/// Builds the report from [sources]. Per dive divides by the dives that
/// have a cost behind them, not by every dive logged: the logged dives of
/// each trip with trip money in that currency ([loggedDivesByTrip]), plus
/// each dive with its own cost that is not on such a trip. A diver with
/// thousands of dives and one costed trip sees what that trip's dives cost.
/// A fill card's price is left out of the figure
/// ([SpendingSource.isFillCard]).
///
/// A trip's count holds its side trips' dives ([parentOfTrip] names each
/// side trip's parent), so a side trip inside a trip with money in the same
/// currency adds no dives of its own.
DiveSpending buildDiveSpending({
  required List<SpendingSource> sources,
  required Map<String, int> loggedDivesByTrip,
  Map<String, String> parentOfTrip = const {},
  required String defaultCurrency,
}) {
  final byCurrency = <String, List<SpendingSource>>{};
  for (final s in sources) {
    final code = normalizeCurrencyCode(
      s.currency ?? '',
      fallback: defaultCurrency,
    );
    (byCurrency[code] ??= []).add(s);
  }
  final out = <CurrencySpending>[];
  for (final MapEntry(key: code, value: list) in byCurrency.entries) {
    final total = list.fold<double>(0, (sum, s) => sum + s.amount);
    final onDives = list
        .where((s) => !s.isFillCard)
        .fold<double>(0, (sum, s) => sum + s.amount);
    final trips = {
      for (final s in list)
        if (s.diveId == null && s.tripId != null) s.tripId!,
    };
    // The trips whose dives are counted whole: those with money, less side
    // trips whose parent is counted (its count holds theirs).
    final counted = {
      for (final t in trips)
        if (!trips.contains(parentOfTrip[t])) t,
    };
    bool covered(String? trip) =>
        trip != null &&
        (counted.contains(trip) || counted.contains(parentOfTrip[trip]));
    final ownDives = {
      for (final s in list)
        if (s.diveId != null && !covered(s.tripId)) s.diveId!,
    };
    final dives =
        counted.fold<int>(0, (n, t) => n + (loggedDivesByTrip[t] ?? 0)) +
        ownDives.length;
    final years = <int, double>{};
    final centers = <String?, double>{};
    for (final s in list) {
      years.update(s.date.year, (v) => v + s.amount, ifAbsent: () => s.amount);
      centers.update(s.centerId, (v) => v + s.amount, ifAbsent: () => s.amount);
    }
    out.add(
      CurrencySpending(
        currency: code,
        total: total,
        perDive: dives > 0 ? onDives / dives : null,
        byYear: [for (final y in years.keys.toList()..sort()) (y, years[y]!)],
        byCenter: [
          for (final e
              in centers.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
            (e.key, e.value),
        ],
      ),
    );
  }
  out.sort((a, b) {
    final byTotal = b.total.compareTo(a.total);
    return byTotal != 0 ? byTotal : a.currency.compareTo(b.currency);
  });
  return DiveSpending(byCurrency: out);
}
