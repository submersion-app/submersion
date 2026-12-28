import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/cylinder_configs/domain/services/dive_tank_config_adapter.dart';
import 'package:submersion/features/cylinder_configs/domain/services/tank_config_capture.dart';
import 'package:submersion/features/cylinder_configs/presentation/providers/cylinder_config_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_name_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/remeasured_on_font_change.dart';

const _uuid = Uuid();

/// Whether the saved-tanks bar is open. Session-scoped, like the rest of the
/// planner's collapse state: a diver who opened it wants it open while they
/// build this plan, not forever.
final savedTanksExpandedProvider = StateProvider<bool>((_) => false);

/// Names the planner gave its saved-cylinders folder before issue #5106
/// renamed tanks to cylinders, by language. A folder still named one of them
/// is the folder saves go to, so a diver who saved before does not get a
/// second one.
const kFormerSavedTanksFolderNames = {
  'Saved tanks',
  'Bouteilles enregistrées',
  'מכלים שמורים',
};

/// A bar above the plan's tanks that opens into the diver's saved cylinders.
///
/// Saved cylinders are the app's cylinder-configuration items, so a rig
/// entered once - in the planner, the dive editor, or the equipment pages -
/// is a tap away from any plan. Each cylinder is its own object: the box lists
/// them flat, tapping one adds that one tank to the plan, and saving stores
/// one tank at a time under a name the diver gives it. Tanks saved from the
/// planner collect in a single configuration named after this bar, so the
/// equipment pages show them as one tidy list rather than one configuration
/// per tank.
class PlanSavedTanksBar extends ConsumerWidget {
  const PlanSavedTanksBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final expanded = ref.watch(savedTanksExpandedProvider);
    final configs =
        ref.watch(cylinderConfigsProvider).valueOrNull ??
        const <CylinderConfig>[];
    // A plan holds breathing gas only, so a saved suit inflation bottle is
    // not offered here (issue #4243).
    final items = [
      for (final config in configs)
        for (final item in config.items)
          // Nor a surface supply hose (issue #5753).
          if (item.tankRole.isPlannable) item,
    ];
    final units = ref.watch(unitFormatterProvider);
    final planTanks = ref.watch(
      divePlanNotifierProvider.select((s) => s.tanks),
    );

