import 'package:flutter/material.dart';

import 'package:submersion/features/equipment/presentation/editing/gear_item_list_pending.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_service_sitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/excel/maintenance_excel_export_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/settings/presentation/providers/export_providers.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/maintenance_history_filter.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/service_category_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_record_dialog.dart';
import 'package:submersion/features/firmware/data/firmware_update_recorder.dart';
import 'package:submersion/features/firmware/domain/firmware_status.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/export_destination_sheet.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';

part 'service_history_filter_dropdown.dart';

/// Service History Section Widget
///
/// In the page's sitting ([editing]) records added, edited and deleted are
/// held until Save, a delete asking nothing (issue #4527, phase 3). A closed
/// card shows what a sitting holds ([shown]) and, while the page is unlocked,
/// offers Add too, so logging a service needs no card opened (issue #5381);
/// editing and deleting stay in the open card.
class ServiceHistorySection extends ConsumerStatefulWidget {
  final String equipmentId;

  /// The sitting records are held in: the Service history card's editor.
  final EditSession<EquipmentItem>? editing;

  /// The sitting whose records a closed card shows.
  final EditSession<EquipmentItem>? shown;

  const ServiceHistorySection({
    super.key,
    required this.equipmentId,
    this.editing,
    this.shown,
  });

  @override
  ConsumerState<ServiceHistorySection> createState() =>
      _ServiceHistorySectionState();
}

class _ServiceHistorySectionState extends ConsumerState<ServiceHistorySection> {
  /// Local rather than a provider: the filter is a view of this page and does
  /// not need to outlive it, matching EquipmentListContent's filter dropdown.
  MaintenanceHistoryFilter _filter = const MaintenanceHistoryFilter();

  /// How many of the filtered rows to render before collapsing behind a
  /// "Show more" button. Local, not persisted: reopening the page always
  /// starts collapsed again.
  static const _collapsedRowCount = 5;
  bool _showAllRecords = false;

  String get equipmentId => widget.equipmentId;

  /// Whether a row may be edited or deleted: only in the open card, and only
  /// once the sitting has read its records: an action before then would have
  /// no list to go into.
  bool get _canAct => switch (widget.editing) {
    final editing? => gearItemServiceRecordsList.current(editing) != null,
    null => false,
  };

  /// The sitting Add holds a new record in: the open card's, or the unlocked
  /// page's while the card is closed.
  EditSession<EquipmentItem>? get _addTo => widget.editing ?? widget.shown;

  @override
  Widget build(BuildContext context) {
    final sitting = widget.editing ?? widget.shown;
    if (sitting == null) return _build(context, null);
    return ListenableBuilder(
      listenable: gearItemServiceRecordsList.changes(sitting),
      builder: (context, _) => _build(context, sitting),
    );
  }

