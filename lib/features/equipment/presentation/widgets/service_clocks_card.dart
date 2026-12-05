import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_clocks_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_service_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/service_clock_snapshot_provider.dart';
import 'package:submersion/features/equipment/presentation/utils/service_severity_colors.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_record_dialog.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_trigger_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The clocks a card draws and their verdicts, read together. [evaluated]
/// is false for clocks there was no usage to evaluate over.
typedef _ClockRows = ({
  List<ServiceSchedule> schedules,
  List<ServiceClockStatus> statuses,
  bool evaluated,
});

/// The clocks and service records a sitting holds in place of the stored
/// ones; null where it holds no change.
typedef _HeldClocks = ({
  List<ServiceSchedule>? clocks,
  List<ServiceRecord>? records,
});

/// The Service clocks card on the equipment detail page: one row per
/// schedule with severity dot and binding trigger text. The clocks are
/// edited in the open card's editor (issue #4527, phase 3).
///
/// A closed card shows the clocks and service records a sitting ([shown])
/// holds, evaluated over the item's usage (issue #5042). While the page is
/// unlocked each row also offers Log, which holds a service of that clock's
/// kind in the sitting, so logging needs no card opened (issue #5381).
class ServiceClocksCard extends ConsumerWidget {
  final String equipmentId;

  /// The item's own reminder days, shown as a row when set: they are edited
  /// on this card, so they are shown on it.
  final ({bool? enabled, List<int>? days})? customReminder;

  /// The sitting whose clocks a closed card shows.
  final EditSession<EquipmentItem>? shown;

