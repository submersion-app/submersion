import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/connections/presentation/connections_links.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filter_action.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filter_bar.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

/// Insights category data model.
class InsightsCategory {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  /// A category that opens its own full page (rather than a detail pane
  /// beside the list) names that page's location here.
  final String? route;

  const InsightsCategory({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    this.route,
  });

  /// Where tapping the category goes on its own: its full page when it has
  /// one, otherwise its Insights detail page.
  String get location => route ?? '/insights/$id';
}

/// The explorer's own accent, so the tile matches the explorer in both
/// brightnesses (the dark shade stays legible on a dark surface).
Color _connectionsAccent(BuildContext context) {
  final theme = Theme.of(context);
  return FeatureAccentColors.resolve(theme).of('connections') ??
      theme.colorScheme.primary;
}

/// List of all statistics categories (static structure, titles filled at build time).
List<InsightsCategory> insightsCategoriesOf(BuildContext context) => [
  InsightsCategory(
    id: 'overview',
    icon: Icons.dashboard_outlined,
    title: context.l10n.insights_category_overview_title,
    subtitle: context.l10n.insights_category_overview_subtitle,
    color: Colors.blueGrey,
  ),
  InsightsCategory(
    id: 'connections',
    icon: Icons.hub_outlined,
    title: context.l10n.connections_title,
    subtitle: context.l10n.insights_category_connections_subtitle,
    color: _connectionsAccent(context),
    route: kConnectionsLocation,
  ),
  InsightsCategory(
    id: 'map',
    icon: Icons.map_outlined,
    title: context.l10n.insights_category_map_title,
    subtitle: context.l10n.insights_category_map_subtitle,
    color: Colors.indigo,
  ),
  InsightsCategory(
    id: 'gas',
    icon: Icons.air,
    title: context.l10n.insights_category_gas_title,
    subtitle: context.l10n.insights_category_gas_subtitle,
    color: Colors.blue,
  ),
  InsightsCategory(
    id: 'progression',
    icon: Icons.trending_up,
    title: context.l10n.insights_category_progression_title,
    subtitle: context.l10n.insights_category_progression_subtitle,
    color: Colors.green,
  ),
  InsightsCategory(
    id: 'focus',
    icon: Icons.filter_center_focus,
    title: context.l10n.insights_focus_title,
    subtitle: context.l10n.insights_category_focus_subtitle,
    color: Colors.deepOrange,
  ),
  InsightsCategory(
    id: 'conditions',
    icon: Icons.thermostat,
    title: context.l10n.insights_category_conditions_title,
    subtitle: context.l10n.insights_category_conditions_subtitle,
    color: Colors.orange,
  ),
  InsightsCategory(
    id: 'social',
    icon: Icons.people,
    title: context.l10n.insights_category_social_title,
    subtitle: context.l10n.insights_category_social_subtitle,
    color: Colors.purple,
  ),
  InsightsCategory(
    id: 'geographic',
    icon: Icons.public,
    title: context.l10n.insights_category_geographic_title,
    subtitle: context.l10n.insights_category_geographic_subtitle,
    color: Colors.teal,
  ),
  InsightsCategory(
    id: 'marine-life',
    icon: MdiIcons.fish,
    title: context.l10n.insights_category_marineLife_title,
    subtitle: context.l10n.insights_category_marineLife_subtitle,
    color: Colors.cyan,
  ),
  InsightsCategory(
    id: 'time-patterns',
    icon: Icons.schedule,
    title: context.l10n.insights_category_timePatterns_title,
    subtitle: context.l10n.insights_category_timePatterns_subtitle,
    color: Colors.amber,
  ),
  InsightsCategory(
    id: 'equipment',
    icon: Icons.build,
    title: context.l10n.insights_category_equipment_title,
    subtitle: context.l10n.insights_category_equipment_subtitle,
    color: Colors.brown,
  ),
  InsightsCategory(
    id: 'profile',
    icon: Icons.show_chart,
    title: context.l10n.insights_category_profile_title,
    subtitle: context.l10n.insights_category_profile_subtitle,
    color: Colors.indigo,
  ),
];

/// Content widget for the statistics category list, used in master-detail layout.
class InsightsListContent extends ConsumerWidget {
  final void Function(String?)? onItemSelected;
  final String? selectedId;
  final bool showAppBar;

  const InsightsListContent({
    super.key,
    this.onItemSelected,
    this.selectedId,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = insightsCategoriesOf(context);
    void open(InsightsCategory category) {
      final route = category.route;
      if (route != null) {
        context.push(route);
      } else if (onItemSelected != null) {
        onItemSelected!(category.id);
      }
    }

    final listContent = KeyboardListNavigator(
      keys: [for (final c in categories) c.id],
      currentKey: selectedId,
      onMove: (id) {
        final category = categories.firstWhere((c) => c.id == id);
        // A category with a route of its own opens a page rather than the pane,
        // so it waits for Enter even beside the pane.
        moveListCursor(
          context,
          canOpen: category.route == null && onItemSelected != null,
          open: () => open(category),
          highlight: () {},
        );
      },
      onActivate: (id) => open(categories.firstWhere((c) => c.id == id)),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: categories.length,
        separatorBuilder: (context, index) {
          if (index == 0) {
            return const Divider(height: 16, thickness: 1);
          }
          return const Divider(height: 1);
        },
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = selectedId == category.id;

          return KeyboardListItem(
            navigationKey: category.id,
            child: _InsightsCategoryTile(
              category: category,
              isSelected: isSelected,
              onTap: () => open(category),
            ),
          );
        },
      ),
    );

    if (!showAppBar) {
      return Column(
        children: [
          _buildCompactAppBar(context, ref),
          const InsightsFilterBar(),
          Expanded(child: listContent),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.insights_appBar_title),
        actions: [
          IconButton(
            icon: const Icon(Icons.emoji_events),
            tooltip: context.l10n.insights_tooltip_diveRecords,
            onPressed: () {
              context.push('/records');
            },
          ),
          const InsightsFilterAction(),
        ],
      ),
      body: listContent,
    );
  }

  Widget _buildCompactAppBar(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text(
            context.l10n.insights_appBar_title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.emoji_events, size: 20),
            tooltip: context.l10n.insights_tooltip_diveRecords,
            onPressed: () {
              context.push('/records');
            },
          ),
          const InsightsFilterAction(iconSize: 20),
        ],
      ),
    );
  }
}

class _InsightsCategoryTile extends StatelessWidget {
  final InsightsCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  const _InsightsCategoryTile({
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selectedLabel = isSelected
        ? context.l10n.insights_listContent_selectedSuffix
        : '';

    return Semantics(
      button: true,
      label: '${category.title}, ${category.subtitle}$selectedLabel',
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: ListTile(
          leading: ExcludeSemantics(
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: category.color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(category.icon, color: category.color, size: 24),
            ),
          ),
          title: Text(
            category.title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          subtitle: Text(
            category.subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Icon(
            Icons.chevron_right,
            color: colorScheme.onSurfaceVariant,
          ).excludeFromSemantics(),
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
        ),
      ),
    );
  }
}
