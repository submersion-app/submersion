import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';

/// A dive centre group's header in the buddy picker (issue #5814): the
/// group's name with a shop icon and its count; a tap folds or opens it.
class BuddyPickerSectionHeader extends StatelessWidget {
  const BuddyPickerSectionHeader({
    super.key,
    required this.group,
    required this.count,
    required this.folded,
    required this.onToggle,
  });

  final BuddyGroup group;
  final int count;
  final bool folded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CollapsibleGroupHeader(
      label: group.name,
      countLabel: context.l10n.buddies_list_count(count),
      isExpanded: !folded,
      isHeading: true,
      onTap: onToggle,
      leading: Icon(Icons.storefront_outlined, color: scheme.primary),
    );
  }
}
