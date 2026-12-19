import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/life_list_summary.dart';
import 'package:submersion/features/marine_life/domain/newest_species.dart';
import 'package:submersion/features/marine_life/domain/practice/leitner.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_header.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The header tiles' height here: taller than above the phone grid, so the
/// growth chart reads.
const _summaryTileHeight = 120.0;

/// What a wide window shows beside the species list while no species is open
/// (issue #5531): the life list's totals and growth, and its newest
/// additions as plates. [onOpen] opens a species from them.
class LifeListSummaryPane extends ConsumerWidget {
  const LifeListSummaryPane({super.key, required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // The list beside it says when the species fail to load or are still
    // loading; the summary has nothing to add then.
    final entries = ref.watch(seenSpeciesProvider).value;
    if (entries == null) return const SizedBox.shrink();
    final pictures =
        ref.watch(speciesPicturesProvider).value ??
        const <String, SpeciesPicture>{};
    final practice = ref.watch(speciesPracticeStatesProvider).value ?? const {};
    final now = DateTime.now();
    final newest = newestSpecies(entries);
    // Measured once per build, not in the grid's layout callback, which
    // reruns on every scroll frame.
    final caption = SpeciesCard.captionHeight(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s16,
            Spacing.s16,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.marineLife_speciesPage_lifeListTitle,
              style: textTheme.titleLarge,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: LifeListHeader(
            summary: summarizeLifeList(entries, now: now),
            year: now.year,
            tileHeight: _summaryTileHeight,
          ),
        ),
        if (newest.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s16,
              Spacing.s16,
              Spacing.s8,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                l10n.marineLife_speciesPage_newestAdditions,
                style: textTheme.titleSmall,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s24,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                // The list's own rule: as many columns as fit at most
                // kSpeciesCardMaxWidth each.
                final width = constraints.crossAxisExtent;
                final columns = math.max(
                  1,
                  ((width + Spacing.s8) / (kSpeciesCardMaxWidth + Spacing.s8))
                      .ceil(),
                );
                final cell = (width - Spacing.s8 * (columns - 1)) / columns;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: Spacing.s8,
                    crossAxisSpacing: Spacing.s8,
                    mainAxisExtent: cell + caption,
                  ),
                  itemCount: newest.length,
                  itemBuilder: (context, index) =>
                      _plate(newest[index], pictures, practice, now),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _plate(
    SeenSpecies entry,
    Map<String, SpeciesPicture> pictures,
    Map<String, PracticeState> practice,
    DateTime now,
  ) => SpeciesCard(
    entry: entry,
    picture: pictures[entry.species.id] ?? const NoPicture(),
    rarity: rarityFor(
      entry,
      now: now,
      practiceBox: practice[entry.species.id]?.box,
    ),
    onTap: () => onOpen(entry.species.id),
  );
}
