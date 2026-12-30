import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_course_rows.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signatures_section.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_capture_widget.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_display_widget.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/fill_last_column.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_buddies_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_signatures_sitting.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// The Signatures content: the diver's and their buddies' signatures, plus
/// the optional course-instructor signature card. The same content in the
/// normal section flow and beside Buddies.
///
/// Beside Buddies the row hands it the taller card's height (issue #4583).
/// A single card is returned bare so that it grows to fill that height; two
/// share it through a [FillLastColumn], the lower card taking the extra.
///
/// Without [editing] it reads only (issue #4527), locked and in a closed
/// card alike, showing the sitting's buddies and signatures once the sitting
/// changed them. [editing] is the open card's sitting: its captures and
/// deletes go there, held until Save.
class DiveSignaturesSection extends ConsumerWidget {
  const DiveSignaturesSection({super.key, required this.dive, this.editing});

  final Dive dive;
  final EditSession<Dive>? editing;

  /// What [session] holds of [list]: in the open card ([open]) always,
  /// elsewhere once the sitting has changed it. Null reads the stored rows.
  static List<T>? _held<T>(
    EditSession<Dive>? session,
    SittingList<Dive, T> list, {
    required bool open,
  }) {
    if (session == null) return null;
    if (open || list.isChanged(session)) return list.current(session);
    return null;
  }

  /// Whether the card of the diver and their buddies draws anything for
  /// [dive], as the closed card in [session] (or the locked page, without
  /// one) draws it; with [open], as the open card does.
  ///
  /// It has the diver's row for a dive with a buddy or a course, for one
  /// the diver signed, and always while open (issue #6303). It draws
  /// nothing when one of its reads fails, and a placeholder while they
  /// first load, so it counts as shown until then. A reload keeps the last
  /// answer: `value` holds it through one driven by a dependency, where
  /// `valueOrNull` reads as loading and the placeholder would flicker in
  /// and out. The section list asks this too, so a Signatures card that
  /// would draw nothing takes no gap (issue #5539).
  ///
  /// Watches providers, so call it from a widget's `build`.
  static bool watchSignersShow(
    WidgetRef ref,
    Dive dive,
    EditSession<Dive>? session, {
    bool open = false,
  }) {
    final heldBuddies = _held(session, diveBuddiesList, open: open);
    final heldSignatures = _held(session, diveSignaturesList, open: open);
    // Null for a read that failed; one still loading counts as having some.
    bool? hasRows<T>(AsyncValue<List<T>> async) =>
        async.hasError ? null : async.value?.isNotEmpty ?? true;
    final hasBuddies = heldBuddies != null
        ? heldBuddies.isNotEmpty
        : ref.watch(buddiesForDiveProvider(dive.id).select(hasRows));
    final buddySignaturesFailed =
        heldSignatures == null &&
        ref.watch(
          buddySignaturesForDiveProvider(
            dive.id,
          ).select((async) => async.hasError),
        );
    final signedByDiver = heldSignatures != null
        ? heldSignatures.any((s) => s.isSelfSignature)
        : ref.watch(selfSignaturesForDiveProvider(dive.id).select(hasRows));
    if (hasBuddies == null || signedByDiver == null || buddySignaturesFailed) {
      return false;
    }
    return hasBuddies || signedByDiver || _showsUnsignedDiver(dive, open);
  }

  /// Whether a dive without buddies shows the diver's row before they have
  /// signed: a training dive's card is on the page anyway, and the open card
  /// is where they sign.
  static bool _showsUnsignedDiver(Dive dive, bool open) =>
      open || dive.courseIds.isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = this.editing;
    final session = editing ?? RecordEditScope.maybeOf<Dive>(context)?.session;
    final open = editing != null;
    final heldBuddies = _held(session, diveBuddiesList, open: open);
    final heldSignatures = _held(session, diveSignaturesList, open: open);
    final signers = _withoutPencil(
      open,
      BuddySignaturesSection(
        diveId: dive.id,
        diveOwnerId: dive.diverId,
        showUnsignedDiver: _showsUnsignedDiver(dive, open),
        buddies: heldBuddies,
        signatures: heldSignatures?.where((s) => s.isBuddySignature).toList(),
        selfSignatures: heldSignatures
            ?.where((s) => s.isSelfSignature)
            .toList(),
        onCaptured: editing == null
            ? null
            : (bwr, strokes, size) => _hold(
                editing,
                strokes,
                size,
                type: SignatureType.buddy,
                signerName: bwr.buddy.name,
                signerId: bwr.buddy.id,
                role: bwr.primaryRole.id,
              ),
        onSelfCaptured: editing == null
            ? null
            : (signerName, strokes, size) => _hold(
                editing,
                strokes,
                size,
                type: SignatureType.self,
                signerName: signerName,
              ),
        onSelfDeleted: editing == null
            ? null
            : () => removeSelfSignatures(editing),
      ),
    );
    if (dive.courseIds.isEmpty) return signers;

    // When the signers' card draws nothing its gap must go with it, or the
    // instructor's card starts a card gap down.
    final signersShow = watchSignersShow(ref, dive, session, open: open);
    // The card's pencil goes on the first title row shown: the signers'
    // when they show, else the training signature's.
    final training = _withoutPencil(
      open || signersShow,
      _TrainingSignatureCard(
        dive: dive,
        held: heldSignatures == null
            ? null
            : (
                signature: heldSignatures
                    .where((s) => s.isInstructorSignature)
                    .firstOrNull,
              ),
        editing: editing,
      ),
    );
    if (!signersShow) return training;
    return FillLastColumn(
      children: [
        signers,
        const SizedBox(height: CardSpacing.gap),
        training,
      ],
    );
  }
}

