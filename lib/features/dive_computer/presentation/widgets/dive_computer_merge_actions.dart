import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_settings_sitting.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_computer_merge_rules.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_item_merge_sheet.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Points at another saved record that reports this computer's serial
/// number (#645). Shrinks to nothing while loading or when there is none,
/// so the page never reserves space for a banner it may not show.
class DiveComputerDuplicateBanner extends ConsumerWidget {
  const DiveComputerDuplicateBanner({
    super.key,
    required this.computer,
    this.operations,
  });

  final DiveComputer computer;

  /// On the computer's gear item page (issue #4527, phase 3):
  /// merging is a whole-record operation.
  final DiveComputerOperations? operations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duplicates =
        ref.watch(possibleDuplicateComputersProvider(computer.id)).value ??
        const <DiveComputer>[];
    if (duplicates.isEmpty) return const SizedBox.shrink();
    final canMerge = [
      computer,
      ...duplicates,
    ].any((c) => c.equipmentId != null);

    final colorScheme = Theme.of(context).colorScheme;
    // One duplicate is named; several are counted. Joining names into the
    // singular message reads as "A, B reports the same serial number".
    final message = duplicates.length == 1
        ? context.l10n.diveComputer_detail_duplicateBanner(
            duplicates.first.displayName,
          )
        : context.l10n.diveComputer_detail_duplicateBannerMultiple(
            duplicates.length,
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        key: const ValueKey('duplicate_banner'),
        color: colorScheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.copy_all, color: colorScheme.onTertiaryContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(color: colorScheme.onTertiaryContainer),
                    ),
                  ),
                ],
              ),
              // The merge keeps an item, so it needs one among the records.
              if (canMerge)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: RecordOperationButton(
                    reason: operations?.reason,
                    onPressed: () => runDiveComputerOperation(
                      operations,
                      () => mergeDuplicateComputers(
                        context,
                        ref,
                        computer,
                        duplicates,
                      ),
                      'merge from the duplicate banner',
                    ),
                    builder: (onPressed) => TextButton.icon(
                      key: const ValueKey('duplicate_banner_merge'),
                      onPressed: onPressed,
                      icon: const Icon(Icons.merge_type),
                      label: Text(
                        context.l10n.diveComputer_detail_duplicateBannerAction,
                      ),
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

/// Opens the merge sheet for the items behind [computer] and the records
/// that share its serial, [duplicates] (#645). When they all stand behind
/// one item, the same unit saved on two hosts, the sheet combines that
/// item's records. A record whose gear item was deleted joins as a record
/// with no item (#5840). Whether a merge was made.
Future<bool> mergeDuplicateComputers(
  BuildContext context,
  WidgetRef ref,
  DiveComputer computer,
  List<DiveComputer> duplicates,
) async {
  final ids = {computer.id, for (final d in duplicates) d.id};
  final all = await ref.read(computerItemsProvider.future);
  if (!context.mounted) return false;
  final items = [
    for (final entry in all)
      if (entry.computers.any((c) => ids.contains(c.id))) entry,
  ];
  final loose = [
    for (final c in [computer, ...duplicates])
      if (c.equipmentId == null) c,
  ];
  final registrations = items.fold<int>(0, (n, e) => n + e.computers.length);
  if (items.isEmpty) return false;
  if (items.length + loose.length < 2 && registrations < 2) return false;
  return mergeComputerItems(
    context,
    ref,
    items,
    loose: loose,
    currentItemId: computer.equipmentId,
    currentComputerId: computer.id,
  );
}

/// Lists the diver's Dive Computer items so record [computer], whose gear
/// item was deleted, can join one of them (#5840). Items whose records share
/// its serial are listed first. Whether a merge was made.
Future<bool> showLooseComputerMergePicker(
  BuildContext context,
  WidgetRef ref,
  DiveComputer computer,
) async {
  final all = await ref.read(computerItemsProvider.future);
  final activeDiverId = await ref.read(validatedCurrentDiverIdProvider.future);
  if (!context.mounted) return false;

  final registrations = [for (final e in all) ...e.computers];
  final sameSerial = {
    for (final duplicate in duplicateCandidatesFor(computer, registrations))
      ?duplicate.equipmentId,
  };
  final candidates = [
    for (final e in all)
      if (computerItemQualifies(
        item: e.item,
        hasRegistration: e.computers.isNotEmpty,
        activeDiverId: activeDiverId,
      ))
        e,
  ];
  final chosen = await showModalBottomSheet<ComputerItem>(
    context: context,
    builder: (sheetContext) => _MergePicker(
      others: [
        ...candidates.where((e) => sameSerial.contains(e.item.id)),
        ...candidates.where((e) => !sameSerial.contains(e.item.id)),
      ],
      sameSerial: sameSerial,
    ),
  );
  if (chosen == null || !context.mounted) return false;
  return mergeComputerItems(
    context,
    ref,
    [chosen],
    loose: [computer],
    currentComputerId: computer.id,
  );
}

/// Lists the diver's other Dive Computer items, those added by hand
/// included (issue #5840), so one can be merged with item [itemId]. Items
/// whose records share a serial with this one's are listed first. When this
/// item has two or more records, it heads the list itself, so records that
/// share no serial, and so raise no banner, can still be combined. Whether a
/// merge was made.
Future<bool> showComputerItemMergePicker(
  BuildContext context,
  WidgetRef ref,
  String itemId,
) async {
  final all = await ref.read(computerItemsProvider.future);
  final activeDiverId = await ref.read(validatedCurrentDiverIdProvider.future);
  if (!context.mounted) return false;
  final self = all.where((e) => e.item.id == itemId).firstOrNull;
  if (self == null) return false;

  final registrations = [for (final e in all) ...e.computers];
  final sameSerial = {
    for (final record in self.computers)
      for (final duplicate in duplicateCandidatesFor(record, registrations))
        ?duplicate.equipmentId,
  }..remove(itemId);
  final candidates = [
    for (final e in all)
      if (e.item.id != itemId &&
          computerItemQualifies(
            item: e.item,
            hasRegistration: e.computers.isNotEmpty,
            activeDiverId: activeDiverId,
          ))
        e,
  ];
  final others = [
    ...candidates.where((e) => sameSerial.contains(e.item.id)),
    ...candidates.where((e) => !sameSerial.contains(e.item.id)),
  ];

  final chosen = await showModalBottomSheet<ComputerItem>(
    context: context,
    builder: (sheetContext) => _MergePicker(
      self: self.computers.length >= 2 ? self : null,
      others: others,
      sameSerial: sameSerial,
    ),
  );
  if (chosen == null || !context.mounted) return false;
  return mergeComputerItems(context, ref, [
    self,
    if (!identical(chosen, self)) chosen,
  ], currentItemId: itemId);
}

/// Opens the item merge sheet for [items], with records that have no item
/// ([loose]), and reports the outcome. When the page's own item,
/// [currentItemId], was folded away, or the page's record
/// ([currentComputerId]) was one with no item, the page moves to the kept
/// item (issue #3676). Whether a merge was made.
///
/// The outcome is reported through the messenger, router and strings taken
/// before the sheet opens, not through [context]: the merge can delete the
/// item whose page holds [context], and that page then drops the widget
/// that started it while the merge is still running.
Future<bool> mergeComputerItems(
  BuildContext context,
  WidgetRef ref,
  List<ComputerItem> items, {
  List<DiveComputer> loose = const [],
  String? currentItemId,
  String? currentComputerId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.maybeOf(context);
  final l10n = context.l10n;
  final result = await DiveComputerItemMergeSheet.show(
    context,
    items,
    loose: loose,
  );
  if (result == null) return false;

  final kept = items.firstWhere((e) => e.item.id == result.keptItemId);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        result.foldedItemIds.isEmpty && loose.isEmpty
            ? l10n.diveComputer_merge_snackbar(
                result.mergedComputerIds.length,
                kept.item.name,
              )
            : l10n.diveComputer_merge_itemsSnackbar(
                result.foldedItemIds.length + loose.length,
                kept.item.name,
              ),
      ),
    ),
  );
  final pageItemFolded =
      currentItemId != null && result.foldedItemIds.contains(currentItemId);
  final pageRecordJoined = loose.any((c) => c.id == currentComputerId);
  if (pageItemFolded || pageRecordJoined) {
    router?.pushReplacement('/equipment/${result.keptItemId}');
  }
  return true;
}

