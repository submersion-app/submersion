import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_trend_rules.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_share_ring.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/presentation/formatters/distribution_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A distribution's top three segments as labelled bars with their share
/// and dive count, a ring of the same shares where the panel is wide
/// enough, and a line on how the top share moved over the last year.
class _SharesPanel extends StatelessWidget {
  final String title;
  final IconData icon;
  final AsyncValue<List<DistributionSegment>> value;

  /// How the top share moved; null (or loading) leaves the line out.
  final AsyncValue<HomeShareShift?> shift;
  final String Function(DistributionSegment) label;

  /// A segment's own colour where it means something; null keeps the
  /// theme's primary colour.
  final Color? Function(DistributionSegment)? colorOf;

  const _SharesPanel({
    required this.title,
    required this.icon,
    required this.value,
    required this.shift,
    required this.label,
    this.colorOf,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final top = [...?value.value]..sort((a, b) => b.count.compareTo(a.count));
    final shown = top.take(3).toList();
    return HomePanel(
      icon: icon,
      accentKey: HomeAccentKeys.insights,
      title: title,
      semanticsValue: [
        for (final s in shown)
          '${label(s)} ${s.percentage.round()}% · ${s.count}',
      ].join(', '),
      onTap: () => context.push('/insights'),
      fit: HomePanelFit.clip,
      child: HomePanelAsync<List<DistributionSegment>>(
        value: value,
        isEmpty: (s) => s.isEmpty,
        emptyText: l10n.dashboard_panel_noDives,
        emptyIcon: icon,
        // Built under the panel, so its accent reaches the ring and rows.
        builder: (_) => Builder(builder: (inner) => _shares(inner, shown)),
      ),
    );
  }

  Widget _shares(BuildContext context, List<DistributionSegment> shown) {
    final theme = Theme.of(context);
    final accent = HomePanel.accentOf(context) ?? theme.colorScheme.primary;
    // Without colours of their own, the segments take the accent, then two
    // shades of it mixed toward the text colour: still told apart, and,
    // unlike a fade toward the panel, never below the 3:1 chart marks need.
    const mixes = [0.0, 0.35, 0.6];
    final ink = theme.colorScheme.onSurface;
    final colors = [
      for (var i = 0; i < shown.length; i++)
        colorOf?.call(shown[i]) ?? Color.lerp(accent, ink, mixes[i])!,
    ];
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < shown.length; i++)
          HomeBarRow(
            label: label(shown[i]),
            value: '${shown[i].percentage.round()}% · ${shown[i].count}',
            fraction: shown[i].percentage / 100,
            color: colors[i],
          ),
      ],
    );
    final line = _shiftLine(context, shown);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The ring needs room beside the rows; a narrow panel keeps the
          // rows at full width instead.
          if (constraints.maxWidth >= 240)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: rows),
                const SizedBox(width: 12),
                HomeShareRing(
                  fractions: [for (final s in shown) s.percentage / 100],
                  colors: colors,
                ),
              ],
            )
          else
            rows,
          if (line != null)
            Text(
              line,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  /// "Nitrox up 9 points in the last 12 months", or null with no shift.
  String? _shiftLine(BuildContext context, List<DistributionSegment> shown) {
    final s = shift.value;
    if (s == null) return null;
    final l10n = context.l10n;
    final segment =
        shown.where((x) => x.label == s.label).firstOrNull ??
        DistributionSegment(label: s.label, count: 0, percentage: 0);
    final name = label(segment);
    return s.points > 0
        ? l10n.dashboard_panel_shareShiftUp(name, s.points)
        : l10n.dashboard_panel_shareShiftDown(name, -s.points);
  }
}

/// Share of dives on air, nitrox and trimix, each dive once by its bottom
/// gas, as in Insights (issue #5510).
class GasMixPanel extends ConsumerWidget {
  const GasMixPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SharesPanel(
    title: context.l10n.dashboard_panel_gasMix,
    icon: Icons.propane_tank_outlined,
    value: ref.watch(homeGasMixProvider),
    shift: ref.watch(homeGasMixShiftProvider),
    // The query names each gas by an English key; the row and its colour
    // both look it up.
    label: (s) => switch (s.label) {
      'Air' => context.l10n.insights_focus_gas_air,
      'Nitrox' => context.l10n.insights_focus_gas_nitrox,
      'Trimix' => context.l10n.insights_focus_gas_trimix,
      final other => other,
    },
    colorOf: (s) => gasMixColor(s.label),
  );
}

/// A gas mix row's colour, as the dive profile draws that gas: the
/// distribution names each row Air, Nitrox or Trimix.
Color? gasMixColor(String gasType) => switch (gasType) {
  'Air' => GasColors.air,
  'Nitrox' => GasColors.nitrox,
  'Trimix' => GasColors.trimix,
  _ => null,
};

/// Share of dives by type, the top three.
class DiveTypesPanel extends ConsumerWidget {
  const DiveTypesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final typesById = watchDiveTypesById(ref);
    return _SharesPanel(
      title: l10n.dashboard_panel_diveTypes,
      icon: Icons.category_outlined,
      value: ref.watch(homeDiveTypesProvider),
      shift: ref.watch(homeDiveTypesShiftProvider),
      label: (s) => diveTypeDistributionLabel(
        s.key ?? s.label,
        l10n,
        typesById: typesById,
      ),
    );
  }
}
