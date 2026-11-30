import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_trend_rules.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A bar per month for the last twelve months, empty months included.
class DivesPerMonthPanel extends ConsumerWidget {
  const DivesPerMonthPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final months = ref.watch(homeMonthlyDivesProvider);
    final list = months.value ?? const <MonthCount>[];
    final total = list.fold(0, (a, m) => a + m.count);
    final busiest = homeBusiestMonth(list);
    final summary = list.isEmpty || total == 0
        ? null
        : [
            l10n.dashboard_panel_monthsSummary(total),
            if (busiest != null)
              l10n.dashboard_panel_busiest(
                DateFormat.MMM(
                  locale,
                ).format(DateTime(busiest.year, busiest.month)),
                busiest.count,
              ),
          ].join(' · ');
    return HomePanel(
      icon: Icons.bar_chart,
      accentKey: HomeAccentKeys.insights,
      title: l10n.dashboard_panel_divesPerMonth,
      // Said only once loaded: a total of 0 while loading would be untrue.
      semanticsValue: months.hasValue ? '$total' : '',
      onTap: () => context.push('/insights'),
      child: HomePanelAsync<List<MonthCount>>(
        value: months,
        isEmpty: (m) => m.every((c) => c.count == 0),
        emptyText: l10n.dashboard_panel_noDives,
        emptyIcon: Icons.bar_chart,
        builder: (m) => _withSummary(
          context,
          summary,
          HomeBars(
            [for (final c in m) c.count.toDouble()],
            // The narrow standalone month (CLDR's one-letter form): the first
            // character of the short name is the same for several months in
            // some languages (1月, 10月, 11月 and 12月 in Chinese).
            labels: [
              for (final c in m)
                DateFormat('LLLLL', locale).format(DateTime(c.year, c.month)),
            ],
          ),
        ),
      ),
    );
  }

  /// The year's total and busiest month over the bars, at the panel's full
  /// width, where a trailing header would have to share it with the title.
  Widget _withSummary(BuildContext context, String? summary, Widget bars) {
    if (summary == null) return bars;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          summary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(child: bars),
      ],
    );
  }
}