class _MergePicker extends StatelessWidget {
  const _MergePicker({
    this.self,
    required this.others,
    required this.sameSerial,
  });

  /// The page's own item, when its records can be combined with each other.
  final ComputerItem? self;
  final List<ComputerItem> others;
  final Set<String> sameSerial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s16,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Text(
              l10n.diveComputer_detail_mergePickerTitle,
              style: theme.textTheme.titleLarge,
            ),
          ),
          if (others.isEmpty && self == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                Spacing.s8,
                Spacing.s16,
                Spacing.s24,
              ),
              child: Text(l10n.diveComputer_detail_mergePickerEmpty),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (self case final own?)
                    ListTile(
                      key: const ValueKey('merge_pick_records'),
                      leading: const Icon(Icons.copy_all),
                      title: Text(own.item.name),
                      subtitle: Text(
                        l10n.diveComputer_merge_recordCount(
                          own.computers.length,
                        ),
                      ),
                      onTap: () => Navigator.of(context).pop(own),
                    ),
                  for (final other in others)
                    ListTile(
                      key: ValueKey('merge_pick_${other.item.id}'),
                      leading: const Icon(Icons.watch),
                      title: Text(other.item.name),
                      subtitle: Text(_subtitle(l10n, other)),
                      trailing: sameSerial.contains(other.item.id)
                          ? Icon(
                              Icons.copy_all,
                              color: theme.colorScheme.tertiary,
                            )
                          : null,
                      onTap: () => Navigator.of(context).pop(other),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _subtitle(AppLocalizations l10n, ComputerItem other) {
    if (sameSerial.contains(other.item.id)) {
      return l10n.diveComputer_detail_mergePickerSameSerial;
    }
    if (other.computers.isEmpty) return l10n.diveComputer_merge_addedByHand;
    return other.computers.first.fullName;
  }
}
