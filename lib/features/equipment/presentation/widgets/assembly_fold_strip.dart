import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// The strip along the bottom of an assembly's card in the Equipment list
/// (issue #5869): it counts the parts and folds them in and out of the card.
///
/// Folded, it also names the parts, so the diver can read what the rig
/// holds without opening it; the card's own badge already names a part that
/// needs service. Open, the part rows below it name themselves.
///
/// The whole strip is the tap target, at least [kMinInteractiveDimension]
/// tall, and reads to a screen reader as one button with its fold state.
class AssemblyFoldStrip extends StatelessWidget {
  const AssemblyFoldStrip({
    super.key,
    required this.partNames,
    required this.isExpanded,
    required this.onToggle,
    this.compact = false,
  });

  /// The assembly's direct parts, in the order the open card lists them.
  final List<String> partNames;
  final bool isExpanded;
  final VoidCallback? onToggle;

  /// On a compact card: lines the count up with the compact card's padding.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final names = isExpanded || partNames.isEmpty
        ? null
        : partNames.join(l10n.equipment_list_partNamesSeparator);
    final inset = compact
        ? kRecordCardCompactPadding
        : kRecordCardDetailedPadding;

    return MergeSemantics(
      child: Tooltip(
        message: isExpanded
            ? l10n.equipment_list_hideParts
            : l10n.equipment_list_showParts,
        child: Semantics(
          button: true,
          expanded: isExpanded,
          child: Ink(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: scheme.outlineVariant, width: 0.5),
              ),
            ),
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Padding(
                  padding: EdgeInsetsDirectional.symmetric(
                    horizontal: inset,
                    vertical: Spacing.s8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        l10n.equipment_list_partCount(partNames.length),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: Spacing.s8),
                      Expanded(
                        child: names == null
                            ? const SizedBox.shrink()
                            : Text(
                                names,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                      ),
                      const SizedBox(width: Spacing.s8),
                      Icon(
                        isExpanded ? Icons.expand_less : Icons.expand_more,
                        size: RecordListChevron.compactSize,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
