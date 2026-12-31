import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/divers/presentation/dive_owner_display.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/widgets/dive_owner_avatar.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signature_card.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signature_request_sheet.dart';
import 'package:submersion/features/signatures/presentation/widgets/self_signature_sheet.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_delete_dialog.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_display_widget.dart';
import 'package:submersion/features/signatures/presentation/widgets/signer_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// The people on a dive and whether each has signed it: the diver first
/// (issue #6303), then the buddies.
///
/// It draws nothing for a dive without buddies that the diver has not
/// signed, unless [showUnsignedDiver] asks for the diver's row, nor when one
/// of its reads fails.
class BuddySignaturesSection extends ConsumerWidget {
  final String diveId;

  /// The dive's buddies and their signatures as a sitting on the dive has
  /// them (issue #4527); null for each reads the stored ones.
  final List<BuddyWithRole>? buddies;
  final List<Signature>? signatures;

  /// Takes a signature just drawn: the open card's sitting holds it until
  /// Save (issue #4527). The signature sheet waits for it. Null asks no
  /// buddy to sign, as on a locked dive.
  final FutureOr<void> Function(
    BuddyWithRole bwr,
    List<List<Offset>> strokes,
    Size size,
  )?
  onCaptured;

  /// The dive's `diverId`: whose row comes first. Null is the active diver.
  final String? diveOwnerId;

  /// The diver's own signatures as a sitting has them, newest first; null
  /// reads the stored ones.
  final List<Signature>? selfSignatures;

  /// Whether a dive without buddies that the diver has not signed shows the
  /// card all the same, as the open card and a training dive do.
  final bool showUnsignedDiver;

  /// Takes the diver's signature just drawn, as [onCaptured] takes a
  /// buddy's. Null offers no Sign.
  final FutureOr<void> Function(
    String signerName,
    List<List<Offset>> strokes,
    Size size,
  )?
  onSelfCaptured;

  /// Deletes the diver's signature, once they confirmed it. Null offers no
  /// delete.
  final VoidCallback? onSelfDeleted;