    final title = items.isNotEmpty
        ? '${l10n.divePlanner_savedTanks_title} (${items.length})'
        : l10n.divePlanner_savedTanks_title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => ref
              .read(savedTanksExpandedProvider.notifier)
              .update((open) => !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Icon(
                  Icons.bookmark_outline,
                  size: 18,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: theme.textTheme.labelLarge)),
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: theme.colorScheme.outline,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items.isEmpty)
                  Text(
                    l10n.divePlanner_savedTanks_empty,
                    style: theme.textTheme.bodySmall,
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in items)
                        _SavedTankChip(
                          item: item,
                          units: units,
                          onPick: (item) => _addTank(ref, item),
                        ),
                    ],
                  ),
                const SizedBox(height: 4),
                // Side by side when the pane is wide enough, stacked when it
                // is not: the editor pane can be narrower than two buttons.
                if (offersLogbookChanges)
                  OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.start,
                    spacing: 8,
                    children: [
                      // One tank at a time: the diver picks which of the plan's
                      // tanks to keep, then names it.
                      PopupMenuButton<DiveTank>(
                        enabled: planTanks.isNotEmpty,
                        tooltip: l10n.divePlanner_savedTanks_save,
                        onSelected: (tank) => _saveTank(context, ref, tank),
                        itemBuilder: (context) => [
                          for (final tank in planTanks.inGasOrder)
                            PopupMenuItem<DiveTank>(
                              value: tank,
                              child: Text(
                                '${tank.name ?? tank.gasMix.localizedName(l10n)} · '
                                '${tank.gasMix.localizedName(l10n)} · '
                                '${units.formatTankVolume(tank.volume, tank.workingPressure)}',
                              ),
                            ),
                        ],
                        child: _MenuLabel(
                          icon: Icons.save_outlined,
                          text: l10n.divePlanner_savedTanks_save,
                          enabled: planTanks.isNotEmpty,
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            context.push('/equipment/cylinder-configs'),
                        child: Text(l10n.divePlanner_savedTanks_manage),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// Append one saved cylinder to the plan as a new tank, gas and all.
  void _addTank(WidgetRef ref, CylinderConfigItem item) {
    final state = ref.read(divePlanNotifierProvider);
    final tank = const DiveTankConfigAdapter().tankFromItem(
      item,
      id: _uuid.v4(),
      order: state.tanks.length,
    );
    ref.read(divePlanNotifierProvider.notifier).addTank(tank);
  }

  /// Save one of the plan's tanks as a saved cylinder under a name the diver
  /// gives it, then open the bar so they see it there.
  ///
  /// The tank joins the configuration named after this bar, created on first
  /// use for the active diver, so every tank saved from the planner lives in
  /// one place on the equipment pages.
  ///
  /// The role is derived on the way out. Inside the planner a tank's stored
  /// role is the diver's raw input - `bailout`, or the `backGas` placeholder
  /// meaning "derive me" - and `TankRoleResolver` works the real role out
  /// from the gas and the segments each time it is needed. A saved cylinder
  /// has no plan around it to derive from, so it has to carry the resolved
  /// role or every bottle saved from here would read back as back gas.
  Future<void> _saveTank(
    BuildContext context,
    WidgetRef ref,
    DiveTank tank,
  ) async {
    final l10n = context.l10n;
    final gasName = tank.gasMix.localizedName(l10n);
    final name = await showPlanNameDialog(
      context,
      initialName: tank.name ?? gasName,
      title: l10n.divePlanner_savedTanks_saveTitle,
      fieldLabel: l10n.divePlanner_savedTanks_nameField,
    );
    if (name == null || !context.mounted) return;
    // An unnamed tank kept under the gas it was offered as stays unnamed, so
    // the saved cylinder names its gas in the app language rather than
    // keeping today's word for it (issue #5744).
    final savedName = tank.name == null && name.trim() == gasName ? null : name;

    try {
      final repository = ref.read(cylinderConfigRepositoryProvider);
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      final folderName = l10n.divePlanner_savedTanks_title;

      // A folder made before cylinders were called cylinders keeps its old
      // name, and saves still go to it (issue #5106).
      final folderNames = {folderName, ...kFormerSavedTanksFolderNames};
      final existing = (await repository.getAllConfigs(
        diverId: diverId,
        includeItems: true,
      )).where((c) => c.equipmentId == null && folderNames.contains(c.name));
      final folder = existing.isEmpty ? null : existing.first;
      final configId =
          folder?.id ??
          await repository.createConfig(diverId: diverId, name: folderName);

      final roles = const TankRoleResolver().rolesFor(
        divePlanFromState(ref.read(divePlanNotifierProvider)),
      );
      final captured = const TankConfigCapture().fromTanks(
        tanks: [
          tank.copyWith(name: savedName, role: roles[tank.id] ?? tank.role),
        ],
        configId: configId,
        // The repository mints ids for empty ones.
        newId: (_) => '',
      );
      await repository.saveItems(configId, [...?folder?.items, ...captured]);
      if (!context.mounted) return;
      invalidateCylinderConfigs(ref, configId: configId);
      ref.read(savedTanksExpandedProvider.notifier).state = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.divePlanner_savedTanks_saved)),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }
}

/// A text-button look for the save menu, so it sits level with Manage.
class _MenuLabel extends StatelessWidget {
  const _MenuLabel({
    required this.icon,
    required this.text,
    required this.enabled,
  });

  final IconData icon;
  final String text;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = enabled
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface.withValues(alpha: 0.38);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(text, style: theme.textTheme.labelLarge?.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _SavedTankChip extends StatelessWidget {
  const _SavedTankChip({
    required this.item,
    required this.units,
    required this.onPick,
  });

  final CylinderConfigItem item;
  final UnitFormatter units;
  final ValueChanged<CylinderConfigItem> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gas = GasMix(o2: item.o2Percent, he: item.hePercent);
    final size = units.formatTankVolume(item.volumeL, item.workingPressureBar);
    return ActionChip(
      avatar: const Icon(Icons.add, size: 16),
      // Re-measured when a font arrives late, such as a web fallback for a
      // saved label's glyph, or the label overflows its chip (issue #5473).
      label: RemeasuredOnFontChange(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(item.label ?? gas.localizedName(context.l10n)),
            Text(
              '${gas.localizedName(context.l10n)} • $size',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      onPressed: () => onPick(item),
    );
  }
}
