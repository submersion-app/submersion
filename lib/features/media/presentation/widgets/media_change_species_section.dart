import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/pick_one_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The species sheet's "Change species" section (issue #5884): every tag the
/// photo shows, each with an action that opens the species picker and holds
/// the species picked in the photo's sitting until the viewer's Save. The tag
/// keeps its notes and confirmed state; only its species changes.
class MediaChangeSpeciesSection extends ConsumerWidget {
  const MediaChangeSpeciesSection({
    super.key,
    required this.item,
    required this.sitting,
  });

  final MediaItem item;
  final EditSession<PhotoRecord> sitting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shown = speciesChipsShown(ref, item.id, sitting);
    if (shown.isEmpty) return const SizedBox.shrink();
    final ended = sitting.isDisposed;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.media_species_changeSpecies,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final chip in shown)
            ListTile(
              // The species shown, never the one a tag came from: a tag added
              // of that species can sit next to the changed one.
              key: ValueKey('media_change_species_row_${chip.speciesId}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                localizedSpeciesName(l10n, chip.speciesId, chip.storedName),
              ),
              trailing: IconButton(
                key: ValueKey('media_change_species_${chip.speciesId}'),
                icon: const Icon(Icons.swap_horiz),
                tooltip: l10n.media_species_changeSpeciesOf(
                  localizedSpeciesName(l10n, chip.speciesId, chip.storedName),
                ),
                onPressed: ended ? null : () => _change(context, ref, chip),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    SpeciesTagChip chip,
  ) async {
    // Read before the picker: this section may be gone once it closes.
    final identification = ref.read(mediaIdentificationServiceProvider);
    final species = await pickOneSpecies(context);
    if (species == null) return;
    changeHeldSpecies(identification, item.id, sitting, chip, species);
  }
}

/// [holdSpeciesChanged], then, when the change replaced a tag the sitting
/// added, the animals claimed for that tag's species follow it, as the
/// claim was written at once (issue #5884).
void changeHeldSpecies(
  MediaIdentificationService identification,
  String mediaId,
  EditSession<PhotoRecord> session,
  SpeciesTagChip chip,
  Species species,
) {
  final replaced = holdSpeciesChanged(session, chip, species);
  if (replaced == null) return;
  unawaited(identification.moveClaims(mediaId, replaced, species.id));
}

/// Holds the tag shown as [chip] as changed to [species] in [session] (issue
/// #5884). Does nothing once the sitting has ended or while it is being
/// saved. Returns the species of a tag the sitting added that the change
/// replaced, else null.
String? holdSpeciesChanged(
  EditSession<PhotoRecord> session,
  SpeciesTagChip chip,
  Species species,
) {
  if (session.isDisposed || session.isFrozen) return null;
  final edits = session.valueOf(photoSpeciesField);
  final next = edits.changing(
    chip,
    SpeciesTagChip(
      speciesId: species.id,
      storedName: species.commonName,
      category: species.category,
      isBuiltIn: species.isBuiltIn,
    ),
    stored: session.stored.species,
  );
  session.set(photoSpeciesField, next);
  final from = chip.speciesId;
  return edits.added.containsKey(from) && !next.added.containsKey(from)
      ? from
      : null;
}
