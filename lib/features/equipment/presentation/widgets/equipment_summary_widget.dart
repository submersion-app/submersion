import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/accessibility/semantic_helpers.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/gear_alert_marks.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_labels_of.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';

/// Summary widget shown when no equipment is selected.
class EquipmentSummaryWidget extends ConsumerWidget {
  const EquipmentSummaryWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allEquipmentAsync = ref.watch(allEquipmentProvider);
    // The summary counts everything with a clock due, both severities.
    final serviceDueAsync = ref.watch(
      serviceDueEquipmentProvider(ServiceDueFilter.any),
    );

    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(context),
            const SizedBox(height: 24),
            allEquipmentAsync.when(
              data: (equipment) => _buildOverview(
                context,
                ref,
                equipment,
                serviceDueAsync.value ?? [],
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  Center(child: Text('${context.l10n.common_label_error}: $e')),
            ),
            if (offersLogbookChanges) ...[
              const SizedBox(height: 24),
              _buildQuickActions(context),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.backpack,
              size: 32,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Text(
              context.l10n.equipment_summary_title,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          context.l10n.equipment_summary_selectPrompt,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildOverview(
    BuildContext context,
    WidgetRef ref,
    List<EquipmentItem> equipment,
    List<EquipmentItem> serviceDue,
  ) {
    // serviceDue mixes due-soon and overdue items, so the section reads red
    // only when something is actually overdue and amber otherwise.
    final dueClocks = ref.watch(dueClocksProvider).value ?? const [];
    final anyOverdue = dueClocks.any(
      (c) => c.status.severity == ServiceClockSeverity.overdue,
    );
    // Keyed by item so each row can render its own severity: the card's
    // swatch is the worst across the section, which made an overdue item
    // and a due-soon item look identical (#2260).
    //
    // Reduced with isMoreUrgentClock rather than written as a map
    // comprehension: an item with several clocks appears several times, and
    // a comprehension keeps the LAST, which is the least urgent given this
    // list arrives worst-first. Ranking explicitly also stops the row
    // depending on how dueClocksProvider happens to sort.
    final clockByItemId = <String, DueClock>{};
    for (final c in dueClocks) {
      final held = clockByItemId[c.item.id];
      if (held == null || isMoreUrgentClock(c.status, held.status)) {
        clockByItemId[c.item.id] = c;
      }
    }
    final status = StatusColors.of(context);
    final serviceSwatch = anyOverdue ? status.alert : status.warn;

    // Wishlist gear (#2025) is not owned: it gets its own count and value
    // cards and stays out of the kit's totals and recent list. Gear the
    // diver does not own (#3326) is counted while they keep it with their
    // own, and never adds to a value.
    final kit = [
      for (final e in equipment)
        if (!e.isOutsideKit) e,
    ];
    final wanted = [
      for (final e in equipment)
        if (e.isWanted) e,
    ];
    final fallbackCurrency = ref.watch(defaultCurrencyProvider);

    // Calculate stats
    int activeCount = 0;
    for (final item in kit) {
      if (item.isActive) {
        activeCount++;
      }
    }

    // Equipment can be priced in different currencies, so totals are kept
    // per currency rather than added into one figure under a single symbol.
    // A rental (issue #5838) is in the kit and counted, but was never
    // bought: a price stored before it became one adds nothing. A fill card's
    // (issue #6093) counts in dive spending.
    final totalsByCurrency = sumByCurrency<dynamic>(
      [
        for (final e in kit)
          if (e.isOwnGear && !e.isFillCard) e,
      ],
      amountOf: (item) => item.purchasePrice as double?,
      currencyOf: (item) => item.purchaseCurrency as String,
      fallbackCode: fallbackCurrency,
    );
    final wantedByCurrency = sumByCurrency<dynamic>(
      wanted,
      amountOf: (item) => item.purchasePrice as double?,
      currencyOf: (item) => item.purchaseCurrency as String,
      fallbackCode: fallbackCurrency,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.equipment_summary_overviewTitle,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _buildStatCard(
              context,
              icon: Icons.backpack,
              value: '${kit.length}',
              label: context.l10n.equipment_summary_totalItems,
              color: Colors.blue,
            ),
            _buildStatCard(
              context,
              icon: Icons.check_circle,
              value: '$activeCount',
              label: context.l10n.equipment_summary_active,
              color: Colors.green,
            ),
            if (serviceDue.isNotEmpty)
              _buildStatCard(
                context,
                icon: Icons.build,
                value: '${serviceDue.length}',
                label: context.l10n.equipment_summary_serviceDue,
                color: serviceSwatch.accent,
              ),
            for (final entry in totalsByCurrency)
              if (entry.value > 0)
                _buildStatCard(
                  context,
                  icon: Icons.attach_money,
                  value: formatMoney(entry.value, entry.key, decimalDigits: 0),
                  // The ISO code in the label too: two dollar totals once
                  // read alike (#1519), and a screen reader announces the
                  // label. The amount carries its own symbol (#5657).
                  label: context.l10n.equipment_summary_totalValue(entry.key),
                  color: Colors.orange,
                ),
            if (wanted.isNotEmpty)
              _buildStatCard(
                context,
                icon: Icons.shopping_bag_outlined,
                value: '${wanted.length}',
                label: context.l10n.enum_equipmentStatus_wanted,
                color: Colors.purple,
              ),
            for (final entry in wantedByCurrency)
              if (entry.value > 0)
                _buildStatCard(
                  context,
                  icon: Icons.shopping_bag_outlined,
                  value: formatMoney(entry.value, entry.key, decimalDigits: 0),
                  label: context.l10n.equipment_summary_wantedValue(entry.key),
                  color: Colors.purple,
                ),
          ],
        ),
        if (serviceDue.isNotEmpty) ...[
          const SizedBox(height: 24),
          _buildServiceDueSection(
            context,
            serviceDue,
            serviceSwatch,
            clockByItemId,
            // Same-named gear gets an identifier (issue #5622).
            ref.watch(gearDisplayNamesProvider).value,
            ref.watch(unitFormatterProvider),
          ),
        ],
        if (kit.isNotEmpty) ...[
          const SizedBox(height: 24),
          _buildEquipmentListPreview(context, ref, kit),
        ],
      ],
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Semantics(
      label: statLabel(name: label, value: value),
      child: SizedBox(
        width: 120,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildServiceDueSection(
    BuildContext context,
    List<EquipmentItem> serviceDue,
    StatusSwatch swatch,
    Map<String, DueClock> clockByItemId,
    Map<String, GearAlertName>? names,
    UnitFormatter units,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.warning, size: 20, color: swatch.accent),
            const SizedBox(width: 8),
            Text(
              context.l10n.equipment_summary_serviceDueTitle,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: swatch.container,
          child: Column(
            children: serviceDue.take(3).map((item) {
              final alertName = gearDisplayName(item, names);
              final name = gearAlertNameText(context.l10n, units, alertName);
              return Semantics(
                button: true,
                label: context.l10n.equipment_summary_serviceDueSemanticLabel(
                  name,
                  item.type.localizedName(context.l10n),
                ),
                child: ListTile(
                  // A solid accent badge, so it stands out on the card; the
                  // onAccent-colored glyph holds 3:1 on it. Not container:
                  // that only read as a glyph while light containers were
                  // pale, and it would vanish now they are solid.
                  leading: CircleAvatar(
                    backgroundColor: swatch.accent,
                    child: Icon(Icons.build, color: swatch.onAccent, size: 20),
                  ),
                  title: Text(
                    alertName.name,
                    style: TextStyle(color: swatch.onContainer),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // What tells same-named gear apart (issue #5622).
                      if (alertName.marks.isNotEmpty)
                        Text(
                          gearMarksText(context.l10n, units, alertName.marks),
                          style: TextStyle(color: swatch.onContainer),
                        ),
                      Text(
                        item.type.localizedName(context.l10n),
                        style: TextStyle(color: swatch.onContainer),
                      ),
                      if (clockByItemId[item.id] case final due?)
                        ServiceStatusIndicator(
                          clock: (
                            ownerId: due.item.id,
                            ownerName: name,
                            status: due.status,
                          ),
                          subjectId: item.id,
                          color: swatch.onContainer,
                        ),
                    ],
                  ),
                  trailing: ExcludeSemantics(
                    child: Icon(Icons.chevron_right, color: swatch.onContainer),
                  ),
                  onTap: () {
                    final state = GoRouterState.of(context);
                    final currentPath = state.uri.path;
                    context.go('$currentPath?selected=${item.id}');
                  },
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildEquipmentListPreview(
    BuildContext context,
    WidgetRef ref,
    List<EquipmentItem> equipment,
  ) {
    final previewItems = equipment.take(3).toList();
    // Compared with all the owned gear, not just the rows shown: an item
    // whose namesake is outside the preview still says which one it is.
    final labels = equipmentRowLabelsOf(context, ref, equipment);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.equipment_summary_recentEquipmentTitle,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: previewItems.map((item) {
              return Semantics(
                button: true,
                label: context.l10n.equipment_summary_recentSemanticLabel(
                  item.name,
                  item.type.localizedName(context.l10n),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.tertiaryContainer,
                    child: Icon(
                      Icons.backpack,
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                  ),
                  title: Text(item.name),
                  subtitle: Text(
                    [
                      ?labels[item.id]?.subtitle,
                      item.type.localizedName(context.l10n),
                    ].join(' · '),
                  ),
                  trailing: const ExcludeSemantics(
                    child: Icon(Icons.chevron_right),
                  ),
                  onTap: () {
                    final state = GoRouterState.of(context);
                    final currentPath = state.uri.path;
                    context.go('$currentPath?selected=${item.id}');
                  },
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.equipment_summary_quickActionsTitle,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () {
                final state = GoRouterState.of(context);
                final currentPath = state.uri.path;
                context.go('$currentPath?mode=new');
              },
              icon: const Icon(Icons.add),
              label: Text(context.l10n.equipment_summary_addEquipmentButton),
            ),
          ],
        ),
      ],
    );
  }
}
