import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';

/// The name of the profile [ownerId], or a stand-in while names load or
/// when the profile is gone; shared by the chip and the icon so both name an
/// owner alike.
String _ownerName(BuildContext context, WidgetRef ref, String? ownerId) {
  final names = ref.watch(diverNamesByIdProvider).value ?? const {};
  return (ownerId == null ? null : names[ownerId]) ??
      context.l10n.equipment_owner_unknown;
}

/// A small chip naming the profile that owns an item (issue #2046), shown
/// where the item belongs to someone other than the profile in context.
class EquipmentOwnerChip extends ConsumerWidget {
  final String? ownerId;

  const EquipmentOwnerChip({super.key, required this.ownerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final name = _ownerName(context, ref, ownerId);
    final theme = Theme.of(context);
    return Semantics(
      label: l10n.equipment_ownerChip_semanticLabel(name),
      excludeSemantics: true,
      child: Chip(
        key: ValueKey('equipment-owner-chip-$ownerId'),
        avatar: Icon(
          Icons.person_outline,
          size: 14,
          color: theme.colorScheme.onSecondaryContainer,
        ),
        label: Text(name),
        labelStyle: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
        ),
        backgroundColor: theme.colorScheme.secondaryContainer,
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
    );
  }
}

/// The compact form of [EquipmentOwnerChip] (issue #5542): a small person
/// icon for a compact card or a dense row, like the shared icon on a site.
/// The owner's name shows in a tooltip and is read out.
class EquipmentOwnerIcon extends ConsumerWidget {
  final String? ownerId;

  /// The icon's size: 16 on a compact card, 14 in a dense row, matching
  /// the row's other small icons.
  final double size;

  const EquipmentOwnerIcon({super.key, required this.ownerId, this.size = 16});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final name = _ownerName(context, ref, ownerId);
    return Semantics(
      label: l10n.equipment_ownerChip_semanticLabel(name),
      excludeSemantics: true,
      child: HoldToEditExclusion(
        child: Tooltip(
          message: name,
          child: Icon(
            Icons.person_outline,
            key: ValueKey('equipment-owner-icon-$ownerId'),
            size: size,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
