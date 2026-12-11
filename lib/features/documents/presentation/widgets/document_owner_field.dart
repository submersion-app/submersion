import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/document_l10n.dart';
import 'package:submersion/features/documents/presentation/providers/document_owner_providers.dart';
import 'package:submersion/features/documents/presentation/widgets/document_owner_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The kinds a document can be filed under besides Personal.
final _recordKinds = {
  for (final k in DocumentOwnerKind.values)
    if (k != DocumentOwnerKind.personal) k,
};

/// "Filed under": every record a document belongs to (issue #5272), one
/// chip each, Personal when it is under none. Unless [locked], each chip
/// can be removed and File under another record adds one; a certification
/// card stays with its certification.
class DocumentOwnersField extends StatelessWidget {
  final List<DocumentOwner> owners;
  final bool locked;
  final ValueChanged<List<DocumentOwner>> onChanged;

  const DocumentOwnersField({
    super.key = const ValueKey('document-owner-field'),
    required this.owners,
    required this.locked,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: InputDecoration(
            labelText: l10n.documents_detail_owner,
            helperText: locked ? l10n.documents_owner_locked : null,
            suffixIcon: locked ? const Icon(Icons.lock_outline) : null,
          ),
          child: owners.isEmpty
              ? Row(
                  children: [
                    Icon(
                      documentOwnerKindIcon(DocumentOwnerKind.personal),
                      size: 18,
                    ),
                    const SizedBox(width: Spacing.s8),
                    Text(
                      documentOwnerKindLabel(l10n, DocumentOwnerKind.personal),
                    ),
                  ],
                )
              : Wrap(
                  spacing: Spacing.s8,
                  runSpacing: Spacing.s8,
                  children: [
                    for (final owner in owners)
                      _OwnerChip(
                        owner: owner,
                        onRemove: locked
                            ? null
                            : () => onChanged([
                                for (final o in owners)
                                  if (o != owner) o,
                              ]),
                      ),
                  ],
                ),
        ),
        if (!locked)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('document-owner-add'),
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: Text(l10n.documents_owners_add),
              onPressed: () => _add(context),
            ),
          ),
      ],
    );
  }

  Future<void> _add(BuildContext context) async {
    final picked = await showDocumentOwnerPicker(
      context,
      current: const DocumentOwner.personal(),
      kinds: _recordKinds,
      exclude: owners.toSet(),
    );
    if (picked == null || picked.isPersonal || owners.contains(picked)) {
      return;
    }
    onChanged([...owners, picked]);
  }
}

/// One record a document is filed under, as the picker lists it: a
/// certification by its title (#3366), a dive by its number, name or site,
/// and date (#3391), the kind's own label when there is nothing to show.
class _OwnerChip extends ConsumerWidget {
  final DocumentOwner owner;
  final VoidCallback? onRemove;

  const _OwnerChip({required this.owner, this.onRemove});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final String? text;
    if (owner.kind == DocumentOwnerKind.certification) {
      text = documentOwnerText(units, _certificationTitle(ref, l10n), null);
    } else {
      final record = ref.watch(documentOwnerLabelProvider(owner)).value;
      text = record == null
          ? null
          : documentOwnerText(units, record.name, record.date);
    }
    final shown = text ?? documentOwnerKindLabel(l10n, owner.kind);
    return InputChip(
      avatar: Icon(documentOwnerKindIcon(owner.kind), size: 18),
      label: Text(shown, overflow: TextOverflow.ellipsis),
      onDeleted: onRemove,
      deleteButtonTooltipMessage: l10n.media_info_attachedToRemove(shown),
    );
  }

  /// The owning certification's title as the Certifications screens show
  /// it: its stored name is empty when it has no custom title (#3366).
  String? _certificationTitle(WidgetRef ref, AppLocalizations l10n) {
    final id = owner.id;
    if (id == null) return null;
    final fields = ref.watch(documentOwnerCertificationProvider(id)).value;
    return fields == null
        ? null
        : certificationTitleFieldsL10n(
            fields,
            l10n,
            catalog: ref.watch(certificationCatalogSyncProvider),
          );
  }
}
