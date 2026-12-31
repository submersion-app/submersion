import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_ink_image.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One person's row in the Signatures card: whether they signed, who they
/// are, and their signature or the button that asks for it. The diver's own
/// row and each buddy's are drawn by it, so they cannot drift apart.
class SignerCard extends ConsumerWidget {
  const SignerCard({
    super.key,
    required this.name,
    required this.semanticName,
    required this.subtitle,
    required this.actionLabel,
    this.signature,
    this.onAction,
    this.actionShown = true,
    this.onView,
    this.onDelete,
  });

  final Widget name;

  /// [name] as a screen reader says it, in the row's own label.
  final String semanticName;

  /// Beneath the name: a buddy's roles, or "You" or "Diver".
  final String subtitle;

  final Signature? signature;

  /// The button of an unsigned row.
  final String actionLabel;
  final VoidCallback? onAction;

  /// Whether the button is offered. Hidden, it keeps its room, so the card
  /// does not change height when its dive is unlocked (issue #4527).
  final bool actionShown;

  final VoidCallback? onView;

  /// Offers a delete button on a signed row; null offers none.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final units = ref.watch(unitFormatterProvider);
    final signature = this.signature;
    final hasSigned = signature != null;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: Spacing.s4),
      child: Semantics(
        button: hasSigned,
        label: hasSigned
            ? context.l10n.signatures_buddyCard_signedSemantics(semanticName)
            : context.l10n.signatures_buddyCard_notSignedSemantics(
                semanticName,
              ),
        child: InkWell(
          onTap: hasSigned ? onView : null,
          borderRadius: BorderRadius.circular(Radii.r12),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s12),
            child: Row(
              children: [
                // Status indicator
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: hasSigned
                        ? colorScheme.primaryContainer
                        : colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    hasSigned ? Icons.check : Icons.edit_outlined,
                    color: hasSigned
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                    size: 20,
                  ),
                ),
                const SizedBox(width: Spacing.s12),

                // Who signs
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      name,
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (signature != null) ...[
                        const SizedBox(height: Spacing.s4),
                        Text(
                          context.l10n.signatures_signedDate(
                            units.formatDate(signature.signedAt),
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.primary),
                        ),
                      ],
                    ],
                  ),
                ),

                // Signature preview, or the button that asks for one
                if (signature != null) ...[
                  _buildSignaturePreview(context, signature),
                  if (onDelete != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: context.l10n.signatures_action_deleteSignature,
                      onPressed: onDelete,
                    ),
                ] else
                  Visibility(
                    visible: actionShown,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: FilledButton.tonal(
                      onPressed: actionShown ? onAction : null,
                      child: Text(actionLabel),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSignaturePreview(BuildContext context, Signature sig) {
    return Container(
      width: 60,
      height: 30,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.r4),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_previewInnerRadius),
        child: sig.hasImage
            ? SignatureInkImage(bytes: sig.imageData!)
            : const Icon(Icons.image_not_supported, size: 16),
      ),
    );
  }

  /// The preview's corner less its 1px border, so the image follows it.
  static const double _previewInnerRadius = 3;
}
