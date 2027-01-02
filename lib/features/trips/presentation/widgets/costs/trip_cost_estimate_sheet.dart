import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_estimate.dart';
import 'package:submersion/features/trips/domain/services/trip_expected_dives.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Opens the estimate sheet for [trip] (issue #5286): a centre's prices,
/// the cheapest mix of single dives and packages for the trip's dives, and
/// its other prices to add. Pops with the planned lines to add, or null.
Future<List<TripCost>?> showTripCostEstimateSheet(
  BuildContext context, {
  required Trip trip,
  required String diverId,
  required int loggedDives,
  Set<String> tripCenterIds = const {},
}) => showModalBottomSheet<List<TripCost>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => TripCostEstimateSheet(
    trip: trip,
    diverId: diverId,
    loggedDives: loggedDives,
    tripCenterIds: tripCenterIds,
  ),
);

/// The form of [showTripCostEstimateSheet].
class TripCostEstimateSheet extends ConsumerStatefulWidget {
  const TripCostEstimateSheet({
    super.key,
    required this.trip,
    required this.diverId,
    required this.loggedDives,
    this.tripCenterIds = const {},
  });

  final Trip trip;
  final String diverId;
  final int loggedDives;

  /// Centres the trip already names (its lines'), offered first with the
  /// centres of its dives.
  final Set<String> tripCenterIds;

  @override
  ConsumerState<TripCostEstimateSheet> createState() =>
      _TripCostEstimateSheetState();
}

class _TripCostEstimateSheetState extends ConsumerState<TripCostEstimateSheet> {
  String? _centerId;
  String? _currency;
  bool _currencyChosen = false;
  late final TextEditingController _dives;
  final _extras = <String, TextEditingController>{};

  /// The unit of each extra's price, so its quantity can follow the dives.
  final _extraUnits = <String, PriceUnit>{};

  /// Extras whose quantity the diver typed: left alone when the dives change.
  final _typed = <String>{};
  final _ticked = <String>{};

  /// Ticked extras whose quantity could not be read at the last Add.
  final _badQuantity = <String>{};

  @override
  void initState() {
    super.initState();
    final expected = expectedTripDives(
      widget.trip,
      loggedDives: widget.loggedDives,
    );
    _dives = TextEditingController(text: expected?.toString() ?? '');
  }

