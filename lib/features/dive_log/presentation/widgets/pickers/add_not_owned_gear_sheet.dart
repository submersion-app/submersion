import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/borrowed_from_field.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_field.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Records gear the diver rented, borrowed or tried (issue #3326) as an item
/// marked Not owned, and returns it, or null when dismissed.
///
/// [diverId] is whose dive it goes on; null means the active diver. The item
/// is saved at once, a record of its own like a set saved from a dive: it
/// stays, and is offered next time, even if the dive's edits are cancelled.
Future<EquipmentItem?> showAddNotOwnedGearSheet(
  BuildContext context, {
  required String? diverId,
  EquipmentType? initialType,
}) => showModalBottomSheet<EquipmentItem>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) =>
      _AddNotOwnedGearSheet(diverId: diverId, initialType: initialType),
);

class _AddNotOwnedGearSheet extends ConsumerStatefulWidget {
  final String? diverId;
  final EquipmentType? initialType;

  const _AddNotOwnedGearSheet({
    required this.diverId,
    required this.initialType,
  });

  @override
  ConsumerState<_AddNotOwnedGearSheet> createState() =>
      _AddNotOwnedGearSheetState();
}

class _AddNotOwnedGearSheetState extends ConsumerState<_AddNotOwnedGearSheet> {
  static final _log = LoggerService.forClass(_AddNotOwnedGearSheet);

  final _name = TextEditingController();
  final _notes = TextEditingController();
  late EquipmentType? _type = widget.initialType;
  String _from = '';

  /// Set by the first Add, so an untouched sheet shows no errors.
  bool _checked = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    // The button is only drawn disabled a frame later.
    if (_saving) return;
    final type = _type;
    final name = _name.text.trim();
    if (type == null || name.isEmpty) {
      setState(() => _checked = true);
      return;
    }
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final diverId =
          widget.diverId ??
          await ref.read(validatedCurrentDiverIdProvider.future);
      final from = _from.trim();
      // The repository rather than the gear list's notifier, which would
      // give the item to the active diver whoever's dive this is. And in one
      // transaction, so a save that fails halfway leaves no item behind for
      // the next try to double.
      final item = await ref
          .read(equipmentRepositoryProvider)
          .createEquipmentWithTags(
            EquipmentItem(
              id: '',
              diverId: diverId,
              name: name,
              type: type,
              status: EquipmentStatus.notOwned,
              isActive: false,
              notes: _notes.text.trim(),
              attributes: [
                if (from.isNotEmpty)
                  EquipmentAttribute.curated(
                    equipmentId: '',
                    key: EquipmentAttrKeys.borrowedFrom,
                    valueText: from,
                  ),
              ],
            ),
            const [],
          );
      if (mounted) Navigator.of(context).pop(item);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to add gear not owned',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final errorColor = theme.colorScheme.error;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.equipment_notOwned_addTitle,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: Spacing.s16),
          EquipmentTypeField(
            key: const ValueKey('not-owned-type'),
            label: l10n.equipment_edit_typeLabel,
            icon: Icons.category,
            value: _type,
            errorText: _checked && _type == null
                ? l10n.equipment_notOwned_typeValidation
                : null,
            onChanged: (type) => setState(() => _type = type),
          ),
          const SizedBox(height: Spacing.s16),
          TextField(
            key: const ValueKey('not-owned-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.equipment_edit_nameLabel,
              prefixIcon: const Icon(Icons.label),
              errorText: _checked && _name.text.trim().isEmpty
                  ? l10n.equipment_edit_nameValidation
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Spacing.s16),
          BorrowedFromField(
            value: _from,
            onChanged: (from) => setState(() => _from = from),
          ),
          const SizedBox(height: Spacing.s16),
          TextField(
            key: const ValueKey('not-owned-notes'),
            controller: _notes,
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l10n.equipment_edit_notesLabel,
              prefixIcon: const Icon(Icons.notes),
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: Spacing.s16),
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: errorColor),
                  const SizedBox(width: Spacing.s8),
                  Expanded(
                    child: Text(
                      l10n.equipment_notOwned_addFailed,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: errorColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Spacing.s16),
          FilledButton(
            key: const ValueKey('not-owned-add'),
            onPressed: _saving ? null : _add,
            child: Text(l10n.equipment_notOwned_addToDive),
          ),
        ],
      ),
    );
  }
}