  const ServiceClocksCard({
    super.key,
    required this.equipmentId,
    this.customReminder,
    this.shown,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sitting = shown;
    if (sitting == null || sitting.isDisposed) {
      return _build(context, ref, null);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        gearItemClocksList.changes(sitting),
        gearItemServiceRecordsList.changes(sitting),
      ]),
      builder: (context, _) => _build(context, ref, _heldIn(sitting)),
    );
  }

  List<String> _triggerLines(
    BuildContext context,
    UnitFormatter units,
    ServiceClockStatus status,
  ) => formatServiceTriggerLines(
    context,
    units: units,
    now: status.now,
    dueDate: status.dueDate,
    usageByUnit: status.usageByUnit,
  );

  /// What [sitting] holds, or null when it holds no clock or record change.
  static _HeldClocks? _heldIn(EditSession<EquipmentItem> sitting) {
    final clocks = gearItemClocksList.isChanged(sitting)
        ? gearItemClocksList.current(sitting)
        : null;
    final records = gearItemServiceRecordsList.isChanged(sitting)
        ? gearItemServiceRecordsList.current(sitting)
        : null;
    if (clocks == null && records == null) return null;
    return (clocks: clocks, records: records);
  }

  /// [subtitle] with [log] under it: below the row's dates rather than
  /// beside its name, which a trailing button squeezed on a narrow phone.
  static Widget? _withLog(Widget? subtitle, Widget? log) => log == null
      ? subtitle
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [?subtitle, log],
        );

  /// Log for [schedule]'s row, while [shown] may take a service record; it
  /// goes under the row's dates.
  Widget? _logButton(
    BuildContext context,
    WidgetRef ref,
    ServiceSchedule schedule,
  ) {
    final sitting = shown;
    if (sitting == null || !canHoldServiceRecord(sitting)) return null;
    final l10n = context.l10n;
    return Tooltip(
      message: l10n.equipment_serviceClocks_logService,
      child: TextButton.icon(
        key: ValueKey('service-clock-log-${schedule.id}'),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
        ),
        onPressed: () => showLogServiceDialog(
          context,
          ref,
          equipmentId: equipmentId,
          serviceKindId: schedule.serviceKindId,
          onHold: (record) => holdServiceRecord(sitting, record),
        ),
        icon: const Icon(Icons.build_outlined, size: 18),
        label: Text(l10n.equipment_serviceClocks_logButton),
      ),
    );
  }

  Widget _build(BuildContext context, WidgetRef ref, _HeldClocks? held) {
    final snapshotAsync = ref.watch(serviceClockSnapshotProvider(equipmentId));
    final snapshot = snapshotAsync.value;
    final kindsAsync = ref.watch(serviceKindsProvider);
    final allKindsAsync = ref.watch(allServiceKindsByIdProvider);
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    final customReminder = this.customReminder;
    // The rows and their verdicts come from one read, so a schedule list
    // read after a write is never drawn beside verdicts from before it.
    final heldClocks = held?.clocks;
    // A read that failed is said, as before, unless the sitting holds clocks
    // to draw instead.
    final failed =
        held == null && snapshotAsync.hasError && !snapshotAsync.isLoading;
    final AsyncValue<_ClockRows> rowsAsync;
    if (snapshot != null && !failed) {
      rowsAsync = AsyncData((
        schedules: heldClocks ?? snapshot.schedules,
        statuses: snapshot.statusesFor(
          schedules: heldClocks,
          records: held?.records,
        ),
        evaluated: true,
      ));
    } else if (heldClocks != null) {
      // An item not yet created has no usage to evaluate its clocks over.
      rowsAsync = AsyncData((
        schedules: heldClocks,
        statuses: const [],
        evaluated: false,
      ));
    } else {
      rowsAsync = snapshotAsync.whenData(
        (_) => (schedules: const [], statuses: const [], evaluated: true),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.av_timer,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.equipment_serviceClocks_title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                RecordCardPencil(cardTitle: l10n.equipment_serviceClocks_title),
              ],
            ),
            const Divider(),
            if (customReminder case final reminder?)
              if (gearCustomReminderText(context, reminder) case final text?)
                Padding(
                  key: const ValueKey('service-clocks-reminders'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
            rowsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) =>
                  Padding(padding: const EdgeInsets.all(8), child: Text('$e')),
              data: (rows) {
                final schedules = rows.schedules;
                final statuses = rows.statuses;
                final paused = schedules.where((s) => !s.enabled).toList();
                // Every kind, so a shared item's schedule on its owner's
                // custom kind keeps its name (issue #2046).
                final kindsById = {
                  ...?allKindsAsync.value,
                  for (final k in kindsAsync.value ?? []) k.id: k,
                };
                // Enabled schedules the engine emitted no status for have no
                // effective interval (no override, no kind default). They are
                // invisible otherwise; surface them so the user can configure.
                final evaluatedIds = {for (final s in statuses) s.schedule.id};
                final unconfigured = schedules
                    .where((s) => s.enabled && !evaluatedIds.contains(s.id))
                    .toList();
                if (statuses.isEmpty &&
                    paused.isEmpty &&
                    unconfigured.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.equipment_serviceClocks_empty,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final status in statuses)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.circle,
                          size: 14,
                          color: serviceSeverityDotColor(
                            context,
                            status.severity,
                          ),
                        ),
                        title: Text(status.kind.name),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Due date and each usage count get their own
                            // line: joined into one line they read as a
                            // single crowded sentence (issue #3267).
                            for (final line in _triggerLines(
                              context,
                              units,
                              status,
                            ))
                              Text(line),
                            // A baseline date, a service record, the
                            // purchase date or the date the item was added
                            // can each start a clock; say which date did.
                            Text(
                              l10n.equipment_serviceClocks_countingSince(
                                units.formatDate(status.anchor),
                              ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            // An hours clock accrues from logged dive
                            // duration, which approximates but is not
                            // identical to rebreather loop time. Say so
                            // rather than leaving a diver to infer it from a
                            // scrubber budget.
                            if (status.usageByUnit.keys.any(
                              (u) => u.isFractional,
                            ))
                              Text(
                                l10n.equipment_serviceClocks_hoursSource,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ?_logButton(context, ref, status.schedule),
                          ],
                        ),
                      ),
                    for (final schedule in unconfigured)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.circle_outlined,
                          size: 14,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        title: Text(
                          kindsById[schedule.serviceKindId]?.name ??
                              schedule.serviceKindId,
                        ),
                        subtitle: _withLog(
                          rows.evaluated
                              ? Text(l10n.equipment_serviceClocks_unconfigured)
                              : null,
                          _logButton(context, ref, schedule),
                        ),
                      ),
                    for (final schedule in paused)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.pause_circle_outline,
                          size: 18,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        title: Text(
                          (kindsById[schedule.serviceKindId]?.name ??
                              schedule.serviceKindId),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                        subtitle: _withLog(
                          Text(l10n.equipment_serviceClocks_paused),
                          _logButton(context, ref, schedule),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
