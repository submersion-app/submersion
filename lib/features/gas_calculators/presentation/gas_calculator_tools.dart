import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Path the calculators hang off, and the page that lists them.
const String kGasCalculatorsRoutePrefix = '/planning/$kGasCalculatorsToolId';

/// The blender's archive of paid invoices. A static sibling of the
/// per-calculator routes generated from [kGasCalculatorIds] rather than a
/// child of the blender's own route, since the blender route itself is
/// generated from that loop and has no `routes:` of its own to hang a child
/// off.
const String kBlenderInvoiceArchiveRoute =
    '$kGasCalculatorsRoutePrefix/blender/invoices';

/// The Trimix Mixer's settings page, which lives under Settings rather than
/// under the calculator: the gear on the calculator and the Settings >
/// Manage > Planning entry open the same route, so neither can drift into a
/// second way of reaching the page.
const String kTrimixMixerSettingsRoute = '/settings/trimix-mixer';

/// Ids of the calculators, in display order.
///
/// Shared by the router, the detail page, and the tests so a new calculator
/// cannot be added to the list and forgotten in the switch.
const List<String> kGasCalculatorIds = [
  'mod',
  'best-mix',
  'rmv',
  'consumption',
  'rock-bottom',
  'mnd',
  'icd',
  'density',
  'blender',
];

/// Opens calculator [id] from another one: beside the list where the window
/// shows the split view, which keeps the open calculator in `?calc=`, else as
/// its own page.
///
/// A calculator pushed over another page (the unit converter's link to the
/// RMV) gets the next one pushed over it: `go` would drop the page under it
/// with everything typed there.
void openGasCalculator(BuildContext context, String id) {
  final page = '$kGasCalculatorsRoutePrefix/$id';
  final pane = '$kGasCalculatorsRoutePrefix?calc=$id';
  final inPane =
      GoRouterState.of(context).uri.path == kGasCalculatorsRoutePrefix;
  if (isImperativelyPushed(context)) {
    inPane ? context.goInPlace(pane) : context.pushOrReturnTo(page);
    return;
  }
  context.go(ResponsiveBreakpoints.isMasterDetail(context) ? pane : page);
}

/// The gas calculators, in display order.
///
/// These are [PlanningTool]s rather than a type of their own: they are listed
/// and rendered by the same tile as the Planning hub's tools, which is the
/// point. Gas Calculators is a hub one level down, and it should look like
/// one rather than merely resemble one.
///
/// Icons are the ones the tabs used, so a diver arriving from the old layout
/// recognises each calculator by its glyph.
List<PlanningTool> gasCalculatorToolsOf(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;

  PlanningTool tool({
    required String id,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) => PlanningTool(
    id: id,
    icon: icon,
    color: color,
    title: title,
    subtitle: subtitle,
    routePrefix: kGasCalculatorsRoutePrefix,
  );

  return [
    tool(
      id: 'mod',
      icon: Icons.arrow_downward,
      color: colorScheme.primary,
      title: context.l10n.gasCalculators_tab_mod,
      subtitle: context.l10n.gasCalculators_desc_mod,
    ),
    tool(
      id: 'best-mix',
      icon: Icons.science,
      color: colorScheme.tertiary,
      title: context.l10n.gasCalculators_tab_bestMix,
      subtitle: context.l10n.gasCalculators_desc_bestMix,
    ),
    tool(
      id: 'rmv',
      icon: Icons.air,
      color: colorScheme.primary,
      title: context.l10n.gasCalculators_tab_rmv,
      subtitle: context.l10n.gasCalculators_desc_rmv,
    ),
    tool(
      id: 'consumption',
      icon: Icons.local_gas_station,
      color: colorScheme.secondary,
      title: context.l10n.gasCalculators_tab_consumption,
      subtitle: context.l10n.gasCalculators_desc_consumption,
    ),
    tool(
      id: 'rock-bottom',
      icon: Icons.warning_amber,
      color: colorScheme.error,
      title: context.l10n.gasCalculators_tab_rockBottom,
      subtitle: context.l10n.gasCalculators_desc_rockBottom,
    ),
    tool(
      id: 'mnd',
      icon: Icons.psychology,
      color: Colors.teal,
      title: context.l10n.gasCalculators_tab_mnd,
      subtitle: context.l10n.gasCalculators_desc_mnd,
    ),
    tool(
      id: 'icd',
      icon: Icons.compare_arrows,
      color: Colors.deepOrange,
      title: context.l10n.gasCalculators_tab_icd,
      subtitle: context.l10n.gasCalculators_desc_icd,
    ),
    tool(
      id: 'density',
      icon: Icons.compress,
      color: Colors.indigo,
      title: context.l10n.gasCalculators_tab_density,
      subtitle: context.l10n.gasCalculators_desc_density,
    ),
    tool(
      id: 'blender',
      icon: Icons.gas_meter,
      color: colorScheme.primary.withValues(alpha: 0.8),
      title: context.l10n.gasCalculators_tab_blender,
      subtitle: context.l10n.gasCalculators_desc_blender,
    ),
  ];
}
