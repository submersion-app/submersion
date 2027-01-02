import 'package:flutter/material.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';
import 'package:submersion/features/dive_log/domain/entities/view_field_config.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// The compact dive card's third and fourth stat (issue #6240): each a field
/// or none, with a line saying they only show where there is room.
class CompactOptionalStatsSection extends StatelessWidget {
  final CardViewConfig config;

  /// Called with the slot and its new field, or null to empty it.
  final void Function(String slotId, DiveField? field) onChanged;

  const CompactOptionalStatsSection({
    super.key,
    required this.config,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (slotId, label) in [
          (CardViewConfig.stat3SlotId, l10n.columnConfig_slot_stat3),
          (CardViewConfig.stat4SlotId, l10n.columnConfig_slot_stat4),
        ])
          ViewOnlyLock(
            child: ListTile(
              title: LabelWithControl(
                label: Text(label),
                control: DropdownButton<DiveField?>(
                  key: ValueKey('compact-optional-$slotId'),
                  value: config.fieldOf(slotId),
                  underline: const SizedBox(),
                  onChanged: (field) => onChanged(slotId, field),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.columnConfig_slot_empty),
                    ),
                    // A field already in the slot stays listed: a dropdown
                    // fails on a value it does not offer.
                    for (final field in DiveField.values)
                      if (!DiveField.neverFilledFields.contains(field) ||
                          field == config.fieldOf(slotId))
                        DropdownMenuItem(
                          value: field,
                          child: Text(field.localizedDisplayName(l10n)),
                        ),
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s8,
          ),
          child: Text(
            l10n.columnConfig_optionalStats_description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
