import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks before a stored sighting [before] becomes the species of [after]
/// (issue #5884), when that does more than rename it: the dive already has
/// the new species, so the two sightings merge, or photo tags linked to the
/// sighting change species with it. The question names both, and how many
/// photos are affected. A plain rename asks nothing.
///
/// [siblings] are the sightings the sitting holds now, with the species each
/// ends with: whether the change merges is decided from them, not from what
/// is stored, which an unsaved or removed row would make wrong. Only the
/// photo count is read from the store.
///
/// Returns whether to go on. A sighting not stored yet, or a store that
/// cannot be read, has nothing to merge or retag and goes on unasked.
Future<bool> confirmSightingSpeciesChange(
  BuildContext context,
  Sighting before,
  Sighting after, {
  required List<Sighting> siblings,
  SightingSpeciesChanger? changer,
}) async {
  SightingSpeciesChangePreview? preview;
  try {
    preview = await (changer ?? SightingSpeciesChanger()).preview(
      before.id,
      after.speciesId,
    );
  } catch (e, stack) {
    LoggerService.forClass(SightingSpeciesChanger).warning(
      'Could not preview the species change',
      error: e,
      stackTrace: stack,
    );
  }
  final merges = siblings.any(
    (s) => s.id != before.id && s.speciesId == after.speciesId,
  );
  final photoTags = preview?.photoTags ?? 0;
  if (!merges && photoTags == 0) return true;
  if (!context.mounted) return false;
  final l10n = context.l10n;
  final from = localizedSpeciesName(l10n, before.speciesId, before.speciesName);
  final to = localizedSpeciesName(l10n, after.speciesId, after.speciesName);
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.diveLog_editSighting_changeTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.diveLog_editSighting_changeBody(from, to)),
          if (merges) ...[
            const SizedBox(height: Spacing.s12),
            Text(l10n.diveLog_editSighting_changeMergeNote(to)),
          ],
          if (photoTags > 0) ...[
            const SizedBox(height: Spacing.s12),
            Text(l10n.diveLog_editSighting_changePhotosNote(photoTags, to)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('sighting_species_change_confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.diveLog_editSighting_changeAction),
        ),
      ],
    ),
  );
  return result ?? false;
}