  const BuddySignaturesSection({
    super.key,
    required this.diveId,
    this.buddies,
    this.signatures,
    this.onCaptured,
    this.diveOwnerId,
    this.selfSignatures,
    this.showUnsignedDiver = false,
    this.onSelfCaptured,
    this.onSelfDeleted,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heldBuddies = buddies;
    final heldSignatures = signatures;
    final buddiesAsync = heldBuddies != null
        ? AsyncValue.data(heldBuddies)
        : ref.watch(buddiesForDiveProvider(diveId));
    final signaturesAsync = heldSignatures != null
        ? AsyncValue.data(heldSignatures)
        : ref.watch(buddySignaturesForDiveProvider(diveId));

    final heldSelf = selfSignatures;
    final selfAsync = heldSelf != null
        ? AsyncValue.data(heldSelf)
        : ref.watch(selfSignaturesForDiveProvider(diveId));

    if (buddiesAsync.hasError ||
        signaturesAsync.hasError ||
        selfAsync.hasError) {
      return const SizedBox.shrink();
    }
    // `value` holds the last answer through a reload, so the card does not
    // give way to its placeholder and back.
    final buddyList = buddiesAsync.value;
    final buddySignatures = signaturesAsync.value;
    final ownSignatures = selfAsync.value;
    if (buddyList == null || buddySignatures == null || ownSignatures == null) {
      return _buildLoadingSection(context);
    }
    if (buddyList.isEmpty && ownSignatures.isEmpty && !showUnsignedDiver) {
      return const SizedBox.shrink();
    }
    return _buildSection(
      context,
      ref,
      buddyList,
      buddySignatures,
      ownSignatures.firstOrNull,
    );
  }

  Widget _buildSection(
    BuildContext context,
    WidgetRef ref,
    List<BuddyWithRole> buddies,
    List<Signature> signatures,
    Signature? selfSignature,
  ) {
    // Create a map of buddyId -> signature for quick lookup
    final signatureMap = <String, Signature>{};
    for (final sig in signatures) {
      if (sig.signerId != null) {
        signatureMap[sig.signerId!] = sig;
      }
    }

    final signedCount =
        buddies.where((bwr) => signatureMap.containsKey(bwr.buddy.id)).length +
        (selfSignature == null ? 0 : 1);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(
              context,
              signedCount: signedCount,
              total: buddies.length + 1,
            ),
            const Divider(),
            _buildDiverRow(context, ref, selfSignature),
            ...buddies.map((bwr) {
              final sig = signatureMap[bwr.buddy.id];
              return BuddySignatureCard(
                buddyWithRole: bwr,
                signature: sig,
                requestShown: onCaptured != null,
                onRequestSignature: () => _requestSignature(context, bwr),
                onViewSignature: sig != null
                    ? () => _viewSignature(context, sig)
                    : null,
              );
            }),
          ],
        ),
      ),
    );
  }

  /// The diver's own row: named as the dive's owner is on the rest of the
  /// page, whoever's profile is active.
  Widget _buildDiverRow(
    BuildContext context,
    WidgetRef ref,
    Signature? signature,
  ) {
    final owner = ref.watch(diveOwnerProvider(diveOwnerId));
    final pending = isDiveOwnerPending(owner);
    final name = diveOwnerLabel(owner.value, context.l10n);
    // Another profile's dive opens from the Buddies card, and its diver is
    // not the one reading.
    final ownerId = diveOwnerId;
    final isActiveDiver =
        ownerId == null ||
        pending ||
        ref.watch(currentDiverProvider.select((d) => d.value?.id == ownerId));
    final onDeleted = onSelfDeleted;
    return SignerCard(
      name: DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.titleSmall,
        child: DiveOwnerName(diver: owner.value, pending: pending),
      ),
      semanticName: name,
      subtitle: isActiveDiver
          ? context.l10n.signatures_selfCard_you
          : context.l10n.pdf_signerDiver,
      signature: signature,
      actionLabel: context.l10n.signatures_action_sign,
      actionShown: onSelfCaptured != null,
      // The name is stored with the signature, so it has to be known first.
      onAction: pending ? null : () => _signOwnDive(context, name),
      onView: signature == null
          ? null
          : () => _viewSignature(context, signature),
      onDelete: signature == null || onDeleted == null
          ? null
          : () => confirmDeleteSignature(
              context,
              signerName: signature.signerName,
              onDelete: onDeleted,
            ),
    );
  }

  /// The card's title row, drawn while its reads load too: while the dive
  /// is unlocked it carries the pencil that opens the Signatures card, the
  /// only way to ask a buddy to sign (issue #5061), and a slow read must not
  /// take it away.
  Widget _header(
    BuildContext context, {
    required int signedCount,
    required int total,
  }) {
    return RecordCardHeader(
      leading: ExcludeSemantics(
        child: Icon(
          Icons.draw_outlined,
          size: 20,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      title: context.l10n.signatures_title,
      trailing: signedCount > 0
          ? Semantics(
              label: context.l10n.signatures_signedCountSemantics(
                signedCount,
                total,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$signedCount/$total',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildLoadingSection(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(context, signedCount: 0, total: 0),
            const Divider(),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
        ),
      ),
    );
  }

  void _signOwnDive(BuildContext context, String signerName) {
    final captured = onSelfCaptured;
    if (captured == null) return;
    showSelfSignatureSheet(
      context: context,
      signerName: signerName,
      onSave: (strokes, canvasSize) =>
          captured(signerName, strokes, canvasSize),
    );
  }

  void _requestSignature(BuildContext context, BuddyWithRole bwr) {
    final captured = onCaptured;
    if (captured == null) return;
    showBuddySignatureRequestSheet(
      context: context,
      buddyWithRole: bwr,
      onSave: (strokes, canvasSize) => captured(bwr, strokes, canvasSize),
    );
  }

  void _viewSignature(BuildContext context, Signature signature) {
    showDialog(
      context: context,
      builder: (context) => SignatureFullViewDialog(signature: signature),
    );
  }
}
