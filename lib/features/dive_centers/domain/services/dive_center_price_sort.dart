import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// Orders single-dive prices for comparing centres (issue #5286). Amounts
/// never compare across currencies, so prices group by currency first: the
/// diver's [defaultCurrency] (which a price with no currency is in), then
/// the others by code. Within a currency the cheaper comes first, and a
/// centre with no price comes last.
int compareBySingleDivePrice(
  DiveCenterPrice? a,
  DiveCenterPrice? b, {
  required String defaultCurrency,
}) {
  if (a == null || b == null) {
    if (a == null && b == null) return 0;
    return a == null ? 1 : -1;
  }
  final home = defaultCurrency.toUpperCase();
  final ca = (a.currency ?? home).toUpperCase();
  final cb = (b.currency ?? home).toUpperCase();
  if (ca != cb) {
    if (ca == home) return -1;
    if (cb == home) return 1;
    return ca.compareTo(cb);
  }
  return a.amount.compareTo(b.amount);
}

/// Each centre's single-dive price to show and sort by: of its single-dive
/// prices, the first by [compareBySingleDivePrice].
Map<String, DiveCenterPrice> cheapestSingleDiveByCenter(
  Iterable<DiveCenterPrice> prices, {
  required String defaultCurrency,
}) {
  final best = <String, DiveCenterPrice>{};
  for (final p in prices) {
    if (p.kind != PriceKind.singleDive) continue;
    final current = best[p.diveCenterId];
    if (current == null ||
        compareBySingleDivePrice(p, current, defaultCurrency: defaultCurrency) <
            0) {
      best[p.diveCenterId] = p;
    }
  }
  return best;
}
