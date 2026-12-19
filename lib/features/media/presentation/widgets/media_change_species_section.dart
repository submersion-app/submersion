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
              key: ValueKey(
                'media_change_species_row_${chip.changedFrom ?? chip.speciesId}',
              ),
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
                onPressed: ended ? null : () => _change(context, chip),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _change(BuildContext context, SpeciesTagChip chip) async {
    final species = await pickOneSpecies(context);
    if (species == null) return;
    holdSpeciesChanged(sitting, chip, species);
  }
}

/// Holds the tag shown as [chip] as changed to [species] in [session] (issue
/// #5884). Does nothing once the sitting has ended or while it is being
/// saved.
void holdSpeciesChanged(
  EditSession<PhotoRecord> session,
  SpeciesTagChip chip,
  Species species,
) {
  if (session.isDisposed || session.isFrozen) return;
  session.set(
    photoSpeciesField,
    session
        .valueOf(photoSpeciesField)
        .changing(
          chip,
          SpeciesTagChip(
            speciesId: species.id,
            storedName: species.commonName,
            category: species.category,
            isBuiltIn: species.isBuiltIn,
          ),
        ),
  );
}
