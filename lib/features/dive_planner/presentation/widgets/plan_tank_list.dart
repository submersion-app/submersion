import 'package:flutter/material.dart';
import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/icons/mdi_icons.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/deco_ppo2_limits.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_saved_tanks_bar.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_tank_edit_dialog.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_tank_chip.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/tank_mod.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_setting_group.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_setting_scope.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Widget for managing tanks in a dive plan.
class PlanTankList extends ConsumerWidget {
  const PlanTankList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planState = ref.watch(divePlanNotifierProvider);
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    // The planner derives roles rather than storing them, so each chip's
    // glyph follows the plan as the diver edits it (issue #2901).
    final roles = const TankRoleResolver().rolesFor(
      divePlanFromState(planState),
    );
    // A plan whose dive has been dived is locked (issue #3565): its tanks
    // show, with nothing that offers to change them.
    final locked = ref.watch(planLockedProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    MdiIcons.divingScubaTank,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.divePlanner_label_tanks,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                if (!locked)
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: context.l10n.divePlanner_action_addTank,
                    onPressed: () => _showAddTankDialog(context, ref, units),
                  ),
              ],
            ),
            // In a series, whose tanks these are (issue #3565).
            const PlanSettingScopeLabel(PlanSettingGroup.tanks),
            if (!locked) const PlanSettingScopeActions(PlanSettingGroup.tanks),
            // A later dive of a repetitive series starts its tanks where
            // the dive before left them (issue #3565). On its own line: the
            // header has no room for it in the editor pane.
            if (!locked && ref.watch(seriesFillPressuresProvider).isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.local_gas_station_outlined),
                  label: Text(context.l10n.plannerSeries_fillAll),
                  onPressed: () => ref
                      .read(planSeriesNotifierProvider.notifier)
                      .fillAllTanks(),
                ),
              ),
            const SizedBox(height: 8),

            // Saved tanks, collapsed by default: a bar that opens into the
            // diver's saved cylinders, each a tap away from joining the plan.
            if (!locked) const PlanSavedTanksBar(),

            // A CCR plan groups its two mandatory loop slots -- the
            // diluent(s) and the oxygen supply -- apart from the open-circuit
            // bailout cylinders, which is what every other cylinder is
            // (#3220). Neither slot is ever bailout gas; a diver who wants
            // oxygen on bailout adds a separate cylinder below.
            if (planState.mode == PlanMode.ccr) ...[
              _groupHeading(theme, context.l10n.divePlanner_label_loopGases),
              _chips(
                context,
                ref,
                units,
                planState,
                roles,
                _loopTanks(planState),
              ),
              const SizedBox(height: 12),
              _groupHeading(theme, context.l10n.divePlanner_label_bailoutGases),
              if (_bailoutTanks(planState).isEmpty)
                Text(
                  // A diluent that is also the bailout (issue #5499) stays
                  // with the loop slots, but the plan does carry bailout gas.
                  planState.tanks.any((t) => t.isBailoutDiluent)
                      ? context.l10n.divePlanner_label_bailoutFromDiluent
                      : context.l10n.divePlanner_label_noBailout,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                )
              else
                _chips(
                  context,
                  ref,
                  units,
                  planState,
                  roles,
                  _bailoutTanks(planState),
                ),
            ] else
              _chips(context, ref, units, planState, roles, planState.tanks),
          ],
        ),
      ),
    );
  }

  /// Diluent(s) first, then the oxygen slot.
  static List<DiveTank> _loopTanks(DivePlanState s) => [
    ...s.tanks.where((t) => t.role == TankRole.diluent),
    ...s.tanks.where((t) => t.role == TankRole.oxygenSupply),
  ];

  static List<DiveTank> _bailoutTanks(DivePlanState s) => s.tanks
      .where(
        (t) => t.role != TankRole.diluent && t.role != TankRole.oxygenSupply,
      )
      .toList();

  /// Whether the chip offers a delete: never the last cylinder, and on a CCR
  /// plan never the oxygen slot or the last diluent (#3220).
  static bool _canDelete(DivePlanState s, DiveTank tank) {
    if (s.tanks.length <= 1) return false;
    if (s.mode != PlanMode.ccr) return true;
    if (tank.role == TankRole.oxygenSupply) return false;
    if (tank.role == TankRole.diluent) {
      return s.tanks.where((t) => t.role == TankRole.diluent).length > 1;
    }
    return true;
  }

  Widget _groupHeading(ThemeData theme, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.outline,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _chips(
    BuildContext context,
    WidgetRef ref,
    UnitFormatter units,
    DivePlanState planState,
    Map<String, TankRole> roles,
    List<DiveTank> tanks,
  ) {
    final isCcr = planState.mode == PlanMode.ccr;
    final limits = _modLimits(planState, units);
    final fillable = ref.watch(seriesFillPressuresProvider);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: tanks.inGasOrder.map((tank) {
        final isLoopSlot =
            isCcr &&
            (tank.role == TankRole.diluent ||
                tank.role == TankRole.oxygenSupply);
        final role = roles[tank.id] ?? tank.role;
        final modCheck = modOverrideCheck(
          tank.copyWith(role: role),
          bottomPpO2: limits.bottom,
          decoPpO2: limits.deco,
          diluentPpO2: limits.diluent,
        );
        final chip = PlanTankChip(
          tank: tank,
          role: role,
          units: units,
          modLabel: switch (tank.decoSwitchDepth) {
            final depth? => context.l10n.tankMod_chip(
              units.formatDepth(depth, decimals: 0),
            ),
            null => null,
          },
          modExceedsLimit: modCheck?.exceedsLimit ?? false,
          // A diluent that is also the bailout (issue #5499) names both.
          roleBadge: !isLoopSlot
              ? null
              : tank.isBailoutDiluent
              ? [
                  TankRole.diluent.localizedName(context.l10n),
                  TankRole.bailout.localizedName(context.l10n),
                ].join(' / ')
              : tank.role.localizedName(context.l10n),
          onEdit: () => _showEditTankDialog(context, ref, tank, units),
          onDelete:
              !ref.watch(planLockedProvider) && _canDelete(planState, tank)
              ? () => ref
                    .read(divePlanNotifierProvider.notifier)
                    .removeTank(tank.id)
              : null,
        );
        if (!fillable.containsKey(tank.id)) return chip;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: chip),
            IconButton(
              // Compact, so a typical tank chip keeps its full detail line
              // beside it in the 320 px editor pane.
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.local_gas_station_outlined),
              tooltip: context.l10n.plannerSeries_fill(
                (tank.name?.isNotEmpty ?? false)
                    ? tank.name!
                    : tank.gasMix.localizedName(context.l10n),
              ),
              onPressed: () => ref
                  .read(planSeriesNotifierProvider.notifier)
                  .fillTank(tank.id),
            ),
          ],
        );
      }).toList(),
    );
  }

  void _showAddTankDialog(
    BuildContext context,
    WidgetRef ref,
    UnitFormatter units,
  ) {
    showDialog(
      context: context,
      builder: (context) => PlanTankEditDialog(
        units: units,
        modLimits: _modLimits(ref.read(divePlanNotifierProvider), units),
        mode: ref.read(divePlanNotifierProvider).mode,
        bestMix: ref.read(planBestMixProvider),
        resolveRole: _roleResolverFor(ref),
        onSave: (tank) {
          ref.read(divePlanNotifierProvider.notifier).addTank(tank);
        },
      ),
    );
  }

  void _showEditTankDialog(
    BuildContext context,
    WidgetRef ref,
    DiveTank tank,
    UnitFormatter units,
  ) {
    final planState = ref.read(divePlanNotifierProvider);
    final isCcr = planState.mode == PlanMode.ccr;
    showDialog(
      context: context,
      builder: (context) => PlanTankEditDialog(
        tank: tank,
        units: units,
        modLimits: _modLimits(planState, units),
        mode: planState.mode,
        lockedOxygenSlot: isCcr && tank.role == TankRole.oxygenSupply,
        isOnlyDiluent:
            isCcr &&
            tank.role == TankRole.diluent &&
            planState.tanks.where((t) => t.role == TankRole.diluent).length ==
                1,
        bestMix: ref.read(planBestMixProvider),
        resolveRole: _roleResolverFor(ref),
        onSave: (updated) {
          ref
              .read(divePlanNotifierProvider.notifier)
              .updateTank(tank.id, updated);
        },
      ),
    );
  }
}

