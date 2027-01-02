import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_detail_section_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_sections_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The end of a gear item's page that hides sections (issue #4185): it says
/// so, so nothing hidden reads as lost, and offers to show them for this
/// visit or to change the choice.
///
/// It gives no number: several sections draw nothing when they have nothing
/// to say, and a count would promise cards that do not appear.
class HiddenEquipmentSectionsLine extends ConsumerWidget {
  const HiddenEquipmentSectionsLine({super.key, required this.equipment});

  final EquipmentItem equipment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s24),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Spacing.s8,
          children: [
            Text(
              l10n.equipment_hiddenSections_message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            TextButton(
              key: const ValueKey('equipment-hidden-sections-show'),
              onPressed: () =>
                  ref
                          .read(
                            hiddenEquipmentSectionsShownProvider(
                              equipment.id,
                            ).notifier,
                          )
                          .state =
                      true,
              child: Text(l10n.equipment_hiddenSections_show),
            ),
            if (offersLogbookChanges)
              TextButton(
                key: const ValueKey('equipment-hidden-sections-customize'),
                onPressed: () =>
                    showEquipmentTypeSections(context, equipment.type),
                child: Text(l10n.equipment_hiddenSections_customize),
              ),
          ],
        ),
      ),
    );
  }
}
