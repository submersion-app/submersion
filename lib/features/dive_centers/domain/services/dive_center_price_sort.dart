import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// What one dive costs at a centre, as the centre list shows and sorts it
/// (issues #5286, #5671): its single-dive price, or for a centre that sells
/// only packages, the cheapest per-dive rate of those.
class CenterListPrice extends Equatable {
  /// The price of one dive, in [currency].
  final double perDive;

  /// ISO 4217 code; null means the diver's default currency.
  final String? currency;

  /// Whether [perDive] is a package's rate rather than a single dive's, so
  /// the list says "from" in front of it.
  final bool fromPackage;

  const CenterListPrice({
    required this.perDive,
    this.currency,
    this.fromPackage = false,
  });

  CenterListPrice copyWith({
    double? perDive,
    Object? currency = _undefined,
    bool? fromPackage,
  }) => CenterListPrice(
    perDive: perDive ?? this.perDive,
    currency: currency == _undefined ? this.currency : currency as String?,
    fromPackage: fromPackage ?? this.fromPackage,
  );

  @override
  List<Object?> get props => [perDive, currency, fromPackage];
}

/// Orders per-dive prices for comparing centres. Amounts never compare
/// across currencies, so prices group by currency first: the diver's
/// [defaultCurrency] (which a price with no currency is in), then the
/// others by code. Within a currency the cheaper comes first, and a centre
/// with no price comes last.
int compareListPrices(
  CenterListPrice? a,
  CenterListPrice? b, {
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
  return a.perDive.compareTo(b.perDive);
}

/// Each centre's price to show and sort by. A single-dive price wins, the
/// first of a centre's by [compareListPrices]; a centre with none takes the
/// first of its package rates the same way. A centre with neither has no
/// entry.
Map<String, CenterListPrice> listPriceByCenter(
  Iterable<DiveCenterPrice> prices, {
  required String defaultCurrency,
}) {
  final singles = <String, CenterListPrice>{};
  final packages = <String, CenterListPrice>{};
  for (final p in prices) {
    // Null for anything that is not dives, and for a package of no dives.
    final perDive = p.perDiveAmount;
    if (perDive == null) continue;
    final fromPackage = p.kind == PriceKind.divePackage;
    final best = fromPackage ? packages : singles;
    final candidate = CenterListPrice(
      perDive: perDive,
      currency: p.currency,
      fromPackage: fromPackage,
    );
    final current = best[p.diveCenterId];
    if (current == null ||
        compareListPrices(
              candidate,
              current,
              defaultCurrency: defaultCurrency,
            ) <
            0) {
      best[p.diveCenterId] = candidate;
    }
  }
  return {...packages, ...singles};
}

const Object _undefined = Object();
