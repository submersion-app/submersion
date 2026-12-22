import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planner/presentation/info/plan_results_info.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_headline_figures.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_source_dive_compare_strip.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/planner/domain/services/plan_issue_grouping.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// The always-visible results column of Mission Control: headline stat tiles
/// over the full results content.
class PlanResultsPane extends ConsumerWidget {
  const PlanResultsPane({
    super.key,
    required this.controller,
    this.shrinkWrap = false,
  });

  final ScrollController controller;

  /// When true, the results sheet lays out to its natural height instead of
  /// scrolling on its own, so it can sit inside an outer scrollable (the
  /// phone tab deck) rather than fighting it for scroll gestures.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = ref.watch(activePlanOutcomeProvider);
    // The figures follow the Bailout view (#4983); the warnings stay the
    // plan's.
    final figures = ref.watch(planHeadlineFiguresProvider);
    final scheme = Theme.of(context).colorScheme;
    final inDeco = figures.owesDecompression;

    // The runtime table's whole minutes, as the chips show them (#5038).
    String minutes(int minutes) => "$minutes'";
    Widget dimmed(Widget child) =>
        figures.stale ? Opacity(opacity: 0.5, child: child) : child;

    final tiles = [
      dimmed(
        PlanStatTile(
          label: context.l10n.divePlanner_label_runtime,
          value: minutes(figures.runtimeMinutes),
        ),
      ),
      if (inDeco)
        dimmed(
          PlanStatTile(
            label: context.l10n.divePlanner_label_tts,
            value: minutes(figures.ttsMinutes),
          ),
        )
      else
        dimmed(
          PlanStatTile(
            label: context.l10n.divePlanner_label_ndl,
            // -1 means in deco at the bottom; with no computed stops left it
            // reads 0, as the chips show it.
            value: minutes(figures.ndlMinutes.clamp(0, 1 << 30)),
          ),
        ),
      // CNS is an untranslatable acronym (same precedent as CCR).
      dimmed(PlanStatTile(label: 'CNS', value: '${figures.cnsEnd.round()}%')),
      PlanStatTile(
        label: context.l10n.divePlanner_label_warnings,
        value: '${groupPlanIssues(outcome.issues).length}',
        emphasisColor: outcome.issues.isEmpty ? null : scheme.error,
      ),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: InfoCorner(
            title: context.l10n.divePlanner_tab_results,
            info: (context) => planResultsTilesInfo(
              context.l10n,
              infoUnits(context),
              inDeco: inDeco,
            ),
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.2,
              children: tiles,
            ),
          ),
        ),
        const PlanSourceDiveCompareStrip(),
        if (shrinkWrap)
          PlanResultsSheet(controller: controller, shrinkWrap: true)
        else
          Expanded(child: PlanResultsSheet(controller: controller)),
      ],
    );
  }
}