/// [child], with its title row drawn without the Signatures card's pencil
/// when [without]: the pencil belongs on one row of the closed card, and in
/// the open card the frame's own header has Done.
///
/// Both of the card's title rows are [RecordCardHeader]s, and either can
/// be the first one shown, so each takes the pencil from the frame unless
/// it is hidden from it here (issue #5061).
Widget _withoutPencil(bool without, Widget child) =>
    without ? RecordCardFrameScope(data: null, child: child) : child;

/// Renders a buddy's or the diver's own drawn signature and holds it in
/// [session] until Save.
Future<void> _hold(
  EditSession<Dive> session,
  List<List<Offset>> strokes,
  Size size, {
  required SignatureType type,
  required String signerName,
  String? signerId,
  String? role,
}) async {
  final png = await SignatureStorageService.strokesToPng(
    strokes: strokes,
    width: size.width,
    height: size.height,
    strokeColor: const Color(0xFF000000),
    strokeWidth: 3.0,
  );
  if (session.isDisposed || session.isFrozen) return;
  addCapturedSignature(
    session,
    Signature(
      id: _uuid.v4(),
      diveId: session.stored.id,
      imageData: png,
      signerId: signerId,
      signerName: signerName,
      signedAt: DateTime.now(),
      type: type,
      role: role,
    ),
  );
}

/// The course instructor's signature on a training dive.
class _TrainingSignatureCard extends ConsumerWidget {
  const _TrainingSignatureCard({required this.dive, this.held, this.editing});

  final Dive dive;

  /// The instructor's signature as a sitting has it; null reads the stored
  /// one.
  final ({Signature? signature})? held;

  /// The open card's sitting, which holds a capture or a delete; without
  /// it the card reads only.
  final EditSession<Dive>? editing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final session = editing;
    final heldSignature = held;
    final signatureAsync = heldSignature != null
        ? AsyncValue.data(heldSignature.signature)
        : ref.watch(signatureForDiveProvider(dive.id));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The chip is loose, never tight: an unbounded chip overflowed
            // this header by 15px on a phone-width pane as soon as the course
            // name ran past a word or two. While it heads the Signatures
            // card, the row carries the card's pencil (issue #5061).
            RecordCardHeader(
              title: context.l10n.diveLog_detail_section_trainingSignature,
              // One chip per course (#2515).
              trailing: Flexible(child: DiveCourseChips(diveId: dive.id)),
            ),
            const Divider(),
            signatureAsync.when(
              data: (signature) {
                if (signature != null) {
                  return SignatureDisplayWidget(
                    signature: signature,
                    showDeleteButton: session != null,
                    onDelete: session == null
                        ? null
                        : () => removeSignature(session, signature.id),
                  );
                }

                // Read only, there is nothing to offer.
                if (session == null) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.l10n.signatures_notSigned,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  );
                }

                // No signature yet: show add signature button
                return _buildAddSignatureButton(context, ref, session);
              },
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.l10n.diveLog_detail_errorLoadingSignature('$error'),
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddSignatureButton(
    BuildContext context,
    WidgetRef ref,
    EditSession<Dive> session,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    // The representative course's instructor signs (#2515).
    final instructorName = ref
        .watch(coursesForDiveProvider(dive.id))
        .value
        ?.firstOrNull
        ?.instructorName;

    // A node of its own: in the Card it would merge into the card's.
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.diveLog_detail_captureSignature,
      child: InkWell(
        onTap: () =>
            _showSignatureCapture(context, ref, session, instructorName),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            border: Border.all(
              color: colorScheme.outline.withValues(alpha: 0.5),
              style: BorderStyle.solid,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(Icons.draw_outlined, size: 48, color: colorScheme.primary),
              const SizedBox(height: 12),
              Text(
                context.l10n.diveLog_detail_captureSignature,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: colorScheme.primary),
              ),
              const SizedBox(height: 4),
              Text(
                context.l10n.diveLog_detail_signatureDescription,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Captures the instructor's signature and holds it in [session].
  void _showSignatureCapture(
    BuildContext context,
    WidgetRef ref,
    EditSession<Dive> session,
    String? instructorName,
  ) {
    // The representative course's instructor signs (#2515).
    final instructorId = ref
        .read(coursesForDiveProvider(dive.id))
        .value
        ?.firstOrNull
        ?.instructorId;

    showSignatureCaptureSheet(
      context: context,
      initialSignerName: instructorName,
      onSave: (strokes, signerName, canvasSize) async {
        // The strokes are in the capture canvas's own coordinates, so the
        // PNG is rendered at that exact size. A hardcoded size cropped
        // every signature drawn on a canvas wider than it (issue #1358).
        final png = await SignatureStorageService.strokesToPng(
          strokes: strokes,
          width: canvasSize.width,
          height: canvasSize.height,
          strokeColor: const Color(0xFF000000),
          strokeWidth: 3.0,
          backgroundColor: Colors.white,
        );
        if (session.isDisposed || session.isFrozen) return;
        addCapturedSignature(
          session,
          Signature(
            id: _uuid.v4(),
            diveId: session.stored.id,
            imageData: png,
            signerId: instructorId,
            signerName: signerName,
            signedAt: DateTime.now(),
            type: SignatureType.instructor,
          ),
        );
      },
    );
  }
}
