import 'package:flutter/material.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_calculators_providers.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_list_content.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// A calculator hub's list: its calculators, then the safety disclaimer.
/// Gas Calculators and Gas blender are both one.
///
/// Rendered on its own on narrow windows, and as the master pane of the hub's
/// split view on desktop. [onToolSelected] is supplied only in the
/// second case; when it is null every row navigates as a full page. This is
/// the same contract [PlanningListContent] follows, and the rows are the same
/// [PlanningTile], so the two lists cannot drift apart visually.
class CalculatorHubListContent extends ConsumerWidget {
  const CalculatorHubListContent({
    super.key,
    required this.title,
    required this.tools,
    required this.onReset,
    this.onToolSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  final String title;
  final List<PlanningTool> tools;

  /// Returns all of the hub's calculators to their defaults.
  final void Function(WidgetRef ref) onReset;

  /// Called with a calculator id when a row is tapped in split view.
  final void Function(String?)? onToolSelected;

  /// Calculator currently shown in the detail pane, highlighted in the list.
  final String? selectedId;

  /// Whether this is a page in its own right. When false the list is a master
  /// pane and uses the compact [PlanningToolPane] header instead, so it lines
  /// up with the detail pane beside it.
  final bool showAppBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reset belongs to the list rather than to any one calculator: it returns
    // all of them to their defaults at once.
    final actions = [
      IconButton(
        icon: const Icon(Icons.refresh),
        onPressed: () => onReset(ref),
        tooltip: context.l10n.gasCalculators_resetAll,
      ),
    ];

    final list = KeyboardListNavigator(
      keys: [for (final tool in tools) tool.id],
      currentKey: selectedId,
      onMove: (id) {
        final tool = tools.firstWhere((t) => t.id == id);
        moveListCursor(
          context,
          canOpen: !tool.isFullPage && onToolSelected != null,
          open: () => onToolSelected!(id),
          highlight: () {},
        );
      },
      onActivate: (id) => PlanningTile.select(
        context,
        tools.firstWhere((t) => t.id == id),
        onToolSelected,
      ),
      child: ListView(
        children: [
          const SizedBox(height: 8),
          ...List.generate(tools.length * 2 - 1, (index) {
            if (index.isOdd) return const Divider(height: 1);
            final tool = tools[index ~/ 2];
            return KeyboardListItem(
              navigationKey: tool.id,
              child: PlanningTile(
                tool: tool,
                selected: tool.id == selectedId,
                onToolSelected: onToolSelected,
              ),
            );
          }),
          const Divider(height: 1),
          const SizedBox(height: 16),
          const _Disclaimer(),
          const SizedBox(height: 16),
        ],
      ),
    );

    if (!showAppBar) {
      return PlanningToolPane(
        // The page is pushed from Planning, so there is a route to pop. A
        // cold deep link straight to this URL has none, and an inert back
        // button reads as broken; AppBar makes the same test for its own
        // leading slot.
        leading: Navigator.of(context).canPop() ? const BackButton() : null,
        title: title,
        actions: actions,
        child: list,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: list,
    );
  }
}

/// The Gas Calculators list.
class GasCalculatorsListContent extends StatelessWidget {
  const GasCalculatorsListContent({
    super.key,
    this.onToolSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  final void Function(String?)? onToolSelected;
  final String? selectedId;
  final bool showAppBar;

  @override
  Widget build(BuildContext context) => CalculatorHubListContent(
    title: context.l10n.gasCalculators_title,
    tools: gasCalculatorToolsOf(context),
    onReset: resetGasCalculators,
    onToolSelected: onToolSelected,
    selectedId: selectedId,
    showAppBar: showAppBar,
  );
}

/// The Gas blender list.
class GasBlenderListContent extends StatelessWidget {
  const GasBlenderListContent({
    super.key,
    this.onToolSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  final void Function(String?)? onToolSelected;
  final String? selectedId;
  final bool showAppBar;

  @override
  Widget build(BuildContext context) => CalculatorHubListContent(
    title: context.l10n.planning_card_gasBlender_title,
    tools: gasBlenderToolsOf(context),
    onReset: resetGasBlenderTools,
    onToolSelected: onToolSelected,
    selectedId: selectedId,
    showAppBar: showAppBar,
  );
}

/// The same planning disclaimer the hub carries. These calculators feed dive
/// plans, so the reminder travels with them.
class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        color: colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                color: colorScheme.onSurfaceVariant,
              ).excludeFromSemantics(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.planning_info_disclaimer,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
