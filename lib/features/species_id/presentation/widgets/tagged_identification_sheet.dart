import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// One tagged animal's crop, opened from its filled pill (issue #5165):
/// its species page, and Not this one, which dismisses this animal alone.
///
/// The tag stays on the photo whatever is dismissed here: a box that is not
/// the species says nothing of whether the species is in the picture.
/// Untagging stays with the species sheet.
class TaggedIdentificationSheet extends ConsumerWidget {
  const TaggedIdentificationSheet({
    super.key,
    required this.item,
    required this.found,
    required this.name,
    required this.sitting,
    this.speciesId,
  });

  final MediaItem item;

  /// The tagged animal.
  final MediaIdentification found;

  /// The tagged species' name as its pill shows it.
  final String name;

  /// The tagged species, whose page the sheet links to.
  final String? speciesId;

  /// The open sitting the pill was tapped in.
  final EditSession<PhotoRecord> sitting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final id = speciesId;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.r12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: IdentificationCrop(
              mediaId: item.id,
              identificationId: found.id,
              fit: BoxFit.contain,
              showReason: true,
            ),
          ),
        ),
        const SizedBox(height: Spacing.s16),
        Text(name, style: theme.textTheme.titleMedium),
        Text(
          item.isVideo
              ? l10n.media_species_taggedOnVideo
              : l10n.media_species_taggedOnPhoto,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          alignment: WrapAlignment.spaceBetween,
          children: [
            if (id != null)
              OutlinedButton.icon(
                key: const ValueKey('tagged_label_species_page'),
                icon: const Icon(Icons.chevron_right),
                iconAlignment: IconAlignment.end,
                label: Text(l10n.media_species_openSpeciesPage),
                onPressed: () {
                  // The page goes over what opened this sheet, not over the
                  // sheet itself, so Back returns there.
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  router.push('/species/$id');
                },
              ),
            TextButton.icon(
              key: const ValueKey('tagged_label_not_this_one'),
              icon: const Icon(Icons.close),
              label: Text(l10n.media_species_notThisOne),
              onPressed: sitting.isDisposed
                  ? null
                  : () {
                      // Started before the pop: it reads what it needs at
                      // once, and outlives this sheet.
                      unawaited(
                        ref.read(mediaIdentificationServiceProvider).reject(
                          item.id,
                          [found.id],
                        ),
                      );
                      Navigator.of(context).pop();
                    },
            ),
          ],
        ),
      ],
    );
  }
}
