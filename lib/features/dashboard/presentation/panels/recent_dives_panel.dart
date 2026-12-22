import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The newest dives as a table: each dive's name (its site when it has
/// none), date, depth and runtime, with the date dropped on a phone. Each row
/// opens its dive.
class RecentDivesPanel extends ConsumerWidget {
  const RecentDivesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final dives = ref.watch(recentDivesProvider);
    final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
    final muted = theme.colorScheme.onSurfaceVariant;
    final head = theme.textTheme.labelSmall?.copyWith(
      color: muted,
      fontSize: 9,
      letterSpacing: 0.8,
    );
    final cell = theme.textTheme.bodySmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget row(List<String> values, TextStyle? style, {VoidCallback? onTap}) {
      final children = <Widget>[
        Expanded(
          flex: 3,
          child: Text(
            values[0],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        for (final v in values.skip(1))
          Expanded(
            flex: 2,
            child: Text(
              v,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: style,
            ),
          ),
      ];
      final line = Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: children),
      );
      return onTap == null ? line : InkWell(onTap: onTap, child: line);
    }

    // A dive goes by its name, as its card does, and by its site without
    // one (issue #5470).
    String title(Dive d) => d.effectiveName ?? d.site?.name ?? '';

    // One button per dive, read as its card in the dive list reads it:
    // "Dive 412 at Salt Pier", led by a named dive's name.
    String rowLabel(Dive d) => switch (d.diveNumber) {
      final number? => diveTileSemanticsLabel(
        context,
        null,
        number,
        d.site?.name,
        diveName: d.effectiveName,
      ),
      null => title(d),
    };

    List<String> cells(Dive d) {
      final runtime = d.measuredRuntime;
      return [
        title(d),
        if (!phone) units.formatDate(d.effectiveEntryTime),
        units.formatDepth(d.maxDepth),
        runtime == null ? '--' : "${runtime.inMinutes}'",
      ];
    }

    return HomePanel(
      icon: Icons.scuba_diving_outlined,
      accentKey: HomeAccentKeys.dives,
      title: l10n.dashboard_panel_recentDives,
      semanticsValue: [
        for (final d in dives.value ?? const <Dive>[])
          if (title(d).isNotEmpty) title(d),
      ].join(', '),
      onTap: () => context.push('/dives'),
      fit: HomePanelFit.clip,
      child: HomePanelAsync<List<Dive>>(
        value: dives,
        isEmpty: (d) => d.isEmpty,
        emptyText: l10n.dashboard_recentDives_empty,
        emptyIcon: Icons.scuba_diving_outlined,
        builder: (list) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row([
              l10n.dashboard_panel_colDive.toUpperCase(),
              if (!phone) l10n.dashboard_panel_colDate.toUpperCase(),
              l10n.dashboard_panel_colDepth.toUpperCase(),
              l10n.dashboard_panel_colTime.toUpperCase(),
            ], head),
            for (final d in list) ...[
              Divider(height: 1, color: theme.colorScheme.outlineVariant),
              Semantics(
                container: true,
                button: true,
                excludeSemantics: true,
                label: rowLabel(d),
                onTap: () => context.push('/dives/${d.id}'),
                child: row(
                  cells(d),
                  cell,
                  onTap: () => context.push('/dives/${d.id}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
