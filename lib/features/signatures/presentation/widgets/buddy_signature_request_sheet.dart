import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_pad.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_list_display.dart';

/// Bottom sheet for requesting a buddy's signature
///
/// Shows a message to hand device to buddy, then displays signature canvas
class BuddySignatureRequestSheet extends StatefulWidget {
  final BuddyWithRole buddyWithRole;

  /// Receives the strokes together with the size of the canvas they were
  /// drawn on. The strokes are in canvas-local coordinates, so rendering
  /// them at any other size crops the signature.
  final void Function(List<List<Offset>> strokes, Size canvasSize)? onSave;

  const BuddySignatureRequestSheet({
    super.key,
    required this.buddyWithRole,
    this.onSave,
  });

  @override
  State<BuddySignatureRequestSheet> createState() =>
      _BuddySignatureRequestSheetState();
}

class _BuddySignatureRequestSheetState
    extends State<BuddySignatureRequestSheet> {
  bool _showingCapture = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final buddy = widget.buddyWithRole.buddy;

    return SignatureSheetShell(
      children: [
        if (!_showingCapture) ...[
          // Handoff message
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(Icons.swap_horiz, size: 48, color: colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  context.l10n.signatures_handoff_title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  buddy.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.buddyWithRole.roles.joinedLocalizedNames(context.l10n),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () {
                    setState(() {
                      _showingCapture = true;
                    });
                  },
                  icon: const Icon(Icons.edit),
                  label: Text(context.l10n.signatures_action_readyToSign),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.l10n.common_action_cancel),
                ),
              ],
            ),
          ),
        ] else
          SignHereStep(signerName: buddy.name, onSave: widget.onSave),
      ],
    );
  }
}

/// Shows the buddy signature request sheet
Future<void> showBuddySignatureRequestSheet({
  required BuildContext context,
  required BuddyWithRole buddyWithRole,
  required void Function(List<List<Offset>> strokes, Size canvasSize) onSave,
}) {
  return showSignatureSheet(
    context: context,
    builder: (context) => BuddySignatureRequestSheet(
      buddyWithRole: buddyWithRole,
      onSave: onSave,
    ),
  );
}
