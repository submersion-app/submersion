import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_computer_merge_rules.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_computer/presentation/utils/connection_presentation.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Bottom sheet that merges Dive Computer Equipment items into the one the
/// diver keeps (issues #645, #5840).
///
/// Each item is a row, with the serial, dives and connections of the
/// registrations behind it, or "Added by hand" when it has none; any row can
/// be kept. A single item with several registrations (the same unit saved on
/// two hosts) is shown alone, and the merge combines its records. A record
/// whose gear item was deleted ([loose]) is listed below the items: it has no
/// item to keep, so it only joins the merge.
class DiveComputerItemMergeSheet extends ConsumerStatefulWidget {
  const DiveComputerItemMergeSheet({
    super.key,
    required this.items,
    this.loose = const [],
  });

  /// The items to merge: two or more, or one with two or more registrations,
  /// or one alongside [loose].
  final List<ComputerItem> items;

  /// Records with no Equipment item that join the merge.
  final List<DiveComputer> loose;

  /// Opens the sheet. Resolves to the merge result, or null when dismissed.
  static Future<DiveComputerItemMergeResult?> show(
    BuildContext context,
    List<ComputerItem> items, {
    List<DiveComputer> loose = const [],
  }) {
    return showModalBottomSheet<DiveComputerItemMergeResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DiveComputerItemMergeSheet(items: items, loose: loose),
    );
  }

  @override
  ConsumerState<DiveComputerItemMergeSheet> createState() =>
      _DiveComputerItemMergeSheetState();
}

