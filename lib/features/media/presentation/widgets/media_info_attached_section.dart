import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/documents/data/repositories/document_owner_options_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/document_l10n.dart';
import 'package:submersion/features/documents/presentation/providers/document_owner_providers.dart';
import 'package:submersion/features/documents/presentation/widgets/document_details_panel.dart';
import 'package:submersion/features/documents/presentation/widgets/document_owner_picker_sheet.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The kinds of record a photo or video can be attached to.
const _mediaOwnerKinds = {
  DocumentOwnerKind.dive,
  DocumentOwnerKind.site,
  DocumentOwnerKind.trip,
  DocumentOwnerKind.equipment,
  DocumentOwnerKind.diveCenter,
};

DocumentOwnerKind _documentKind(MediaOwnerKind kind) =>
    DocumentOwnerKind.values.byName(kind.name);

MediaOwnerKind _mediaKind(DocumentOwnerKind kind) =>
    MediaOwnerKind.values.byName(kind.name);

/// The info panel's Attached to card (issue #5272): every dive, site, trip,
/// piece of gear and dive center the photo is on, as chips that open the
/// record. While the photo's sitting is over it, each chip but the last can
/// be removed (Unlink takes a photo off its last record) and the photo can
/// be attached to one more of the diver's records; both are held until
/// Save.
///
/// Only records the active diver can see are drawn: a link to another
/// diver's record stays stored and is never removed from here. A signature
/// or a check-in photo belongs to its one record for good.
class MediaInfoAttachedSection extends ConsumerWidget {
  const MediaInfoAttachedSection({
    super.key,
    required this.item,
    this.readOnly = false,
    this.sitting,
  });

  final MediaItem item;

  /// No Remove and no attach: the photo is locked, or shown where it has
  /// no lock of its own.
  final bool readOnly;

  /// The photo's sitting: its held owners are shown, and edits hold.
  final EditSession<PhotoRecord>? sitting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The info sheet is a route of its own, which the viewer's redraws do
    // not reach: the card follows the sitting itself.
    final session = sitting;
    if (session == null || session.isDisposed) return _card(context, ref);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => _card(context, ref),
    );
  }

  Widget _card(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final held = sittingIsOver(sitting, item.id) ? sitting : null;
    final owners = held != null ? held.working.item.owners : item.owners;
    final fixed = item.isSignature || item.isCheckInPhoto;
    final canEdit = !readOnly && held != null && !fixed;
    final canRemove = canEdit && owners.refs.length > 1;

    // Dives first, then sites, trips, gear and centers, each in link order.
    final shown = <(MediaOwnerRef, String)>[];
    for (final kind in MediaOwnerKind.values) {
      final ids = owners.idsOf(kind);
      if (ids.isEmpty) continue;
      final visible = {
        for (final o
            in ref
                    .watch(
                      documentOwnerOptionsAmongProvider((
                        kind: _documentKind(kind),
                        ids: ids.join(','),
                      )),
                    )
                    .value ??
                const <DocumentOwnerOption>[])
          o.id: o,
      };
      for (final id in ids) {
        if (visible[id] case final o?) {
          shown.add((MediaOwnerRef(kind, id), _label(o, units)));
        }
      }
    }
    if (shown.isEmpty && !canEdit) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.media_info_attachedTo,
              style: theme.textTheme.titleMedium,
            ),
            const Divider(),
            Wrap(
              spacing: Spacing.s8,
              runSpacing: Spacing.s8,
              children: [
                for (final (owner, label) in shown)
                  _chip(context, owner, label, held: canRemove ? held : null),
              ],
            ),
            if (canEdit) ...[
              const SizedBox(height: Spacing.s8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('media_info_attachedToAdd'),
                  icon: const Icon(Icons.add_link, size: 18),
                  label: Text(l10n.media_info_attachedToAdd),
                  onPressed: () => _attach(context, held, owners),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    MediaOwnerRef owner,
    String label, {
    EditSession<PhotoRecord>? held,
  }) {
    final kind = _documentKind(owner.kind);
    final route = documentOwnerRoute(DocumentOwner(kind, owner.id));
    return InputChip(
      avatar: Icon(documentOwnerKindIcon(kind), size: 18),
      label: Text(label, overflow: TextOverflow.ellipsis),
      onPressed: route == null ? null : () => context.push(route),
      onDeleted: held == null
          ? null
          : () => held.set(
              photoOwnersField,
              held.valueOf(photoOwnersField).removing(owner),
            ),
      deleteButtonTooltipMessage: context.l10n.media_info_attachedToRemove(
        label,
      ),
    );
  }

  Future<void> _attach(
    BuildContext context,
    EditSession<PhotoRecord> held,
    MediaOwners owners,
  ) async {
    final picked = await showDocumentOwnerPicker(
      context,
      current: const DocumentOwner.personal(),
      kinds: _mediaOwnerKinds,
      exclude: {
        for (final r in owners.refs) DocumentOwner(_documentKind(r.kind), r.id),
      },
    );
    final id = picked?.id;
    if (picked == null || id == null || held.isDisposed) return;
    held.set(
      photoOwnersField,
      held
          .valueOf(photoOwnersField)
          .adding(MediaOwnerRef(_mediaKind(picked.kind), id)),
    );
  }
}

/// A record on one line: its name, a dive's name or site, then a dive's or
/// trip's date in the diver's format.
String _label(DocumentOwnerOption o, UnitFormatter units) => [
  if (o.label.trim().isNotEmpty) o.label.trim(),
  if (o.subtitle?.trim() case final s? when s.isNotEmpty) s,
  if (o.date case final d?) units.formatDate(d),
].join(' · ');
