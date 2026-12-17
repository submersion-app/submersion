import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/life_list_summary.dart';
import 'package:submersion/features/marine_life/domain/seen_species_filter.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_browse_prefs_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_header.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_browse_controls.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_grouped_view.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_summary_scope.dart';

/// The Species page's per-visit browse choices: the category a shelf's See
/// all narrowed to, the sort, and the no-photo filter. Held by the page, so
/// opening a species beside the list (issue #5531) keeps them.
class SpeciesBrowseState {
  const SpeciesBrowseState({
    this.category,
    this.sort = SeenSpeciesSort.mostDives,
    this.noPhotoOnly = false,
    this.seeAll = false,
  });

  final SpeciesCategory? category;
  final SeenSpeciesSort sort;
  final bool noPhotoOnly;

  /// Whether a shelf's See all is showing its category as one flat grid.
  /// For this visit only: the saved grouping is untouched, and comes back
  /// when the category is cleared or another grouping is picked.
  final bool seeAll;

  SpeciesBrowseState copyWith({SeenSpeciesSort? sort, bool? noPhotoOnly}) =>
      SpeciesBrowseState(
        category: category,
        sort: sort ?? this.sort,
        noPhotoOnly: noPhotoOnly ?? this.noPhotoOnly,
        seeAll: seeAll,
      );

  /// [category] shown as one flat grid ([seeAll]), or no category.
  SpeciesBrowseState withCategory(SpeciesCategory? category) =>
      SpeciesBrowseState(
        category: category,
        sort: sort,
        noPhotoOnly: noPhotoOnly,
        seeAll: category != null,
      );

  /// The saved grouping back in charge: See all ends.
  SpeciesBrowseState withoutSeeAll() => SpeciesBrowseState(
    category: category,
    sort: sort,
    noPhotoOnly: noPhotoOnly,
  );
}

/// The Species page's list (issues #5027, #5531): the browse controls over
/// the grouped plates or rows. On a phone the life list header scrolls above
/// it; in the list pane beside the details ([split]) the header lives in the
/// summary pane instead, and a Life list row at the top returns to it.
class SpeciesMasterPane extends ConsumerWidget {
  const SpeciesMasterPane({
    super.key,
    required this.entries,
    required this.split,
    required this.onOpen,
    required this.state,
    required this.onState,
    this.selectedId,
  });

  /// The sighted species the query keeps.
  final List<SeenSpecies> entries;

  /// Whether this is the list pane beside the details on a wide window.
  final bool split;

  /// The species shown beside the list, marked as selected.
  final String? selectedId;

  final ValueChanged<String> onOpen;
  final SpeciesBrowseState state;
  final ValueChanged<SpeciesBrowseState> onState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Pictures, covers and practice load beside the cards, not ahead of
    // them: until they arrive a card shows its category tile.
    final picturesAsync = ref.watch(speciesPicturesProvider);
    final pictures = picturesAsync.value ?? const <String, SpeciesPicture>{};
    // Until the pictures arrive nothing is known to lack one: no count, and
    // no filtering on it.
    final picturesKnown =
        picturesAsync.hasValue &&
        (ref.watch(speciesPicturesCompleteProvider).value ?? false);
    final covers =
        ref.watch(speciesCoverMediaProvider).value ??
        const <String, MediaItem>{};
    final practice = ref.watch(speciesPracticeStatesProvider).value ?? const {};
    final groupBy = state.seeAll
        ? SpeciesGroupBy.none
        : ref.watch(speciesGroupByProvider);
    final grid = ref.watch(speciesBrowseGridProvider);
    final places =
        groupBy == SpeciesGroupBy.trip || groupBy == SpeciesGroupBy.site
        ? ref.watch(speciesPlacesProvider).value
        : null;
    // The header describes the whole life list, whatever the filters keep.
    final all = ref.watch(seenSpeciesProvider).value ?? entries;
    bool hasPicture(SeenSpecies e) {
      final picture = pictures[e.species.id];
      return picture != null && picture is! NoPicture;
    }

    final now = DateTime.now();
    final visible = [
      for (final e in filterSeenSpecies(
        entries,
        category: state.category,
        sort: state.sort,
        nameOf: (species) => species.localizedCommonName(l10n),
      ))
        if (!state.noPhotoOnly || !picturesKnown || !hasPicture(e)) e,
    ];
    final sightings = visible.fold<int>(0, (sum, e) => sum + e.totalSightings);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (split)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              Spacing.s16,
              Spacing.s12,
              Spacing.s16,
              0,
            ),
            child: MasterDetailSummaryLink(
              child: Text(
                l10n.marineLife_speciesPage_lifeListTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          )
        else
          LifeListHeader(
            summary: summarizeLifeList(all, now: now),
            year: now.year,
          ),
        SpeciesBrowseControls(
          summary:
              '${l10n.marineLife_speciesPage_speciesCount(visible.length)} · '
              '${l10n.marineLife_speciesPage_sightingsCount(sightings)}',
          shortSummary: l10n.marineLife_speciesPage_speciesCount(
            visible.length,
          ),
          groupBy: groupBy,
          grid: grid,
          sort: state.sort,
          withoutPhoto: picturesKnown
              ? all.where((e) => !hasPicture(e)).length
              : 0,
          noPhotoFilterOn: state.noPhotoOnly,
          category: state.category,
          onGroupBy: (by) {
            onState(state.withoutSeeAll());
            ref.read(speciesGroupByProvider.notifier).set(by);
          },
          onGrid: (on) => ref.read(speciesBrowseGridProvider.notifier).set(on),
          onSort: (sort) => onState(state.copyWith(sort: sort)),
          onNoPhotoFilter: (on) => onState(state.copyWith(noPhotoOnly: on)),
          onClearCategory: () => onState(state.withCategory(null)),
        ),
      ],
    );
    if (visible.isEmpty) {
      return ListView(
        children: [
          header,
          Padding(
            padding: const EdgeInsets.all(Spacing.s32),
            child: Center(child: Text(l10n.marineLife_speciesPage_noMatch)),
          ),
        ],
      );
    }
    return SpeciesGroupedView(
      groups: groupSeenSpecies(visible, by: groupBy, places: places),
      by: groupBy,
      grid: grid,
      pictures: pictures,
      covers: covers,
      header: header,
      selectedId: selectedId,
      rarityOf: (e) =>
          rarityFor(e, now: now, practiceBox: practice[e.species.id]?.box),
      onOpen: (e) => onOpen(e.species.id),
      onEdit: (e) => openForEdit(context, ref, '/species/${e.species.id}'),
      onSeeAllCategory: (category) => onState(state.withCategory(category)),
    );
  }
}
