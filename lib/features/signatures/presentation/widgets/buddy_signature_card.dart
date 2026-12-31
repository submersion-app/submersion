import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_list_display.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/widgets/signer_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Card displaying a buddy's signature status
class BuddySignatureCard extends StatelessWidget {
  final BuddyWithRole buddyWithRole;
  final Signature? signature;
  final VoidCallback? onRequestSignature;
  final VoidCallback? onViewSignature;

  /// Whether Request is offered; see [SignerCard.actionShown].
  final bool requestShown;

  const BuddySignatureCard({
    super.key,
    required this.buddyWithRole,
    this.signature,
    this.onRequestSignature,
    this.onViewSignature,
    this.requestShown = true,
  });

  @override
  Widget build(BuildContext context) {
    final buddy = buddyWithRole.buddy;
    return SignerCard(
      // With its suffix, so the diver sees which buddy signs (issue #5795);
      // the stored signer name stays bare.
      name: BuddyName.of(
        buddy,
        maxLines: null,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      semanticName: buddy.labelWithSuffix,
      subtitle: buddyWithRole.roles.joinedLocalizedNames(context.l10n),
      signature: signature,
      actionLabel: context.l10n.signatures_action_request,
      actionShown: requestShown,
      onAction: onRequestSignature,
      onView: onViewSignature,
    );
  }
}
