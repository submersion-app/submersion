import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_empty.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/presentation/equipment_service_navigation.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';
import 'package:submersion/features/firmware/presentation/widgets/home_firmware_rows.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The gear nearest its service: a bar per item showing how far through
/// its interval it is, with the time or dives left. Overdue comes first.
class GearServicePanel extends ConsumerWidget {
  const GearServicePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final bars = ref.watch(homeGearServiceProvider);
    final list = bars.value ?? const <GearServiceBar>[];
    // Firmware updates follow the service bars (issue #5104).
    final updates =
        ref.watch(firmwareUpdatesProvider).value ??
        const <FirmwareUpdateEntry>[];
    // Only gear with a service schedule has a clock, so an empty list is
    // either no gear at all or gear with no schedule yet.
    final hasGear = ref.watch(homeHasGearProvider).value ?? false;
    final emptyText = hasGear
        ? l10n.equipment_serviceClocks_empty
        : l10n.dashboard_panel_noGear;
    final max = homeWidthTierOf(context) == HomeWidthTier.phone ? 3 : 5;
    bool any(ServiceClockSeverity s) => list.any((b) => b.status.severity == s);
    // The list narrowed to the bars' worst severity; with nothing due, the
    // whole list, since a due-soon filter would show no rows.
    final ServiceDueFilter? due = any(ServiceClockSeverity.overdue)
        ? ServiceDueFilter.overdue
        : any(ServiceClockSeverity.dueSoon)
        ? ServiceDueFilter.dueSoon
        : null;
    return HomePanel(
      icon: Icons.build_outlined,
      accentKey: HomeAccentKeys.equipment,
      title: l10n.dashboard_panel_gearService,
      // Nothing is said until the clocks have loaded: the empty text read
      // out while loading, or after a failed read, would be untrue.
      semanticsValue: !bars.hasValue
          ? ''
          : list.isNotEmpty
          ? '${list.first.label} ${gearRemainingText(l10n, list.first.status)}'
          // With no clocks the panel shows its firmware updates (#5104).
          : updates.isNotEmpty
          ? '${updates.first.item.name} '
                '${l10n.firmware_home_version(updates.first.status.latest.version)}'
          : emptyText,
      onTap: bars.hasValue && list.isEmpty && !hasGear
          ? () => context.push('/equipment/new')
          : due != null
          ? () => openEquipmentWithServiceDue(context, ref, due)
          : () {
              // Cleared, as the severity route replaces it: a leftover
              // filter would hide some of the gear the panel just showed.
              ref.read(equipmentFilterProvider.notifier).state =
                  const EquipmentFilterState();
              context.push('/equipment');
            },
      fit: HomePanelFit.clip,
      child: HomePanelAsync<List<GearServiceBar>>(
        value: bars,
        isEmpty: (b) => b.isEmpty && updates.isEmpty,
        emptyText: emptyText,
        emptyIcon: Icons.build_outlined,
        // Only a diver with dives is asked to add gear here: on an empty
        // log the first-dive panel holds the one action on the page.
        emptyAction: !hasGear && homeLogHasDives(ref)
            ? HomePanelEmptyAction(
                label: l10n.dashboard_panel_addGear,
                onTap: () => context.push('/equipment/new'),
              )
            : null,
        builder: (b) {
          // Due and overdue clocks first, then firmware updates (issue
          // #5104), then the clocks with time to spare, within one cap.
          final due = [
            for (final bar in b)
              if (bar.status.severity != ServiceClockSeverity.ok) bar,
          ].take(max).toList();
          final firmwareRoom = max - due.length;
          final firmwareShown = updates.length < firmwareRoom
              ? updates.length
              : firmwareRoom;
          final healthy = [
            for (final bar in b)
              if (bar.status.severity == ServiceClockSeverity.ok) bar,
          ].take(firmwareRoom - firmwareShown);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final bar in due) _barRow(l10n, bar),
              if (updates.isNotEmpty)
                HomeFirmwareRows(updates: updates, limit: firmwareRoom),
              for (final bar in healthy) _barRow(l10n, bar),
            ],
          );
        },
      ),
    );
  }
}

// The label names the item and the service due; on a narrow panel it is
// cut from the end, so the service type goes first and the value, which
// says how urgent it is, stays whole (issue #5622).
Widget _barRow(AppLocalizations l10n, GearServiceBar bar) => HomeBarRow(
  label: bar.label,
  value: gearRemainingText(l10n, bar.status),
  fraction: bar.fraction,
  tone: switch (bar.status.severity) {
    ServiceClockSeverity.overdue => HomeBarTone.alert,
    ServiceClockSeverity.dueSoon => HomeBarTone.warn,
    _ => HomeBarTone.ok,
  },
);

/// What is left on a service clock, in the measure that runs out first:
/// days to the due date, else dives, else hours.
String gearRemainingText(AppLocalizations l10n, ServiceClockStatus s) {
  if (s.severity == ServiceClockSeverity.overdue) {
    return l10n.dashboard_panel_overdue;
  }
  final days = s.daysUntilDue;
  if (days != null) return l10n.dashboard_panel_daysLeft(days);
  final dives = s.divesRemaining;
  if (dives != null) return l10n.dashboard_panel_divesLeft(dives);
  final hours = s.hoursRemaining;
  if (hours != null) return l10n.dashboard_panel_hoursLeft(hours.round());
  return '';
}
