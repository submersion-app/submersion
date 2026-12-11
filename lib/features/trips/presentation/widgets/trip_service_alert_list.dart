import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/service_severity_colors.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The number of pieces of gear behind [alerts]. The provider yields one
/// entry per blocking CLOCK; the label counts ITEMS, so this collapses to
/// distinct equipment ids (hydro + VIP on one cylinder is still one item to
/// bring to the shop).
int tripServiceAlertItemCount(List<DueClock> alerts) =>
    alerts.map((a) => a.item.id).toSet().length;

/// Whether any blocking clock is already overdue rather than merely coming
/// due before the trip ends.
bool tripServiceAlertsAnyOverdue(List<DueClock> alerts) =>
    alerts.any((a) => a.status.severity == ServiceClockSeverity.overdue);

/// The pre-trip gear nag's detail: one row per blocking clock, naming the
/// item and when it falls due. Tapping a row opens the item.
///
/// Inside a sheet that already names its one item (#2882), pass
/// [showItemName] false: each row then reads only its clock.
class TripServiceAlertList extends ConsumerWidget {
  final List<DueClock> alerts;
  final bool showItemName;

  const TripServiceAlertList({
    super.key,
    required this.alerts,
    this.showItemName = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    // Same-named gear gets an identifier (issue #5622); until the names
    // load, the plain name.
    final names = showItemName
        ? ref.watch(gearDisplayNamesProvider).value
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final alert in alerts)
          _row(
            context,
            alert,
            gearDisplayName(alert.item, names),
            tripServiceAlertSubtitle(context, units, alert.status),
          ),
      ],
    );
  }

  // No Semantics wrapper: a tappable ListTile is already one button node
  // that reads its title and subtitle, and a wrapper adds a second,
  // actionless node announcing the same row.
  Widget _row(
    BuildContext context,
    DueClock alert,
    String itemName,
    String clockLine,
  ) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.circle,
        size: 12,
        color: serviceSeverityDotColor(context, alert.status.severity),
      ),
      title: Text(showItemName ? itemName : clockLine),
      subtitle: showItemName ? Text(clockLine) : null,
      onTap: () => context.push('/equipment/${alert.item.id}'),
    );
  }
}

/// The one line under a gear row or alert row that says when a clock falls
/// due: the shared overdue sentence, or "due before {date}" for a clock
/// still ahead. Composed here and nowhere else (the wording guard).
String tripServiceAlertSubtitle(
  BuildContext context,
  UnitFormatter units,
  ServiceClockStatus status,
) {
  // Key off severity, not now-vs-dueDate: a clock overdue on dives/hours can
  // still have a future (or null) date trigger, and must read as "overdue".
  // Non-overdue alerts only reach the list with a concrete future dueDate
  // (see tripServiceAlertsProvider), so "due before {date}" is always safe.
  final dueDate = status.dueDate;
  if (status.severity == ServiceClockSeverity.overdue || dueDate == null) {
    return context.l10n.equipment_service_overdue(status.kind.name);
  }
  return context.l10n.trips_serviceAlert_dueBefore(
    status.kind.name,
    units.formatDate(dueDate),
  );
}
