import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_settings_sitting.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_controls.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_merge_actions.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Dive computer section of a Dive Computer item's Equipment page
/// (issue #3676). A registered item shows every control for its device,
/// acting on the most recently downloaded registration behind it; an item
/// added by hand offers to connect, which binds the discovered device to
/// this item.
///
/// It brings its own gap, [padding], so while it loads, or when it fails, it
/// takes no room at all instead of leaving a doubled gap on the page (issue
/// #4622). The gap sits on top, as every card of the page has it since the
/// diver arranges them (issue #4975).
class DiveComputerSection extends ConsumerWidget {
  const DiveComputerSection({
    super.key,
    required this.equipmentId,
    this.editing,
    this.padding = const EdgeInsets.only(top: Spacing.s24),
  });

  final String equipmentId;

  /// The gear item's sitting, where this is its open Dive computer card's
  /// editor (issue #4527, phase 3).
  final EditSession<EquipmentItem>? editing;

  /// The gap the section brings once it has something to show. None in the
  /// open card, whose frame keeps the read card's gap above it.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final computers = ref.watch(computersForEquipmentProvider(equipmentId));
    return computers.when(
      data: (list) => Padding(
        padding: padding,
        child: list.isEmpty
            ? _ConnectCard(equipmentId: equipmentId)
            : DiveComputerControls(computerId: list.first.id, editing: editing),
      ),
      loading: () => const SizedBox.shrink(),
      error: (error, stack) => const SizedBox.shrink(),
    );
  }
}

class _ConnectCard extends ConsumerWidget {
  const _ConnectCard({required this.equipmentId});

  final String equipmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Merge is a whole-record operation, gated like the registered page's.
    final operations = itemPageOperations(
      context,
      record: 'gear item $equipmentId',
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.diveComputer_title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              l10n.diveComputer_section_notConnected,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push(
                Uri(
                  path: '/dive-computers/discover',
                  queryParameters: {'equipment': equipmentId},
                ).toString(),
              ),
              icon: const Icon(Icons.bluetooth_searching),
              label: Text(l10n.diveComputer_section_connect),
            ),
            // An item added by hand is usually a downloaded computer's
            // duplicate (issue #5840).
            if (ref.watch(computerItemMergeableProvider(equipmentId)).value ??
                false) ...[
              const SizedBox(height: Spacing.s8),
              RecordOperationButton(
                reason: operations?.reason,
                onPressed: () => runDiveComputerOperation(
                  operations,
                  () => showComputerItemMergePicker(context, ref, equipmentId),
                  'open merge picker',
                ),
                builder: (onPressed) => OutlinedButton.icon(
                  key: const ValueKey('connect_card_merge'),
                  onPressed: onPressed,
                  icon: const Icon(Icons.merge_type),
                  label: Text(l10n.diveComputer_detail_mergeMenu),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
