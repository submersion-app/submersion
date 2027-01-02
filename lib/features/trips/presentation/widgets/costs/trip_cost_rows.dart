import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_summary.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// One cost line: what it was for, its status as a word and an icon, the
/// centre and side trip it belongs to, the dives it covers, and its total.
class TripCostLineRow extends StatelessWidget {
  const TripCostLineRow({
    super.key,
    required this.cost,
    required this.currency,
    this.paidOn,
    this.centerName,
    this.sideTripName,
    this.moreAtCenter = 0,
    this.onTap,
    this.onMarkPaid,
  });

  final TripCost cost;
  final String currency;

  /// When a paid line was paid, in the diver's date format.
  final String? paidOn;
  final String? centerName;
  final String? sideTripName;

  /// How many more dives at the line's centre could go on it.
  final int moreAtCenter;
  final VoidCallback? onTap;
  final VoidCallback? onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final title = tripCostTitle(l10n, cost);
    final quantity = cost.quantity == 1
        ? null
        : '${NumberFormat.decimalPattern(locale).format(cost.quantity)} x '
              '${formatMoney(cost.unitAmount, currency)}';
    final details = [
      tripCostStatusName(l10n, cost.status),
      if (cost.isPaid) ?paidOn,
      ?centerName,
      if (sideTripName != null) l10n.trips_costs_onSideTrip(sideTripName!),
      ?quantity,
    ].join(' · ');
    final used = cost.diveIds.length;
    final covered = cost.divesCovered;
    final dives = [
      if (covered > 0)
        used > covered
            ? l10n.trips_costs_divesOver(used, covered)
            : l10n.trips_costs_divesUsedShort(used, covered, cost.divesLeft),
      if (moreAtCenter > 0) l10n.trips_costs_moreAtCenter(moreAtCenter),
    ];
    return ListTile(
      onTap: onTap,
      leading: Icon(
        cost.isPaid ? Icons.check_circle_outline : Icons.schedule,
        color: cost.isPaid
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(details),
          if (cost.notes.trim().isNotEmpty)
            Text(markdownToPlainText(cost.notes)),
          if (dives.isNotEmpty) Text(dives.join(' · ')),
          if (onMarkPaid != null)
            TileSubtitleAction(
              actionKey: Key('trip-cost-mark-paid-${cost.id}'),
              label: l10n.trips_costs_markPaid,
              onPressed: onMarkPaid!,
            ),
        ],
      ),
      trailing: TripCostAmount(formatMoney(cost.total, currency)),
    );
  }
}

/// A currency's paid and planned totals, and paid per logged dive.
class TripCostTotalRow extends StatelessWidget {
  const TripCostTotalRow({
    super.key,
    required this.total,
    required this.loggedDives,
  });

  final TripCurrencyTotal total;
  final int loggedDives;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final c = total.currency;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s4,
      ),
      child: Wrap(
        spacing: Spacing.s16,
        runSpacing: Spacing.s4,
        children: [
          Text(
            l10n.trips_costs_totalPaid(formatMoney(total.paid, c)),
            style: theme.textTheme.titleSmall,
          ),
          if (total.planned > 0)
            Text(
              l10n.trips_costs_totalPlanned(formatMoney(total.planned, c)),
              style: theme.textTheme.bodyMedium,
            ),
          if (total.perDive case final perDive?)
            Text(
              l10n.trips_costs_perDive(formatMoney(perDive, c), loggedDives),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// How many dives the trip's paid lines still have left between them.
class TripCostDivesLeft extends StatelessWidget {
  const TripCostDivesLeft(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Spacing.s16,
      vertical: Spacing.s4,
    ),
    child: Text(
      context.l10n.trips_costs_packageDivesLeft(count),
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

/// An amount at the end of a row, in the weight the line totals use.
class TripCostAmount extends StatelessWidget {
  const TripCostAmount(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
  );
}
