import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_ink_image.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_list_display.dart';

/// Card displaying a buddy's signature status
class BuddySignatureCard extends ConsumerWidget {
  final BuddyWithRole buddyWithRole;
  final Signature? signature;
  final VoidCallback? onRequestSignature;
  final VoidCallback? onViewSignature;

  /// Whether Request is offered. Hidden, it keeps its room, so the card
  /// does not change height when its dive is unlocked (issue #4527).
  final bool requestShown;

  const BuddySignatureCard({
    super.key,
    required this.buddyWithRole,
    this.signature,
    this.onRequestSignature,
    this.onViewSignature,
    this.requestShown = true,
  });

  bool get hasSigned => signature != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final buddy = buddyWithRole.buddy;
    final units = ref.watch(unitFormatterProvider);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        button: hasSigned,
        label: hasSigned
            ? context.l10n.signatures_buddyCard_signedSemantics(
                buddy.labelWithSuffix,
              )
            : context.l10n.signatures_buddyCard_notSignedSemantics(
                buddy.labelWithSuffix,
              ),
        child: InkWell(
          onTap: hasSigned ? onViewSignature : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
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
                const SizedBox(width: 12),

                // Buddy info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // With its suffix, so the diver sees which buddy signs
                      // (issue #5795); the stored signer name stays bare.
                      BuddyName.of(
                        buddy,
                        maxLines: null,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        buddyWithRole.roles.joinedLocalizedNames(context.l10n),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (hasSigned && signature != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          context.l10n.signatures_signedDate(
                            units.formatDate(signature!.signedAt),
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.primary),
                        ),
                      ],
                    ],
                  ),
                ),

                // Signature preview or request button
                if (hasSigned && signature != null)
                  _buildSignaturePreview(context, signature!)
                else
                  Visibility(
                    visible: requestShown,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: FilledButton.tonal(
                      onPressed: requestShown ? onRequestSignature : null,
                      child: Text(context.l10n.signatures_action_request),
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
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: sig.hasImage
            ? SignatureInkImage(bytes: sig.imageData!)
            : const Icon(Icons.image_not_supported, size: 16),
      ),
    );
  }
}
