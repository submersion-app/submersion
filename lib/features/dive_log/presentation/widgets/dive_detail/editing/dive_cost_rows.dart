import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_cost_suggestion.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_fill_card_lines.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_number_row.dart';

/// The Details card's Cost rows (issue #5286): what the diver paid for the
/// dive on its own, and its currency. While the dive has no cost, its
/// centre's single-dive price is offered as a one-tap fill; nothing is
/// stored unless the diver takes it. When a trip cost line sets the dive's
/// cost, the row says so and what is typed is kept but not counted. What the
/// cylinders took from fill cards (issue #6093) stands beneath, read-only.
class DiveCostRows extends ConsumerWidget {
  const DiveCostRows({super.key, required this.session});

  final EditSession<Dive> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final fallback = ref.watch(defaultCurrencyProvider);
    final dive = session.working;
    final cost = session.valueOf(diveCostField);
    final currency = session.valueOf(diveCostCurrencyField);
    final centerId = dive.diveCenter?.id;
    // A package paid on the larger trip covers a dive logged on one of its
    // side trips, but one on a side trip covers only the dives there. The
    // provider gives the larger trip's lines and all its side trips'.
    final tripId = dive.tripId ?? dive.trip?.id;
    final parent = tripId == null
        ? null
        : ref.watch(parentTripIdProvider(tripId));
    final prices = centerId == null
        ? const <DiveCenterPrice>[]
        : ref.watch(diveCenterPricesProvider(centerId)).value ?? const [];
    final tripLines = tripId == null || !parent!.hasValue
        ? null
        : ref
              .watch(tripCostsProvider(parent.value ?? tripId))
              .value
              ?.where((l) => l.tripId == tripId || l.tripId == parent.value)
              .toList();
    // While the trip's lines are still being read, a paid package cannot
    // be ruled out, so nothing is offered yet.
    final tripLinesUnknown = tripId != null && tripLines == null;
    final offer = tripLinesUnknown
        ? null
        : suggestedDivePrice(
            currentCost: cost,
            centerPrices: prices,
            mayBelongToPackage: mayBelongToPackage(
              diveId: dive.id,
              centerId: centerId,
              tripLines: tripLines ?? const [],
            ),
            defaultCurrency: fallback,
          );
    final offerCurrency = offer?.currency ?? fallback;
    // The paid line that sets this dive's cost, if one does (issue #5959).
    final setBy = tripLines
        ?.where((l) => l.setsDiveCost && l.diveIds.contains(dive.id))
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        RecordNumberRow<Dive>(
          key: const ValueKey('dive-cost'),
          session: session,
          field: diveCostField,
          label: l10n.diveLog_edit_row_cost,
          suffixText: currency ?? fallback,
          fractionDigits: 2,
          allowNegative: false,
          suggestion: offer == null
              ? null
              : ProfileSuggestion(
                  value: formatMoney(offer.amount, offerCurrency),
                  tooltip: l10n.diveLog_edit_costFromPriceList,
                  onUse: () {
                    session.set(diveCostField, offer.amount);
                    session.set(diveCostCurrencyField, offerCurrency);
                  },
                ),
        ),
        if (setBy != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s4,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Text(
              l10n.diveLog_edit_costSetByPackage(
                tripCostTitle(l10n, setBy),
                formatMoney(setBy.diveShare!, setBy.currency ?? fallback),
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (watchFillsFromCards(ref, l10n, dive) case final fills?)
          FormRow.display(
            label: l10n.diveLog_detail_label_fillsFromCards,
            value: fills,
          ),
        FormRow.custom(
          label: l10n.diveLog_edit_row_costCurrency,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SizedBox(
              width: _currencyWidth,
              child: CurrencyPickerField(
                key: const ValueKey('dive-cost-currency'),
                value: currency ?? fallback,
                label: l10n.diveLog_edit_row_costCurrency,
                onChanged: (code) => session.set(diveCostCurrencyField, code),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Wide enough for a three-letter code and the picker's arrow, as the fill
/// sheet's currency field is.
const double _currencyWidth = 120;
