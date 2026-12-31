import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The species seen most over the diver's recent dives, with their total.
/// Shown only once the diver has logged a sighting.
class SpeciesSeenPanel extends ConsumerWidget {
  const SpeciesSeenPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final seen = ref.watch(homeRecentSpeciesProvider).value ?? const [];
    if (seen.isEmpty) return const SizedBox.shrink();
    // The query breaks count ties by the stored English name; re-sort each
    // run of equal counts by the name on screen before cutting (issue #656).
    final species = inSpeciesNameOrder(
      seen,
      l10n,
      idOf: (s) => s.id,
      nameOf: (s) => s.name,
      groupOf: (s) => s.diveCount,
    ).take(kHomeSpeciesShown).toList();
    String nameOf(SpeciesSighting s) =>
        localizedSpeciesName(l10n, s.id, s.name);
    final total = ref.watch(homeSpeciesCountProvider).value;
    final top = species.first.diveCount;
    return HomePanel(
      icon: MdiIcons.fish,
      accentKey: HomeAccentKeys.species,
      title: l10n.dashboard_panel_speciesSeen,
      trailing: total == null ? null : l10n.dashboard_panel_speciesTotal(total),
      semanticsValue: species.map(nameOf).join(', '),
      onTap: () => context.push('/species'),
      fit: HomePanelFit.clip,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final SpeciesSighting s in species)
            HomeBarRow(
              label: nameOf(s),
              value: l10n.dashboard_panel_onDives(s.diveCount),
              fraction: top == 0 ? 0 : s.diveCount / top,
            ),
        ],
      ),
    );
  }
}
