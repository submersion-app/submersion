import 'package:flutter/material.dart';

import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Path the calculators hang off, and the page that lists them.
const String kGasCalculatorsRoutePrefix = '/planning/$kGasCalculatorsToolId';

/// Path the Gas blender hub's calculators hang off, and the page listing them.
const String kGasBlenderRoutePrefix = '/planning/$kGasBlenderToolId';

/// Id of the Trimix blender within the Gas blender hub.
const String kTrimixBlenderId = 'trimix';

/// The id the Trimix blender had while it was one of the gas calculators.
/// Links to it still arrive and are redirected (issue #6157).
const String kLegacyBlenderId = 'blender';

/// The blender's archive of paid invoices. A static sibling of the
/// per-calculator routes generated from [kGasBlenderIds] rather than a
/// child of the blender's own route, since the blender route itself is
/// generated from that loop and has no `routes:` of its own to hang a child
/// off.
const String kBlenderInvoiceArchiveRoute =
    '$kGasBlenderRoutePrefix/$kTrimixBlenderId/invoices';

/// The Trimix Mixer's settings page, which lives under Settings rather than
/// under the calculator: the button on the calculator and the Settings >
/// Manage > Planning entry open the same route, so neither can drift into a
/// second way of reaching the page.
const String kTrimixMixerSettingsRoute = '/settings/trimix-mixer';

/// Query parameter of [kTrimixMixerSettingsRoute]: the calculator whose
/// settings to show. Without it the page shows all of them.
const String kBlenderSettingsToolParam = 'for';

/// Where the settings button of the Gas blender calculator [toolId] leads.
String blenderSettingsLocation(String toolId) => toolId == kTrimixBlenderId
    ? kTrimixMixerSettingsRoute
    : Uri(
        path: kTrimixMixerSettingsRoute,
        queryParameters: {kBlenderSettingsToolParam: toolId},
      ).toString();

/// Ids of the calculators, in display order.
///
/// Shared by the router, the detail page, and the tests so a new calculator
/// cannot be added to the list and forgotten in the switch.
const List<String> kGasCalculatorIds = [
  'mod',
  'best-mix',
  'consumption',
  'rock-bottom',
  'mnd',
  'icd',
  'density',
];

/// Ids of the Gas blender hub's calculators, in display order.
const List<String> kGasBlenderIds = [
  kTrimixBlenderId,
  'nitrox',
  'top-up',
  'transfill',
];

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
  ];
}

/// The Gas blender hub's calculators, in display order.
List<PlanningTool> gasBlenderToolsOf(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  final l10n = context.l10n;

  return [
    PlanningTool(
      id: kTrimixBlenderId,
      icon: SubmersionIcons.trimix,
      color: colorScheme.primary,
      title: l10n.gasCalculators_tab_blender,
      subtitle: l10n.gasCalculators_desc_blender,
      routePrefix: kGasBlenderRoutePrefix,
    ),
    PlanningTool(
      id: 'nitrox',
      icon: SubmersionIcons.nitrox,
      color: colorScheme.tertiary,
      title: l10n.gasBlender_nitrox_title,
      subtitle: l10n.gasBlender_nitrox_desc,
      routePrefix: kGasBlenderRoutePrefix,
    ),
    PlanningTool(
      id: 'top-up',
      icon: Icons.vertical_align_top,
      color: colorScheme.secondary,
      title: l10n.gasBlender_topUp_title,
      subtitle: l10n.gasBlender_topUp_desc,
      routePrefix: kGasBlenderRoutePrefix,
    ),
    PlanningTool(
      id: 'transfill',
      icon: Icons.sync_alt,
      color: colorScheme.primary.withValues(alpha: 0.8),
      title: l10n.gasBlender_transfill_title,
      subtitle: l10n.gasBlender_transfill_desc,
      routePrefix: kGasBlenderRoutePrefix,
    ),
  ];
}
