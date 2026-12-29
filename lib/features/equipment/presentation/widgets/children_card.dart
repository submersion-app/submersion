import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/child_installed_text.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/features/equipment/presentation/utils/service_severity_colors.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

export 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart'
    show childHostTypes;

/// The cells and batteries installed in a parent: slot, age since
/// install, worst service clock, and a one-tap replace that retires the
/// child and creates its successor in the same slot (condition phase 4a).
/// Renders nothing for a type that cannot host children.
class ChildrenCard extends ConsumerWidget {
  final EquipmentItem equipment;

  const ChildrenCard({super.key, required this.equipment});

  static const _log = LoggerService('ChildrenCard');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!childHostTypes.contains(equipment.type)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final childrenAsync = ref.watch(childEquipmentProvider(equipment.id));
    // The rollup, not the own-clocks map, for the same reason the
    // Components card uses it (#2260).
    final worst = ref.watch(equipmentRollupClockProvider).value ?? const {};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.memory, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.equipmentCondition_children_title,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                // A retired or sold host cannot take a new part: the editor
                // only accepts a fitted parent and would save it loose.
                if (equipment.isFitted && offersLogbookChanges)
                  TextButton.icon(
                    // Already fitted to this host: without the parent the new
                    // part saved loose, and the diver had to pick it again.
                    onPressed: () =>
                        context.push('/equipment/new?parent=${equipment.id}'),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.equipmentCondition_children_add),
                  ),
              ],
            ),
            const Divider(),
            childrenAsync.when(
              loading: () => const SizedBox(height: 32),
              error: (_, _) => Padding(
                padding: const EdgeInsets.all(8),
                child: Text(l10n.common_error_tryAgain),
              ),
              data: (children) {
                if (children.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.equipmentCondition_children_empty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final child in children)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(equipmentItemIcon(child)),
                        title: Text(_title(l10n, child)),
                        subtitle: Text(_installedLine(l10n, units, child)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 10,
                              color: serviceSeverityDotColor(
                                context,
                                worst[child.id]?.status.severity,
                              ),
                            ),
                            PopupMenuButton<_ChildAction>(
                              key: ValueKey('child-menu-${child.id}'),
                              onSelected: (action) =>
                                  _onAction(context, ref, child, action),
                              itemBuilder: (context) {
                                // Replace is a whole-record operation (issue
                                // #4527, phase 3): it retires this part and
                                // makes a new one.
                                final reason = recordOperationReason(
                                  l10n,
                                  recordOperationBlockOf(
                                    RecordEditScope.maybeOf<EquipmentItem>(
                                      context,
                                    ),
                                  ),
                                );
                                return logbookMenuEntries([
                                  PopupMenuItem(
                                    value: _ChildAction.open,
                                    child: Text(
                                      l10n.equipmentCondition_children_open,
                                    ),
                                  ),
                                  if (reason != null)
                                    recordOperationCaption<_ChildAction>(
                                      context,
                                      reason,
                                    ),
                                  PopupMenuItem(
                                    value: _ChildAction.replace,
                                    enabled: reason == null,
                                    child: Text(
                                      l10n.equipmentCondition_children_replace,
                                    ),
                                  ),
                                ]);
                              },
                            ),
                          ],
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

  String _title(AppLocalizations l10n, EquipmentItem child) {
    final slot = child.cellSlot;
    if (slot == null) return child.name;
    return '${l10n.equipmentCondition_children_slot(slot)} · ${child.name}';
  }

  /// "Installed {date}, {age}", or the type name for a part with no date
  /// to count from.
  String _installedLine(
    AppLocalizations l10n,
    UnitFormatter units,
    EquipmentItem child,
  ) => childInstalledText(l10n, units, child) ?? child.type.localizedName(l10n);

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem child,
    _ChildAction action,
  ) async {
    switch (action) {
      case _ChildAction.open:
        context.push('/equipment/${child.id}');
      case _ChildAction.replace:
        final controller = RecordEditScope.maybeOf<EquipmentItem>(context);
        if (controller == null) {
          await _replace(context, ref, child);
        } else {
          await recordOperationRunnerOf(
            controller,
            record: 'equipment ${equipment.id}',
          )(() => _replace(context, ref, child));
        }
    }
  }

  /// Asks, then replaces [child]; whether it was replaced.
  Future<bool> _replace(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem child,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.equipmentCondition_children_replaceTitle(child.name)),
        content: Text(
          l10n.equipmentCondition_children_replaceBody(
            child.name,
            child.type.localizedName(l10n),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.equipmentCondition_children_replaceCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.equipmentCondition_children_replaceConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return false;
    try {
      await ref.read(equipmentRepositoryProvider).replaceChild(child);
    } catch (e, st) {
      _log.error('Replace child failed', error: e, stackTrace: st);
      // The old part is still fitted; say the replacement did not happen.
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.common_error_tryAgain)));
      }
      return false;
    }
    // The diver may have left the page while the replacement saved; a
    // disposed state can no longer use ref. Both providers re-read on the
    // next visit anyway.
    if (!context.mounted) return true;
    // The child list watches the equipment stream; the findings marker
    // reads the children, so a fresh child means a fresh review.
    ref.invalidate(childEquipmentProvider(equipment.id));
    ref.invalidate(equipmentConditionProvider(equipment.id));
    if (!context.mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.equipmentCondition_children_replaced(child.name)),
      ),
    );
    return true;
  }
}

enum _ChildAction { open, replace }
