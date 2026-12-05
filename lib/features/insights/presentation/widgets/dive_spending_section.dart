import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/insights/presentation/providers/dive_spending_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_charts.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_section_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What diving has cost (issue #5286): the total, per dive, by year and by
/// dive centre, one currency at a time because amounts never add across
/// currencies. Built like the gear cost-of-ownership section.
class DiveSpendingSection extends ConsumerWidget {
  const DiveSpendingSection({super.key});

  /// The most centres listed before the rest are left out.
  static const int _centerRows = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spendingAsync = ref.watch(diveSpendingProvider);
    final chosen = ref.watch(spendingCurrencyProvider);
    final currencies =
        spendingAsync.value?.byCurrency ?? const <CurrencySpending>[];
    CurrencySpending shown(List<CurrencySpending> all) =>
        all.firstWhere((c) => c.currency == chosen, orElse: () => all.first);

    return StatSectionCard(
      title: l10n.insights_spending_title,
      subtitle: l10n.insights_spending_subtitle,
      trailing: currencies.length > 1
          ? DropdownButton<String>(
              key: const ValueKey('spending-currency'),
              value: shown(currencies).currency,
              underline: const SizedBox.shrink(),
              items: [
                for (final c in currencies)
                  DropdownMenuItem(value: c.currency, child: Text(c.currency)),
              ],
              onChanged: (code) =>
                  ref.read(spendingCurrencyProvider.notifier).state = code,
            )
          : null,
      child: spendingAsync.when(
        data: (data) => data.byCurrency.isEmpty
            ? StatEmptyState(
                icon: Icons.payments_outlined,
                message: l10n.insights_spending_empty,
              )
            : _body(context, ref, shown(data.byCurrency)),
        loading: () => const SizedBox(
          height: _loadingHeight,
          child: Center(child: CircularProgressIndicator()),
        ),
        // A failed load is not a diver with no costs recorded.
        error: (_, _) => StatEmptyState(
          icon: Icons.error_outline,
          message: l10n.insights_spending_error,
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, CurrencySpending s) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    // Null until the centres are read: rows then wait, rather than naming
    // every centre as none.
    final loadedCenters = ref.watch(allDiveCentersProvider).value;
    final centers = {for (final c in loadedCenters ?? const []) c.id: c.name};
    final noteStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget headline(String value, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: theme.textTheme.headlineSmall),
        Text(label, style: noteStyle),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: Spacing.s24,
          runSpacing: Spacing.s8,
          children: [
            headline(
              formatMoney(s.total, s.currency),
              l10n.insights_spending_total,
            ),
            if (s.perDive case final perDive?)
              headline(
                formatMoney(perDive, s.currency),
                l10n.insights_spending_perDive,
              ),
          ],
        ),
        if (s.byYear.length > 1) ...[
          const SizedBox(height: Spacing.s16),
          Text(l10n.insights_spending_byYear, style: noteStyle),
          const SizedBox(height: Spacing.s8),
          CategoryBarChart(
            height: _chartHeight,
            data: [
              for (final (year, amount) in s.byYear)
                (label: '$year', count: amount.round()),
            ],
            valueFormatter: (value) =>
                formatMoney(value.toDouble(), s.currency),
            compactXLabelFormatter: (year) =>
                year.length > 2 ? "'${year.substring(year.length - 2)}" : year,
          ),
        ],
        if (s.byCenter.isNotEmpty && loadedCenters != null) ...[
          const SizedBox(height: Spacing.s16),
          Text(l10n.insights_spending_byCenter, style: noteStyle),
          for (final (id, amount) in s.byCenter.take(_centerRows))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                id == null
                    ? l10n.insights_spending_noCenter
                    : centers[id] ?? l10n.insights_spending_noCenter,
              ),
              trailing: Text(
                formatMoney(amount, s.currency),
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
      ],
    );
  }
}

/// The section's height while it loads, as the cost-of-ownership card's.
const double _loadingHeight = 200;

/// The by-year chart's height, as the cost-of-ownership card's.
const double _chartHeight = 140;