class _DiveComputerItemMergeSheetState
    extends ConsumerState<DiveComputerItemMergeSheet> {
  late String _keepItemId;
  int? _affectedDives;
  bool _isMerging = false;

  /// Distinct dives of each item with two or more records: their own counts
  /// would count a dive both hold a source for twice.
  final _itemDives = <String, int>{};

  List<String> get _itemIds => [for (final c in widget.items) c.item.id];
  List<String> get _looseIds => [for (final c in widget.loose) c.id];

  @override
  void initState() {
    super.initState();
    _keepItemId = defaultKeptItemId([
      for (final c in widget.items) (itemId: c.item.id, computers: c.computers),
    ]);
    _reloadAffectedDives();
    for (final entry in widget.items) {
      if (entry.computers.length < 2) continue;
      logFailure(
        _loadItemDives(entry),
        _DiveComputerItemMergeSheetState,
        'count item dives',
      );
    }
  }

  Future<void> _loadItemDives(ComputerItem entry) async {
    final count = await ref.read(computerItemMergerProvider).countItemDives([
      for (final c in entry.computers) c.id,
    ]);
    if (mounted) setState(() => _itemDives[entry.item.id] = count);
  }

  void _reloadAffectedDives() {
    _affectedDives = null;
    logFailure(
      _loadAffectedDives(_keepItemId),
      _DiveComputerItemMergeSheetState,
      'count affected dives',
    );
  }

  Future<void> _loadAffectedDives(String keepItemId) async {
    final count = await ref
        .read(computerItemMergerProvider)
        .countAffectedDives(
          itemIds: _itemIds,
          keepItemId: keepItemId,
          looseComputerIds: _looseIds,
        );
    // The kept item may have changed while the count was in flight.
    if (mounted && keepItemId == _keepItemId) {
      setState(() => _affectedDives = count);
    }
  }

  Future<void> _performMerge() async {
    setState(() => _isMerging = true);
    try {
      final result = await ref
          .read(computerItemMergerProvider)
          .merge(
            itemIds: _itemIds,
            keepItemId: _keepItemId,
            looseComputerIds: _looseIds,
          );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isMerging = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.diveComputer_merge_failed('$e'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final registrations = [
      for (final c in widget.items) ...c.computers,
      ...widget.loose,
    ];
    final conflict = serialNumbersConflict(registrations);
    // Which way each record came in (issue #3106), so the diver can tell a
    // Bluetooth record from a file import before choosing the one to keep.
    final connections =
        ref.watch(allDiveComputerConnectionsProvider).valueOrNull ??
        const <String, List<DiveComputerConnection>>{};
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s16 + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.diveComputer_merge_title,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: Spacing.s8),
            Text(
              widget.items.length == 1 && widget.loose.isEmpty
                  ? l10n.diveComputer_merge_recordsIntro(registrations.length)
                  : l10n.diveComputer_merge_itemsIntro(
                      widget.items.length + widget.loose.length,
                    ),
              style: secondary,
            ),
            if (conflict) ...[
              const SizedBox(height: Spacing.s12),
              const _SerialMismatchWarning(
                key: ValueKey('merge_serial_warning'),
              ),
            ],
            const SizedBox(height: Spacing.s16),
            Text(
              l10n.diveComputer_merge_keepItemLabel,
              style: theme.textTheme.titleSmall,
            ),
            RadioGroup<String>(
              groupValue: _keepItemId,
              onChanged: (value) {
                if (value == null || value == _keepItemId) return;
                setState(() {
                  _keepItemId = value;
                  _reloadAffectedDives();
                });
              },
              child: Column(
                children: [
                  for (final entry in widget.items)
                    RadioListTile<String>(
                      key: ValueKey('merge_keep_${entry.item.id}'),
                      value: entry.item.id,
                      title: Text(entry.item.name),
                      subtitle: Text(_subtitleFor(context, entry, connections)),
                      secondary: entry.computers.any((c) => c.isFavorite)
                          ? Icon(Icons.star, color: theme.colorScheme.primary)
                          : null,
                    ),
                ],
              ),
            ),
            for (final record in widget.loose)
              ListTile(
                key: ValueKey('merge_loose_${record.id}'),
                leading: const Icon(Icons.link_off),
                title: Text(record.displayName),
                subtitle: Text(_looseSubtitle(context, record, connections)),
              ),
            const SizedBox(height: Spacing.s8),
            if (_affectedDives != null)
              Text(
                l10n.diveComputer_merge_itemAffectedDives(_affectedDives!),
                key: const ValueKey('merge_affected_dives'),
                style: secondary,
              ),
            const SizedBox(height: Spacing.s16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _isMerging
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_cancel),
                ),
                const SizedBox(width: Spacing.s8),
                FilledButton(
                  key: const ValueKey('merge_confirm'),
                  onPressed: _isMerging ? null : _performMerge,
                  child: _isMerging
                      ? const SizedBox.square(
                          dimension: Spacing.s16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.diveComputer_merge_action),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The row's subtitle: for a registered item, its newest registration's
  /// identity, the dives of all its registrations and how they came in; for
  /// an item added by hand, only that.
  String _subtitleFor(
    BuildContext context,
    ComputerItem entry,
    Map<String, List<DiveComputerConnection>> connections,
  ) {
    final l10n = context.l10n;
    final computers = entry.computers;
    if (computers.isEmpty) return l10n.diveComputer_merge_addedByHand;

    final newest = computers.first;
    final serial = newest.serialNumber?.trim();
    // One record's own count; several records' distinct count once loaded.
    final dives = computers.length == 1
        ? newest.diveCount
        : _itemDives[entry.item.id];
    final labels = [
      for (final c in computers)
        for (final connection in connections[c.id] ?? const [])
          connectionLabel(l10n, connection),
    ];
    return [
      if (newest.fullName != entry.item.name) newest.fullName,
      serial != null && serial.isNotEmpty
          ? l10n.diveComputer_merge_serialLabel(serial)
          : l10n.diveComputer_merge_noSerial,
      if (dives != null) l10n.diveComputer_list_diveCount(dives),
      if (computers.length > 1)
        l10n.diveComputer_merge_recordCount(computers.length),
      if (labels.isNotEmpty) labels.join(', '),
    ].join(' · ');
  }

  /// A record with no item: that, then its identity, dives and connections.
  String _looseSubtitle(
    BuildContext context,
    DiveComputer record,
    Map<String, List<DiveComputerConnection>> connections,
  ) {
    final l10n = context.l10n;
    final serial = record.serialNumber?.trim();
    return [
      l10n.diveComputer_merge_noItem,
      serial != null && serial.isNotEmpty
          ? l10n.diveComputer_merge_serialLabel(serial)
          : l10n.diveComputer_merge_noSerial,
      l10n.diveComputer_list_diveCount(record.diveCount),
      for (final connection in connections[record.id] ?? const [])
        connectionLabel(l10n, connection),
    ].join(' · ');
  }
}

class _SerialMismatchWarning extends StatelessWidget {
  const _SerialMismatchWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Spacing.s12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: Spacing.s12),
          Expanded(
            child: Text(
              context.l10n.diveComputer_merge_serialMismatchWarning,
              style: TextStyle(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