  Widget _build(BuildContext context, EditSession<EquipmentItem>? sitting) {
    final stored = ref.watch(serviceRecordNotifierProvider(equipmentId));
    final held = sitting == null
        ? null
        : gearItemServiceRecordsList.current(sitting);
    final recordsAsync = held == null
        ? stored
        : AsyncValue<List<ServiceRecord>>.data(
            [...held]..sort((a, b) => b.serviceDate.compareTo(a.serviceDate)),
          );
    // Indexed once here rather than per row. While the kinds are still
    // loading the map is empty and rows fall back to the service type, which
    // is the right transient state: the history is already useful without the
    // task names, so blocking it behind a spinner would be worse.
    // Every kind, so a shared item's record on its owner's custom kind keeps
    // its name (issue #2046).
    final kindsById = {
      ...?ref.watch(allServiceKindsByIdProvider).value,
      for (final kind
          in ref.watch(serviceKindsProvider).valueOrNull ??
              const <ServiceKind>[])
        kind.id: kind,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Expanded + ellipsis so a long translation of the title
                // ("Serviceverlauf") cannot overflow the header on a narrow
                // phone. The Add button keeps its natural width and wins the
                // space it needs.
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        Icons.history,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          context.l10n.equipment_service_historyTitle,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                RecordCardPencil(
                  cardTitle: context.l10n.equipment_service_historyTitle,
                ),
                if (canHoldServiceRecord(_addTo))
                  FilledButton.tonalIcon(
                    onPressed: () => _showAddServiceDialog(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(context.l10n.equipment_service_addButton),
                  ),
                PopupMenuButton<String>(
                  key: const Key('service-history-overflow'),
                  onSelected: (value) {
                    if (value == 'export') {
                      _exportHistory(context, recordsAsync.valueOrNull ?? []);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'export',
                      child: Text(
                        context.l10n.equipment_service_exportMenuItem,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(),
            if (widget.editing case final session?)
              ?gearItemListPending(gearItemServiceRecordsList, session),
            recordsAsync.when(
              data: (records) {
                if (records.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.build_outlined,
                            size: 48,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.l10n.equipment_service_emptyState,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final visible = records.where(_filter.matches).toList();
                // Summed from the already-filtered rows so the total matches
                // what is actually listed below it (#1236), one row per
                // currency: a history priced in more than one currency has no
                // single total.
                final totals = sumByCurrency<ServiceRecord>(
                  visible,
                  amountOf: (r) => r.cost,
                  currencyOf: (r) => r.currency,
                  fallbackCode: ref.watch(defaultCurrencyProvider),
                ).where((e) => e.value > 0).toList();

                return Column(
                  children: [
                    if (_showFilterBar(records, kindsById))
                      _buildFilterBar(context, records, kindsById),
                    if (totals.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        // One label column for every currency's total.
                        child: DetailRowGroup(
                          child: Column(
                            children: [
                              for (final entry in totals)
                                DetailRow.text(
                                  label: context.l10n
                                      .equipment_service_totalCostLabel(
                                        entry.key,
                                      ),
                                  labelStyle: Theme.of(
                                    context,
                                  ).textTheme.bodyMedium,
                                  value: formatAmountOnly(
                                    entry.value,
                                    entry.key,
                                  ),
                                  valueStyle: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                  padding: EdgeInsets.zero,
                                ),
                            ],
                          ),
                        ),
                      ),
                    // Service records list. "Nothing logged yet" and "your
                    // filter hides everything" are different situations and
                    // call for different actions, so they stay distinct.
                    if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            context.l10n.equipment_service_filterNoMatches,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      )
                    else ...[
                      // Newest first already, so a collapsed view keeps the
                      // most recent entries -- the ones a diver actually
                      // opens this section to check.
                      ...(_showAllRecords
                              ? visible
                              : visible.take(_collapsedRowCount))
                          .map(
                            (record) => _ServiceRecordTile(
                              record: record,
                              previousFirmware: previousFirmwareOf(
                                record,
                                records,
                              ),
                              kindsById: kindsById,
                              onTap: !_canAct
                                  ? null
                                  : () =>
                                        _showEditServiceDialog(context, record),
                              onDelete: !_canAct
                                  ? null
                                  : () => _removeRecord(record),
                            ),
                          ),
                      if (visible.length > _collapsedRowCount)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => setState(
                              () => _showAllRecords = !_showAllRecords,
                            ),
                            child: Text(
                              _showAllRecords
                                  ? context.l10n.equipment_service_showFewer
                                  : context.l10n.equipment_service_showMore(
                                      visible.length - _collapsedRowCount,
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, _) => Center(
                child: Text(
                  context.l10n.equipment_detail_errorMessage('$error'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Exports the rows currently on screen, so a filtered view exports what
  /// the diver is actually looking at rather than the whole history.
  Future<void> _exportHistory(
    BuildContext context,
    List<ServiceRecord> records,
  ) async {
    final destination = await showExportDestinationSheet(
      context,
      title: context.l10n.equipment_service_exportMenuItem,
    );
    if (destination == null || !context.mounted) return;

    // Awaited rather than read as a snapshot: this section does not watch
    // either provider, so a plain read returns AsyncLoading and the workbook
    // would carry a blank equipment name and task column.
    final item = await ref.read(equipmentItemProvider(equipmentId).future);
    final kindsById = await ref.read(allServiceKindsByIdProvider.future);
    final dateFormat = ref.read(settingsProvider).dateFormat;

    final rows = <MaintenanceLogRow>[
      for (final record in records.where(_filter.matches))
        (
          equipmentName: item?.name ?? '',
          equipmentType: item?.type.displayName ?? '',
          serviceTypeName: kindsById[record.serviceKindId]?.name ?? '',
          serviceCategory: record.serviceCategory,
          record: record,
        ),
    ];

    // Through the injectable facade rather than a bare constructor, so this
    // path is overridable in tests like every other export surface.
    final service = ref.read(exportServiceProvider);
    // No progress dialog around the save path: the native save panel must not
    // open while a modal route is up.
    if (destination == ExportDestination.share) {
      await service.exportMaintenanceLog(rows: rows, dateFormat: dateFormat);
    } else {
      await service.saveMaintenanceLogToFile(
        rows: rows,
        dateFormat: dateFormat,
      );
    }
  }

  /// Options come from the records themselves, so a diver never sees a task
  /// they have never logged and every option yields at least one row.
  /// The leading null is the "All" entry.
  /// Sorted by the NAME shown, not the id: custom kind ids are uuids, so
  /// sorting by id puts the dropdown in an order that looks random to the
  /// diver even though the labels are task names.
  List<String?> _taskOptions(
    List<ServiceRecord> records,
    Map<String, ServiceKind> kindsById,
  ) {
    final ids = <String?>{for (final r in records) r.serviceKindId};
    final tagged = ids.whereType<String>().toList()
      ..sort((a, b) {
        final an = kindsById[a]?.name ?? a;
        final bn = kindsById[b]?.name ?? b;
        return compareTextForSort(an, bn);
      });
    return [
      null,
      ...tagged,
      if (ids.contains(null)) MaintenanceHistoryFilter.untaggedSentinel,
    ];
  }

  List<ServiceCategory?> _typeOptions(List<ServiceRecord> records) {
    final types = {for (final r in records) r.serviceCategory}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return [null, ...types];
  }

  List<int?> _yearOptions(List<ServiceRecord> records) {
    final years = {for (final r in records) r.serviceDate.year}.toList()
      ..sort((a, b) => b.compareTo(a));
    return [null, ...years];
  }

  /// Three controls above a short list is noise. The bar appears only once
  /// some dimension actually has a choice to make (more than "All" plus one).
  bool _showFilterBar(
    List<ServiceRecord> records,
    Map<String, ServiceKind> kindsById,
  ) =>
      _taskOptions(records, kindsById).length > 2 ||
      _typeOptions(records).length > 2 ||
      _yearOptions(records).length > 2;

  Widget _buildFilterBar(
    BuildContext context,
    List<ServiceRecord> records,
    Map<String, ServiceKind> kindsById,
  ) {
    final l10n = context.l10n;
    final visibleCount = records.where(_filter.matches).length;

    String taskLabel(String? id) {
      if (id == null) return l10n.equipment_service_filterTaskAll;
      if (id == MaintenanceHistoryFilter.untaggedSentinel) {
        return l10n.equipment_service_filterUntagged;
      }
      return kindsById[id]?.name ?? id;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap rather than Row: three dropdowns fit one line on a tablet
          // and stack on a phone instead of overflowing.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FilterDropdown<String?>(
                value: _filter.serviceKindId,
                options: _taskOptions(records, kindsById),
                labelOf: taskLabel,
                onChanged: (value) => setState(
                  () => _filter = _filter.copyWith(
                    serviceKindId: value,
                    serviceCategory: _filter.serviceCategory,
                    year: _filter.year,
                  ),
                ),
              ),
              _FilterDropdown<ServiceCategory?>(
                value: _filter.serviceCategory,
                options: _typeOptions(records),
                labelOf: (type) => type == null
                    ? l10n.equipment_service_filterTypeAll
                    : type.label(l10n),
                onChanged: (value) => setState(
                  () => _filter = _filter.copyWith(
                    serviceKindId: _filter.serviceKindId,
                    serviceCategory: value,
                    year: _filter.year,
                  ),
                ),
              ),
              _FilterDropdown<int?>(
                value: _filter.year,
                options: _yearOptions(records),
                labelOf: (year) => year == null
                    ? l10n.equipment_service_filterYearAll
                    : '$year',
                onChanged: (value) => setState(
                  () => _filter = _filter.copyWith(
                    serviceKindId: _filter.serviceKindId,
                    serviceCategory: _filter.serviceCategory,
                    year: value,
                  ),
                ),
              ),
            ],
          ),
          if (_filter.isActive)
            Row(
              children: [
                Text(
                  l10n.equipment_service_filterMatchCount(
                    visibleCount,
                    records.length,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => setState(
                    () => _filter = const MaintenanceHistoryFilter(),
                  ),
                  icon: const Icon(Icons.close, size: 16),
                  label: Text(l10n.equipment_service_filterClear),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _showAddServiceDialog(BuildContext context) {
    final sitting = _addTo;
    if (sitting == null) return;
    showDialog(
      context: context,
      builder: (context) => ServiceRecordDialog(
        equipmentId: equipmentId,
        onSave: (record) async => holdServiceRecord(sitting, record),
      ),
    );
  }

  void _showEditServiceDialog(BuildContext context, ServiceRecord record) {
    final editing = widget.editing;
    if (editing == null) return;
    showDialog(
      context: context,
      builder: (context) => ServiceRecordDialog(
        equipmentId: equipmentId,
        existingRecord: record,
        onSave: (updatedRecord) async =>
            holdServiceRecord(editing, updatedRecord),
      ),
    );
  }

  /// Takes [record] out of the sitting, asking nothing: Cancel brings it
  /// back.
  void _removeRecord(ServiceRecord record) {
    if (widget.editing case final editing?) {
      removeHeldServiceRecord(editing, record.id);
    }
  }
}

/// Service Record Tile Widget
class _ServiceRecordTile extends ConsumerWidget {
  final ServiceRecord record;

  /// Resolves [ServiceRecord.serviceKindId] to the maintenance task's name.
  /// Built once by the section rather than per row.
  final Map<String, ServiceKind> kindsById;

  /// Null while the page may not act (it is locked).
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  /// The version installed by the firmware update before this one, which
  /// tells an update from a step back (issue #5104).
  final String? previousFirmware;

  const _ServiceRecordTile({
    required this.record,
    this.previousFirmware,
    required this.kindsById,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    final theme = Theme.of(context);

    // The task answers "which of my jobs was done"; the type answers "what
    // category of work". Issue #829 asks for both, and the task is the one
    // that identifies the row, so it takes the title.
    final kindName = kindsById[record.serviceKindId]?.name;
    // A time of day only when the diver gave one (issue #5851).
    final minutes = record.serviceTimeMinutes;
    final when = minutes == null
        ? units.formatDate(record.serviceDate)
        : '${units.formatDate(record.serviceDate)} '
              '${l10n.formatter_connector_at} '
              '${units.formatMinutesOfDay(minutes)}';
    final typeLabel = record.serviceCategory.label(l10n);
    // A firmware update names the version it installed (issue #5104).
    final status = ref.watch(firmwareStatusProvider(record.equipmentId));
    final firmwareTitle =
        record.serviceCategory == ServiceCategory.firmwareUpdate &&
            record.firmwareVersion != null
        ? firmwareHistoryLabel(
            l10n,
            record,
            model: status is FirmwareListedStatus ? status.model : null,
            previous: previousFirmware,
          )
        : null;

    final providerAndCost = [
      if (record.provider != null && record.provider!.isNotEmpty)
        record.provider!,
      if (record.cost != null) formatMoney(record.cost!, record.currency),
    ].join(' · ');

    return ListTile(
      contentPadding: EdgeInsets.zero,
      isThreeLine: true,
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Icon(
          _getServiceCategoryIcon(record.serviceCategory),
          color: theme.colorScheme.onPrimaryContainer,
          size: 20,
        ),
      ),
      // maxLines + ellipsis is a backstop: if a future change puts a
      // text-bearing widget back into trailing, the title ellipsizes instead
      // of rendering one glyph per line (issue #935).
      title: Text(
        kindName ?? firmwareTitle ?? typeLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            kindName == null ? when : '$typeLabel · $when',
            style: theme.textTheme.bodySmall,
          ),
          if (providerAndCost.isNotEmpty)
            Text(providerAndCost, style: theme.textTheme.bodySmall),
          if (record.nextServiceDue != null)
            Text(
              l10n.equipment_service_nextDueLabel(
                units.formatDate(record.nextServiceDue!),
              ),
              style: theme.textTheme.bodySmall,
            ),
          if (record.notes.isNotEmpty)
            Text(
              record.notes,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
      // Only fixed-width widgets belong in trailing. _RenderListTile lays
      // trailing out against the full tile width and gives the title whatever
      // is left, clamped at zero, so a Text here starves the title (#935).
      // The cost lives in the subtitle column for that reason.
      trailing: onTap == null
          ? null
          : PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') {
                  onTap?.call();
                } else if (value == 'delete') {
                  onDelete?.call();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(l10n.equipment_service_editMenuItem),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    l10n.equipment_service_deleteMenuItem,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
      onTap: onTap,
    );
  }

  IconData _getServiceCategoryIcon(ServiceCategory type) {
    switch (type) {
      case ServiceCategory.annual:
        return Icons.event_repeat;
      case ServiceCategory.repair:
        return Icons.build;
      case ServiceCategory.inspection:
        return Icons.search;
      case ServiceCategory.overhaul:
        return Icons.settings_suggest;
      case ServiceCategory.replacement:
        return Icons.swap_horiz;
      case ServiceCategory.cleaning:
        return Icons.cleaning_services;
      case ServiceCategory.calibration:
        return Icons.tune;
      case ServiceCategory.firmwareUpdate:
        return Icons.system_update_alt;
      case ServiceCategory.warranty:
        return Icons.verified_user;
      case ServiceCategory.recall:
        return Icons.warning;
      case ServiceCategory.other:
        return Icons.handyman;
    }
  }
}

/// The version the firmware update before [record] installed, from
/// [records] newest first; null for any other record or the first update.
String? previousFirmwareOf(ServiceRecord record, List<ServiceRecord> records) {
  if (record.serviceCategory != ServiceCategory.firmwareUpdate) return null;
  ServiceRecord? before;
  for (final r in records) {
    if (r.id == record.id ||
        r.serviceCategory != ServiceCategory.firmwareUpdate ||
        r.firmwareVersion == null ||
        _firmwareOrder(r, record) >= 0) {
      continue;
    }
    if (before == null || _firmwareOrder(r, before) > 0) before = r;
  }
  return before?.firmwareVersion;
}

/// The order firmware updates happened in, whatever order [records] lists
/// them in: by service day, then by when each was logged, as the repository
/// picks the item's version (`_followFirmware`); the id settles the rest.
int _firmwareOrder(ServiceRecord a, ServiceRecord b) {
  final byDay = a.serviceDate.compareTo(b.serviceDate);
  if (byDay != 0) return byDay;
  final byLogged = a.createdAt.compareTo(b.createdAt);
  if (byLogged != 0) return byLogged;
  return a.id.compareTo(b.id);
}
