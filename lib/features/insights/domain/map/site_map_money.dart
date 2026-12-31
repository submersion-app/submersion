import 'dart:math' as math;

import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

/// One dive the Insights map can place money on: its site, and the trip it
/// belongs to, if any.
typedef SiteMapDive = ({String diveId, String siteId, String? tripId});

/// The money on each site, per currency: currency to siteId to (amount,
/// dives with money behind them).
///
/// A dive's own cost lands on that dive. A trip's money (its paid lines and
/// its fills) is split evenly over all of the trip's logged dives
/// ([loggedDivesByTrip], whose counts hold side trips' dives), so a dive
/// takes a share of its own trip's money and of its trip's parent's. A line
/// that covers dives (issue #5959) lands a share on each dive that used it
/// first, and only what is left of it is split that way. The
/// split is over every logged dive, never only the ones in [dives], so a
/// filter cannot inflate a dive's share. A trip with no logged dives lands
/// nothing; neither does a share on a dive that is not in [dives]. Amounts
/// never add across currencies; codes are normalized, and a null or blank
/// one is [defaultCurrency].
Map<String, Map<String, SumCount>> siteMoneyByCurrency({
  required List<SpendingSource> sources,
  required Map<String, int> loggedDivesByTrip,
  required Map<String, String> parentOfTrip,
  required List<SiteMapDive> dives,
  required String defaultCurrency,
}) {
  // currency -> diveId -> amount
  final byDive = <String, Map<String, double>>{};
  final dive = {for (final d in dives) d.diveId: d};

  void land(String currency, String diveId, double amount) {
    final perDive = byDive[currency] ??= {};
    perDive[diveId] = (perDive[diveId] ?? 0) + amount;
  }

  // The dives each trip's money is shared over: a dive belongs under its
  // own trip and under that trip's parent. Built once, so each source walks
  // only its own trip's dives, not the whole log.
  final byOwner = <String, List<String>>{};
  for (final d in dives) {
    final t = d.tripId;
    if (t == null) continue;
    (byOwner[t] ??= []).add(d.diveId);
    final parent = parentOfTrip[t];
    if (parent != null && parent != t) (byOwner[parent] ??= []).add(d.diveId);
  }

  for (final s in sources) {
    // As the Dive spending report groups them: trimmed, upper case, and a
    // missing or blank code is the diver's default.
    final currency = normalizeCurrencyCode(
      s.currency ?? '',
      fallback: defaultCurrency,
    );
    final diveId = s.diveId;
    final tripId = s.tripId;
    if (diveId != null) {
      if (dive.containsKey(diveId)) land(currency, diveId, s.amount);
      continue;
    }
    var rest = s.amount;
    if (s.divesCovered > 0 && s.lineDiveIds.isNotEmpty) {
      final perDive = s.amount / math.max(s.divesCovered, s.lineDiveIds.length);
      for (final id in s.lineDiveIds) {
        if (dive.containsKey(id)) land(currency, id, perDive);
      }
      final left = s.divesCovered - s.lineDiveIds.length;
      rest = left > 0 ? perDive * left : 0;
    }
    if (tripId == null || rest <= 0) continue;
    final logged = loggedDivesByTrip[tripId] ?? 0;
    if (logged <= 0) continue;
    final share = rest / logged;
    for (final diveId in byOwner[tripId] ?? const <String>[]) {
      land(currency, diveId, share);
    }
  }

  final result = <String, Map<String, SumCount>>{};
  for (final MapEntry(key: currency, value: perDive) in byDive.entries) {
    final sites = <String, SumCount>{};
    for (final MapEntry(key: diveId, value: amount) in perDive.entries) {
      if (amount <= 0) continue;
      final siteId = dive[diveId]!.siteId;
      sites[siteId] = (sites[siteId] ?? SumCount.zero) + SumCount(amount, 1);
    }
    if (sites.isNotEmpty) result[currency] = sites;
  }
  return result;
}

/// The currencies in [byCurrency] with any money, largest total first, ties
/// by code.
List<String> currenciesByTotal(Map<String, Map<String, SumCount>> byCurrency) {
  double total(String c) =>
      byCurrency[c]!.values.fold(0, (sum, v) => sum + v.sum);
  final codes = [
    for (final c in byCurrency.keys)
      if (total(c) > 0) c,
  ];
  codes.sort((a, b) {
    final byTotal = total(b).compareTo(total(a));
    return byTotal != 0 ? byTotal : a.compareTo(b);
  });
  return codes;
}
