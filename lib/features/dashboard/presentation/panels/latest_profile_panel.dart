import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_profile_chart_scope.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart_host.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The newest dive drawn with the dive page's own chart, compact and
/// read-only, with its numbers and site above. Home fixes the curves it shows
/// ([latestProfileChartOverrides]); one tap anywhere opens the dive and its
/// full, interactive chart.
class LatestProfilePanel extends ConsumerWidget {
  const LatestProfilePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final latest = ref.watch(homeLatestDiveProvider);
    final dive = latest.value;
    final runtime = dive?.measuredRuntime;
    final summary = dive == null
        ? null
        // Numbers first: a long site name elides, never the numbers. A
        // dive with no site or name adds no empty part and no stray dot.
        // A named dive goes by its name, as its card does (issue #5470).
        : [
            units.formatDepth(dive.maxDepth),
            if (runtime != null) "${runtime.inMinutes}'",
            if (dive.waterTemp != null) units.formatTemperature(dive.waterTemp),
            dive.effectiveName ?? dive.site?.name ?? '',
          ].where((part) => part.isNotEmpty).join(' · ');
    return HomePanel(
      icon: Icons.show_chart,
      accentKey: HomeAccentKeys.dives,
      title: l10n.dashboard_panel_latestProfile,
      trailing: summary,
      semanticsValue: summary ?? '',
      onTap: dive == null ? null : () => context.push('/dives/${dive.id}'),
      child: HomePanelAsync(
        value: latest,
        isEmpty: (d) => d == null || d.profile.length < 2,
        emptyText: l10n.dashboard_recentDives_noProfileData,
        emptyIcon: Icons.show_chart,
        // The panel takes every tap and opens the dive: the chart has no
        // zoom, scrub or tooltip here.
        builder: (d) => ProviderScope(
          overrides: latestProfileChartOverrides,
          child: IgnorePointer(
            child: DiveProfileChartHost(dive: d!, compact: true),
          ),
        ),
      ),
    );
  }
}
