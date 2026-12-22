import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// The most dives an estimate is worked out for. The mix is found over an
/// array as long as the dives, so a typo must not size it.
const int maxEstimateDives = 10000;

/// The most dives one package may cover, as the agent writes allow.
const int maxPackageDives = 1000;

/// One price taken [count] times in a [DiveMix].
class DiveMixItem {
  final DiveCenterPrice price;
  final int count;

  const DiveMixItem({required this.price, required this.count});

  double get total => price.amount * count;
}

/// A way to buy a trip's dives from one centre's prices, in one currency
/// (issue #5286).
class DiveMix {
  final List<DiveMixItem> items;
  final double total;

  /// How many dives the mix buys: at least the dives asked for, more when a
  /// package bigger than the need is cheaper.
  final int divesCovered;
  final String? currency;

  const DiveMix({
    required this.items,
    required this.total,
    required this.divesCovered,
    required this.currency,
  });
}

/// The rows that buy dives in [currency] (null matches only null).
List<DiveCenterPrice> _diveRows(
  List<DiveCenterPrice> prices,
  String? currency,
) => [
  for (final p in prices)
    if (p.currency == currency && p.divesCovered != null && p.amount >= 0) p,
];

/// The distinct currencies of the prices that buy dives, in first-seen
/// order: the choices a centre pricing dives in more than one offers.
List<String?> diveMixCurrencies(List<DiveCenterPrice> prices) {
  final seen = <String?>[];
  for (final p in prices) {
    if (p.divesCovered == null || p.amount < 0) continue;
    if (!seen.contains(p.currency)) seen.add(p.currency);
  }
  return seen;
}

/// The cheapest mix of single dives and packages in [currency] covering at
/// least [dives] dives, or null when [dives] is not positive or no price
/// buys dives in that currency.
///
/// Exact, by an unbounded knapsack over dive counts: `best[i]` is the least
/// it costs to buy exactly `i` dives, for `i` up to `dives + largest - 1`
/// (buying past that never helps). Ties go to fewer dives bought, then to
/// fewer items.
DiveMix? cheapestDiveMix(
  List<DiveCenterPrice> prices,
  int dives, {
  required String? currency,
}) {
  if (dives <= 0 || dives > maxEstimateDives) return null;
  final rows = [
    for (final r in _diveRows(prices, currency))
      if (r.divesCovered! <= maxPackageDives) r,
  ];
  if (rows.isEmpty) return null;
  final largest = rows
      .map((r) => r.divesCovered!)
      .reduce((a, b) => a > b ? a : b);
  final limit = dives + largest - 1;
  final best = List<double?>.filled(limit + 1, null)..[0] = 0;
  final items = List<int>.filled(limit + 1, 0);
  final pick = List<int>.filled(limit + 1, -1);
  for (var i = 1; i <= limit; i++) {
    for (var r = 0; r < rows.length; r++) {
      final size = rows[r].divesCovered!;
      if (size > i) continue;
      final before = best[i - size];
      if (before == null) continue;
      final cost = before + rows[r].amount;
      final count = items[i - size] + 1;
      final current = best[i];
      if (current == null ||
          cost < current - 1e-9 ||
          ((cost - current).abs() <= 1e-9 && count < items[i])) {
        best[i] = cost;
        items[i] = count;
        pick[i] = r;
      }
    }
  }
  int? chosen;
  for (var i = dives; i <= limit; i++) {
    final cost = best[i];
    if (cost == null) continue;
    final current = chosen == null ? null : best[chosen];
    // Strictly cheaper only: an equal cost later buys more dives.
    if (current == null || cost < current - 1e-9) chosen = i;
  }
  if (chosen == null) return null;
  final counts = <int, int>{};
  for (var i = chosen; i > 0; i -= rows[pick[i]].divesCovered!) {
    counts.update(pick[i], (c) => c + 1, ifAbsent: () => 1);
  }
  final ordered = counts.keys.toList()
    ..sort((a, b) => rows[b].divesCovered!.compareTo(rows[a].divesCovered!));
  return DiveMix(
    items: [
      for (final r in ordered) DiveMixItem(price: rows[r], count: counts[r]!),
    ],
    total: best[chosen]!,
    divesCovered: chosen,
    currency: currency,
  );
}

/// [dives] single dives at the cheapest single-dive price in [currency]:
/// the figure the suggestion is compared with. Null without a single-dive
/// price.
DiveMix? singlesOnlyMix(
  List<DiveCenterPrice> prices,
  int dives, {
  required String? currency,
}) {
  if (dives <= 0 || dives > maxEstimateDives) return null;
  final singles = [
    for (final p in _diveRows(prices, currency))
      if (p.kind == PriceKind.singleDive) p,
  ]..sort((a, b) => a.amount.compareTo(b.amount));
  if (singles.isEmpty) return null;
  final cheapest = singles.first;
  return DiveMix(
    items: [DiveMixItem(price: cheapest, count: dives)],
    total: cheapest.amount * dives,
    divesCovered: dives,
    currency: currency,
  );
}