  @override
  void dispose() {
    _dives.dispose();
    for (final c in _extras.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The dives typed, or 0 when blank, unreadable or over the limit.
  int get _diveCount => switch (readNumber(_dives.text, integer: true)) {
    NumberValue(:final value) when value > 0 && value <= maxEstimateDives =>
      value.round(),
    _ => 0,
  };

  bool get _tooManyDives => switch (readNumber(_dives.text, integer: true)) {
    NumberValue(:final value) => value > maxEstimateDives,
    _ => false,
  };

  /// What an extra's quantity starts at ([estimateDefaultQuantity]).
  String _defaultQuantity(PriceUnit unit) => estimateDefaultQuantity(
    unit,
    tripDays: widget.trip.durationDays,
    dives: _diveCount,
  );

  /// A new dive count moves every per-dive and per-fill quantity the diver
  /// has not typed.
  void _divesChanged() => setState(() {
    for (final MapEntry(key: id, value: controller) in _extras.entries) {
      final unit = _extraUnits[id];
      if (_typed.contains(id) || unit == null) continue;
      if (unit == PriceUnit.perDive || unit == PriceUnit.perFill) {
        controller.text = _defaultQuantity(unit);
      }
    }
  });

  /// The trip's own centres first (its lines' and its dives'), then the
  /// rest by name.
  List<DiveCenter> _ordered(List<DiveCenter> centers) {
    final dives = ref.watch(divesForTripProvider(widget.trip.id)).value ?? [];
    final onTrip = {
      ...widget.tripCenterIds,
      for (final d in dives) ?d.diveCenter?.id,
    };
    int rank(DiveCenter c) => onTrip.contains(c.id) ? 0 : 1;
    return [...centers]..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : compareTextForSort(a.name, b.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final fallback = ref.watch(defaultCurrencyProvider);
    final centers = _ordered(
      ref.watch(allDiveCentersProvider).value ?? const [],
    );
    final centerId = _centerId ?? (centers.isEmpty ? null : centers.first.id);
    // A price with no currency is in the diver's default one, so the two
    // spellings of it combine.
    final prices = [
      for (final p
          in centerId == null
              ? const <DiveCenterPrice>[]
              : ref.watch(diveCenterPricesProvider(centerId)).value ??
                    const <DiveCenterPrice>[])
        p.currency == null ? p.copyWith(currency: fallback.toUpperCase()) : p,
    ];
    final currencies = diveMixCurrencies(prices);
    final currency = _currencyChosen && currencies.contains(_currency)
        ? _currency
        : (currencies.isEmpty ? null : currencies.first);
    final dives = _diveCount;
    final mix = cheapestDiveMix(prices, dives, currency: currency);
    final singles = singlesOnlyMix(prices, dives, currency: currency);
    final shownCurrency = currency ?? fallback;
    final extras = [
      for (final p in prices)
        if (p.divesCovered == null) p,
    ];
    String money(double amount, String? code) =>
        formatMoney(amount, code ?? fallback);

    return Padding(
      padding: EdgeInsets.only(
        left: Spacing.s16,
        right: Spacing.s16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.trips_costs_estimate, style: theme.textTheme.titleMedium),
            const SizedBox(height: Spacing.s12),
            if (centers.isEmpty)
              Text(l10n.trips_costs_estimate_noCenters)
            else ...[
              DropdownButtonFormField<String>(
                // Keyed on the centre it shows: the field reads its value
                // once, and the trip's dives can re-rank the centres.
                key: ValueKey(('estimate-center', centerId)),
                initialValue: centerId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.trips_costs_estimate_center,
                ),
                items: [
                  for (final c in centers)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() {
                  _centerId = id;
                  _currencyChosen = false;
                  _ticked.clear();
                }),
              ),
              const SizedBox(height: Spacing.s12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('estimate-dives'),
                      controller: _dives,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: l10n.trips_costs_estimate_dives,
                        errorText: _tooManyDives
                            ? l10n.trips_costs_estimate_divesTooMany(
                                maxEstimateDives,
                              )
                            : null,
                      ),
                      onChanged: (_) => _divesChanged(),
                    ),
                  ),
                  if (currencies.length > 1) ...[
                    const SizedBox(width: Spacing.s12),
                    SizedBox(
                      width: _currencyWidth,
                      child: DropdownButtonFormField<String?>(
                        // Keyed on the centre and the currency it shows, for
                        // the same reason as the centre field.
                        key: ValueKey((
                          'estimate-currency',
                          centerId,
                          currency,
                        )),
                        initialValue: currency,
                        decoration: InputDecoration(
                          labelText: l10n.trips_costs_estimate_currency,
                        ),
                        items: [
                          for (final c in currencies)
                            DropdownMenuItem(
                              value: c,
                              child: Text(c ?? fallback),
                            ),
                        ],
                        onChanged: (c) => setState(() {
                          _currency = c;
                          _currencyChosen = true;
                        }),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: Spacing.s16),
              if (currencies.isEmpty)
                Text(
                  l10n.trips_costs_estimate_noDivePrices,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else if (mix != null) ...[
                Text(
                  l10n.trips_costs_estimate_suggested,
                  style: theme.textTheme.titleSmall,
                ),
                for (final item in mix.items)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: _priceTitle(
                      context,
                      item.price,
                      suffix: ' x${item.count}',
                    ),
                    trailing: Text(
                      money(item.total, shownCurrency),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                Text(
                  l10n.trips_costs_estimate_total(
                    money(mix.total, shownCurrency),
                    mix.divesCovered,
                  ),
                  key: const ValueKey('estimate-total'),
                  style: theme.textTheme.titleSmall,
                ),
                if (singles != null && singles.total > mix.total)
                  Text(
                    l10n.trips_costs_estimate_singles(
                      money(singles.total, shownCurrency),
                      dives,
                    ),
                    key: const ValueKey('estimate-singles'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
              if (extras.isNotEmpty) ...[
                const SizedBox(height: Spacing.s16),
                Text(
                  l10n.trips_costs_estimate_extras,
                  style: theme.textTheme.titleSmall,
                ),
                for (final p in extras) _extraRow(context, p, fallback),
              ],
            ],
            const SizedBox(height: Spacing.s16),
            // One above the other where a long translation leaves no room.
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: Spacing.s8,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_cancel),
                ),
                FilledButton(
                  key: const ValueKey('estimate-add'),
                  onPressed: centerId == null
                      ? null
                      : () => _add(context, centerId, mix, extras),
                  child: Text(l10n.trips_costs_estimate_add),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _extraRow(
    BuildContext context,
    DiveCenterPrice price,
    String fallback,
  ) {
    final l10n = context.l10n;
    _extraUnits[price.id] = price.unit;
    final controller = _extras.putIfAbsent(
      price.id,
      () => TextEditingController(text: _defaultQuantity(price.unit)),
    );
    final ticked = _ticked.contains(price.id);
    final amount = formatMoney(price.amount, price.currency ?? fallback);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
      child: Row(
        children: [
          Checkbox(
            key: ValueKey('estimate-extra-${price.id}'),
            value: ticked,
            onChanged: (v) => setState(() {
              if (v ?? false) {
                _ticked.add(price.id);
              } else {
                _ticked.remove(price.id);
                _badQuantity.remove(price.id);
              }
            }),
          ),
          Expanded(
            child: _priceTitle(
              context,
              price,
              suffix:
                  ' · $amount ${price.unit == PriceUnit.each ? '' : priceUnitSuffix(l10n, price.unit)}'
                      .trim(),
            ),
          ),
          SizedBox(
            width: _quantityWidth,
            child: TextField(
              key: ValueKey('estimate-extra-qty-${price.id}'),
              controller: controller,
              enabled: ticked,
              onChanged: (_) {
                _typed.add(price.id);
                if (_badQuantity.remove(price.id)) setState(() {});
              },
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.trips_costs_quantityLabel,
                errorText: _badQuantity.contains(price.id)
                    ? l10n.trips_costs_quantityInvalid
                    : null,
                errorMaxLines: 3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _add(
    BuildContext context,
    String centerId,
    DiveMix? mix,
    List<DiveCenterPrice> extras,
  ) {
    final l10n = context.l10n;
    double? quantityOf(DiveCenterPrice p) =>
        switch (readNumber(_extras[p.id]?.text ?? '')) {
          NumberValue(:final value) when value > 0 => value,
          _ => null,
        };
    final ticked = [
      for (final p in extras)
        if (_ticked.contains(p.id)) p,
    ];
    // A ticked extra is never left out without a word: its field says what
    // is wrong and the sheet stays open.
    final bad = {
      for (final p in ticked)
        if (quantityOf(p) == null) p.id,
    };
    if (bad.isNotEmpty) {
      setState(
        () => _badQuantity
          ..clear()
          ..addAll(bad),
      );
      return;
    }
    final chosen = <DiveCenterPrice, double>{
      for (final p in ticked) p: quantityOf(p)!,
    };
    final lines = plannedLinesFor(
      tripId: widget.trip.id,
      diverId: widget.diverId,
      centerId: centerId,
      mix: mix,
      extras: chosen,
      nameOf: (p) => priceDisplayName(l10n, p),
      now: clock.now().toUtc(),
      newId: (_) => const Uuid().v4(),
    );
    Navigator.of(context).pop(lines);
  }
}

Widget _priceTitle(
  BuildContext context,
  DiveCenterPrice price, {
  String suffix = '',
}) {
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final notes = markdownToPlainText(price.notes).trim();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${priceDisplayName(l10n, price)}$suffix'),
      if (notes.isNotEmpty)
        Text(
          notes,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}

/// Wide enough for a quantity such as "12.5".
const double _quantityWidth = 88;

/// Wide enough for a three-letter code and the dropdown's arrow.
const double _currencyWidth = 120;
