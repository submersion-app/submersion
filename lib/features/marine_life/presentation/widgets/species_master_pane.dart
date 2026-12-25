import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/life_list_summary.dart';
import 'package:submersion/features/marine_life/domain/seen_species_filter.dart';
import 'package:submersion/features/marine_life/domain/species_chip_counts.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_browse_prefs_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_line.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_browse_controls.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_category_chips.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_grouped_view.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_summary_scope.dart';

/// The Species page's per-visit browse choices: the category its chip
/// narrowed to, the sort, and the no-photo filter. Held by the page, so
/// opening a species beside the list (issue #5531) keeps them.
class SpeciesBrowseState {
  const SpeciesBrowseState({
    this.category,
    this.sort = SeenSpeciesSort.mostDives,
    this.noPhotoOnly = false,
  });

  final SpeciesCategory? category;
  final SeenSpeciesSort sort;
  final bool noPhotoOnly;

  SpeciesBrowseState copyWith({SeenSpeciesSort? sort, bool? noPhotoOnly}) =>
      SpeciesBrowseState(
        category: category,
        sort: sort ?? this.sort,
        noPhotoOnly: noPhotoOnly ?? this.noPhotoOnly,
      );

  /// Narrowed to [category], or to every category when null.
  SpeciesBrowseState withCategory(SpeciesCategory? category) =>
      SpeciesBrowseState(
        category: category,
        sort: sort,
        noPhotoOnly: noPhotoOnly,
      );
}

/// The Species page's list (issues #5027, #5531, #5905): the category chips,
/// which stay put, over the scrolling tiles or rows and their controls. On
/// a phone the life list header scrolls above the controls; in the list
/// pane beside the details ([split]) the header lives in the summary pane
/// instead, and a Life list row at the top returns to it.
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
    // Pictures, covers and practice load beside the tiles, not ahead of
    // them: until they arrive a tile shows its category.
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
    final groupBy = ref.watch(speciesGroupByProvider);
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

    final noPhotoOnly = state.noPhotoOnly && picturesKnown;
    final now = DateTime.now();
    final visible = [
      for (final e in filterSeenSpecies(
        entries,
        category: state.category,
        sort: state.sort,
        nameOf: (species) => species.localizedCommonName(l10n),
      ))
        if (!noPhotoOnly || !hasPicture(e)) e,
    ];
    final visibleSpecies = [
      for (final e in visible)
        if (!e.species.isGroup) e,
    ];
    final counts = countSpeciesChips(
      entries,
      category: state.category,
      noPhotoOnly: noPhotoOnly,
      // Unknown pictures are not counted as missing.
      hasPicture: (e) => !picturesKnown || hasPicture(e),
    );
    final chips = SpeciesCategoryChips(
      selected: state.category,
      onSelected: (category) => onState(state.withCategory(category)),
      counts: counts.byCategory,
      uncounted: counts.groupOnlyCategories,
      // With groups alone there is no species to count (issue #5692).
      allCount: counts.all == 0 && counts.groupOnlyCategories.isNotEmpty
          ? null
          : counts.all,
      // No chip at zero unless its filter is on, so it can always be
      // turned off.
      trailing: picturesKnown && (counts.withoutPhoto > 0 || state.noPhotoOnly)
          ? FilterChip(
              key: const ValueKey('species_no_photo_chip'),
              avatar: const Icon(Icons.hide_image_outlined),
              label: Text(
                l10n.marineLife_speciesPage_withoutPhoto(counts.withoutPhoto),
              ),
              // The checkmark would be drawn over the icon; the selected
              // colour says the filter is on.
              showCheckmark: false,
              selected: state.noPhotoOnly,
              onSelected: (on) => onState(state.copyWith(noPhotoOnly: on)),
            )
          : null,
    );
    final summary = summarizeLifeList(all, now: now);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: Spacing.s12,
          ),
          // Beside the details the line returns them to the summary (plain
          // text while it already shows); on a phone it opens the summary
          // as a sheet.
          child: split
              ? LifeListLine(
                  summary: summary,
                  year: now.year,
                  onTap: MasterDetailSummaryScope.of(context),
                  hint: l10n.common_hint_backToSummary,
                )
              : LifeListLine(
                  summary: summary,
                  year: now.year,
                  onTap: () => showLifeListSheet(context, onOpen: onOpen),
                ),
        ),
        SpeciesBrowseControls(
          groupBy: groupBy,
          grid: grid,
          sort: state.sort,
          onGroupBy: (by) => ref.read(speciesGroupByProvider.notifier).set(by),
          onGrid: (on) => ref.read(speciesBrowseGridProvider.notifier).set(on),
          onSort: (sort) => onState(state.copyWith(sort: sort)),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chips,
        Expanded(
          child: visible.isEmpty
              ? ListView(
                  children: [
                    header,
                    Padding(
                      padding: const EdgeInsets.all(Spacing.s32),
                      child: Center(
                        child: Text(l10n.marineLife_speciesPage_noMatch),
                      ),
                    ),
                  ],
                )
              : SpeciesGroupedView(
                  groups: groupSeenSpecies(
                    visibleSpecies,
                    by: groupBy,
                    places: places,
                  ),
                  groupEntries: [
                    for (final e in visible)
                      if (e.species.isGroup) e,
                  ],
                  by: groupBy,
                  grid: grid,
                  pictures: pictures,
                  covers: covers,
                  header: header,
                  selectedId: selectedId,
                  rarityOf: (e) => rarityFor(
                    e,
                    now: now,
                    practiceBox: practice[e.species.id]?.box,
                  ),
                  onOpen: (e) => onOpen(e.species.id),
                  onEdit: (e) =>
                      openForEdit(context, ref, '/species/${e.species.id}'),
                ),
        ),
      ],
    );
  }
}
