import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What changing [before] to [speciesId] would touch in the store, or null
/// when [before] is not stored, already is of that species, or the store
/// cannot be read. The photo tags of the stored rows the sitting has merged
/// into [before] (its [Sighting.mergedSightingIds]) count too: Save moves
/// them to [before] and so to the new species.
Future<SightingSpeciesChangePreview?> loadSpeciesChangePreview(
  Sighting before,
  String speciesId, [
  SightingSpeciesChanger? changer,
]) async {
  try {
    final service = changer ?? SightingSpeciesChanger();
    final preview = await service.preview(before.id, speciesId);
    if (preview == null || before.mergedSightingIds.isEmpty) return preview;
    return SightingSpeciesChangePreview(
      sighting: preview.sighting,
      mergesInto: preview.mergesInto,
      photoTags:
          preview.photoTags +
          await service.photoTagCount(before.mergedSightingIds),
    );
  } catch (e, stack) {
    LoggerService.forClass(SightingSpeciesChanger).warning(
      'Could not preview the species change',
      error: e,
      stackTrace: stack,
    );
    return null;
  }
}

/// Whether [sighting] is stored, whatever species it has there (issue
/// #5884): a preview is null for a stored row that already has the species
/// picked, as when a change is taken back. False when the store cannot be
/// read.
Future<bool> isSightingStored(
  Sighting sighting, [
  SightingSpeciesChanger? changer,
]) async {
  try {
    return await (changer ?? SightingSpeciesChanger()).isStored(sighting.id);
  } catch (e, stack) {
    LoggerService.forClass(
      SightingSpeciesChanger,
    ).warning('Could not read the sighting', error: e, stackTrace: stack);
    return false;
  }
}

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
/// cannot be read, has nothing to retag and goes on unasked, unless the
/// sitting holds a twin of the new species: the caller then combines the two
/// rows right away (see `applyEditedSighting`), which the question names.
///
/// [stored] is what [loadSpeciesChangePreview] found, when the caller has
/// loaded it already; otherwise it is loaded here.
Future<bool> confirmSightingSpeciesChange(
  BuildContext context,
  Sighting before,
  Sighting after, {
  required List<Sighting> siblings,
  SightingSpeciesChanger? changer,
  SightingSpeciesChangePreview? stored,
  bool storedLoaded = false,
}) async {
  final preview = storedLoaded
      ? stored
      : await loadSpeciesChangePreview(before, after.speciesId, changer);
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
