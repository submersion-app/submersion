import 'package:flutter/material.dart';

import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/trim_calculator/presentation/trim_calculator_navigation.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How a planning tool opens when its row is tapped.
///
/// The three cases differ in more than layout: they differ in the navigation
/// verb, and getting that wrong is visible. See [splitViewPage].
enum PlanningToolPresentation {
  /// Opens in the Planning detail pane on desktop, as a pushed page below the
  /// master-detail breakpoint. The default, and what most tools do.
  detailPane,

  /// Always takes the whole window, entered with `push`.
  ///
  /// For a tool whose own layout cannot be nested inside what is left beside
  /// a 440px master pane, and that drives no URL of its own once open. The
  /// dive planner is the example; it must stay poppable (#647).
  pushedPage,

  /// Always takes the whole window and hosts a [MasterDetailScaffold] of its
  /// own, entered with `go`.
  ///
  /// The `go` is load-bearing, not a style choice. A [MasterDetailScaffold]
  /// selects by calling `go`, which rebuilds the stack from the declarative
  /// route match and keys the page by its path. Entering on a `push` leaves
  /// the route carrying a generated key instead, so the first selection swaps
  /// one page for another and Flutter animates the whole page in from the
  /// right again, once, before settling. `go` on a nested child route still
  /// leaves the hub beneath it, so the tool stays poppable either way.
  splitViewPage,
}

/// A tool listed on the Planning hub.
class PlanningTool {
  /// Stable identifier, also the last path segment of [route] and the value
  /// carried in the detail pane's `?tool=` query parameter.
  final String id;

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  /// Path this tool's [id] hangs off.
  ///
  /// Defaults to the hub. Gas Calculators owns a second level of tools, so
  /// its calculators pass `/planning/gas-calculators` and route under it.
  final String routePrefix;

  /// Size of [icon] in the list's 44 px tile. Larger for an icon made of
  /// lettering, which is hard to read at the usual size.
  final double iconSize;

  /// How this tool opens. See [PlanningToolPresentation].
  final PlanningToolPresentation presentation;

  const PlanningTool({
    required this.id,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.iconSize = 24,
    this.routePrefix = '/planning',
    this.presentation = PlanningToolPresentation.detailPane,
  });

  String get route => '$routePrefix/$id';

  /// Whether this tool takes the whole window rather than the detail pane.
  bool get isFullPage => presentation != PlanningToolPresentation.detailPane;
}

/// Id of the dive planner.
///
/// The planner never opens in the detail pane: it has its own three-pane
/// layout (editor, chart, results) with thresholds at 760 and 1160px, and
/// squeezing that into what is left beside a 440px master pane would collapse
/// it to its narrowest form on all but enormous displays. It stays a
/// full-page push at every width.
///
/// Gas Calculators is the other tool in that position, for the same reason:
/// it renders its calculators as a split view of its own. It says so with
/// [PlanningToolPresentation.splitViewPage] rather than by being rendered
/// separately, because unlike the planner it is an ordinary row in the tools
/// list, and it needs the other entry verb besides.
const String kDivePlannerToolId = 'dive-planner';

/// Id of the gas calculators hub, which owns a second level of tools.
const String kGasCalculatorsToolId = 'gas-calculators';

/// Id of the gas blender hub, which owns a second level of tools too.
const String kGasBlenderToolId = 'gas-blender';

/// Id of the unit converter (issue #5863).
const String kUnitConverterToolId = 'unit-converter';

/// Id of the full planned-dives list.
///
/// Like the planner, it is a full-page push: it carries its own sort and
/// grouping controls over a potentially long list, which does not fit
/// usefully beside a 440px master pane.
const String kPlannedDivesToolId = 'planned-dives';

/// The calculators and readouts listed under the planner, in display order.
/// Each of these opens in the detail pane on desktop unless it declares
/// another [PlanningTool.presentation].
List<PlanningTool> planningToolsOf(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;

  return [
    PlanningTool(
      id: 'deco-calculator',
      icon: Icons.calculate,
      color: colorScheme.secondary,
      title: context.l10n.planning_card_decoCalculator_title,
      subtitle: context.l10n.planning_card_decoCalculator_subtitle,
    ),
    PlanningTool(
      id: kGasCalculatorsToolId,
      icon: Icons.science,
      color: colorScheme.tertiary,
      title: context.l10n.planning_card_gasCalculators_title,
      subtitle: context.l10n.planning_card_gasCalculators_subtitle,
      presentation: PlanningToolPresentation.splitViewPage,
    ),
    PlanningTool(
      id: kGasBlenderToolId,
      icon: SubmersionIcons.gasBlender,
      iconSize: 38,
      color: colorScheme.primary,
      title: context.l10n.planning_card_gasBlender_title,
      subtitle: context.l10n.planning_card_gasBlender_subtitle,
      presentation: PlanningToolPresentation.splitViewPage,
    ),
    PlanningTool(
      id: 'weight-calculator',
      icon: Icons.fitness_center,
      color: colorScheme.primary.withValues(alpha: 0.8),
      title: context.l10n.planning_card_weightCalculator_title,
      subtitle: context.l10n.planning_card_weightCalculator_subtitle,
    ),
    PlanningTool(
      id: kTrimCalculatorToolId,
      icon: Icons.balance,
      color: colorScheme.primary.withValues(alpha: 0.8),
      title: context.l10n.planning_card_trimCalculator_title,
      subtitle: context.l10n.planning_card_trimCalculator_subtitle,
      // A workbench of two divers beside a panel: too wide for what a
      // master pane leaves (issue #5249).
      presentation: PlanningToolPresentation.pushedPage,
    ),
    PlanningTool(
      id: 'surface-interval',
      icon: Icons.timer,
      color: Colors.teal,
      title: context.l10n.planning_card_surfaceInterval_title,
      subtitle: context.l10n.planning_card_surfaceInterval_subtitle,
    ),
    PlanningTool(
      id: 'no-fly',
      icon: Icons.airplanemode_inactive,
      color: colorScheme.error,
      title: context.l10n.safetySettings_noFlyHeader,
      subtitle: context.l10n.planning_card_noFly_subtitle,
    ),
    PlanningTool(
      id: 'cns-otu',
      icon: Icons.air,
      color: colorScheme.secondary,
      title: context.l10n.safetySettings_cnsOtuHeader,
      subtitle: context.l10n.planning_card_cnsOtu_subtitle,
    ),
    PlanningTool(
      id: kUnitConverterToolId,
      icon: Icons.swap_horiz,
      color: colorScheme.primary,
      title: context.l10n.planning_card_unitConverter_title,
      subtitle: context.l10n.planning_card_unitConverter_subtitle,
    ),
  ];
}