/// The ppO2 limits each tank's default MOD is worked out at (issue #3567):
/// the plan's own, falling back to the diver's settings, as the plan engine
/// resolves them. [deco] carries the per-O2-band limits too (issue #3580),
/// including this plan's own Off/Custom choice (issue #3580 follow-up,
/// caught by a Copilot review): a plan that turned bands/explicit-depth off
/// must size a tank's default MOD the same way the plan engine itself
/// would, not fall back to the Settings toggle as if the plan had no say.
({double bottom, DecoPpO2Limits deco, double diluent}) _modLimits(
  DivePlanState state,
  UnitFormatter units,
) => (
  bottom: state.ppO2Bottom ?? units.settings.ppO2MaxWorking,
  deco: DecoPpO2Limits.forPlan(
    flat: state.ppO2Deco ?? units.settings.ppO2MaxDeco,
    settingsBandsEnabled: units.settings.ppO2DecoBandsEnabled,
    settingsBand1: units.settings.ppO2DecoBand1,
    settingsBand2: units.settings.ppO2DecoBand2,
    settingsBand3: units.settings.ppO2DecoBand3,
    settingsMaxO2DepthEnabled: units.settings.maxO2DepthEnabled,
    settingsMaxO2DepthMeters: units.settings.maxO2DepthMeters,
    band1: state.ppO2DecoBand1,
    band2: state.ppO2DecoBand2,
    band3: state.ppO2DecoBand3,
    bandsExplicitlyOff: state.ppO2DecoBandsExplicitlyOff,
    maxO2DepthMeters: state.maxO2DepthMeters,
    maxO2DepthExplicitlyOff: state.maxO2DepthExplicitlyOff,
  ),
  diluent: units.settings.ccrDiluentModPpO2,
);

/// The role [TankRoleResolver] would give a cylinder, as the dialog has it
/// so far, once saved into the current plan: in place of the tank with its
/// id, or added to the end when it is new.
TankRole Function(DiveTank provisional) _roleResolverFor(WidgetRef ref) {
  final plan = divePlanFromState(ref.read(divePlanNotifierProvider));
  return (provisional) {
    final isNew = plan.tanks.every((t) => t.id != provisional.id);
    final tanks = [
      for (final t in plan.tanks) t.id == provisional.id ? provisional : t,
      if (isNew) provisional,
    ];
    return const TankRoleResolver().rolesFor(
      plan.copyWith(tanks: tanks),
    )[provisional.id]!;
  };
}
