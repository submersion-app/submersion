import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/species_profile_positions.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_color.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// A dive's media and what is known about the species on it: the inputs
/// that place species on its profile besides the sightings (issue #5092).
typedef DiveSpeciesMediaInputs = ({
  List<MediaItem> media,
  Map<String, List<MediaSpeciesTag>> tagsByMedia,
  Map<String, List<MediaIdentification>> identificationsByMedia,
});

/// [DiveSpeciesMediaInputs] for a dive, by dive id. Refreshes when a tag,
/// a media row, its enrichment or an identification changes.
final diveSpeciesMediaInputsProvider =
    FutureProvider.family<DiveSpeciesMediaInputs, String>((ref, diveId) async {
      final tags = ref.watch(mediaSpeciesRepositoryProvider);
      final identifications = ref.watch(mediaIdentificationRepositoryProvider);
      // Debounced like the media tick: a video scan stores a run and its
      // rows every chunk, and the card need not re-read the dive for each.
      const tick = MediaRepository.changeTickDebounce;
      ref.invalidateSelfWhen(tags.watchTagChanges().debounce(tick));
      ref.invalidateSelfWhen(identifications.watchChanges().debounce(tick));
      // Media, their enrichment (the place on the profile) and links, read
      // here rather than through mediaForDiveProvider: that one refreshes
      // on the dive detail tick, which leaves the enrichment table out.
      final mediaRepository = ref.watch(mediaRepositoryProvider);
      ref.invalidateSelfWhen(mediaRepository.watchMediaChanges());
      final media = await mediaRepository.getMediaForDive(diveId);
      final ids = [for (final m in media) m.id];
      if (ids.isEmpty) {
        return (
          media: media,
          tagsByMedia: const <String, List<MediaSpeciesTag>>{},
          identificationsByMedia: const <String, List<MediaIdentification>>{},
        );
      }
      return (
        media: media,
        tagsByMedia: await tags.getTagsForMediaIds(ids),
        identificationsByMedia: await identifications.forMediaIds(
          ids,
          withPaths: false,
        ),
      );
    });

/// The species highlighted on a dive's profile, by species id; null for
/// none. One per dive and kept for the session, like the selected safety
/// finding.
final selectedProfileSpeciesProvider = StateProvider.family<String?, String>(
  (ref, diveId) => null,
);

/// Selects [speciesId] on [diveId]'s profile, or clears it when it is
/// selected already. Selecting clears the dive's selected safety finding:
/// the chart emphasises one thing at a time.
void toggleProfileSpecies(WidgetRef ref, String diveId, String speciesId) {
  final selected = ref.read(selectedProfileSpeciesProvider(diveId).notifier);
  if (selected.state == speciesId) {
    selected.state = null;
    return;
  }
  selected.state = speciesId;
  ref.read(selectedSafetyFindingProvider(diveId).notifier).state = null;
}

/// Selects [finding] on [diveId]'s profile, or clears it when it is
/// selected already, and says whether it is now selected. Selecting clears
/// the highlighted species: the chart emphasises one thing at a time. The
/// one rule for the findings card and the chart's safety lane.
bool toggleSafetyFinding(WidgetRef ref, String diveId, SafetyFinding finding) {
  final selected = ref.read(selectedSafetyFindingProvider(diveId).notifier);
  if (selected.state?.id == finding.id) {
    selected.state = null;
    return false;
  }
  selected.state = finding;
  ref.read(selectedProfileSpeciesProvider(diveId).notifier).state = null;
  return true;
}

final Expando<
  ({
    DiveSpeciesMediaInputs inputs,
    List<DiveProfilePoint> profile,
    Map<String, SpeciesProfilePositions> positions,
  })
>
_positionsMemo = Expando('speciesProfilePositions');

/// Each sighted species' positions on the profile the chart draws for
/// [dive] (its active source's), by species id. Empty while anything loads.
Map<String, SpeciesProfilePositions> watchSpeciesPositions(
  WidgetRef ref,
  Dive dive,
) {
  final sightings = ref.watch(diveSightingsProvider(dive.id)).value;
  // A dive with no sightings has nothing to place: its media are not read.
  if (sightings == null || sightings.isEmpty) return const {};
  // Nor does a dive the chart draws no profile for.
  final profile = watchChartProfile(ref, dive);
  if (profile.isEmpty) return const {};
  final inputs = ref.watch(diveSpeciesMediaInputsProvider(dive.id)).value;
  if (inputs == null) return const {};
  final cached = _positionsMemo[sightings];
  // Parts compared, not the record: records have no guaranteed identity,
  // and a rebuilt record over the same lists places nothing new.
  if (cached != null &&
      identical(cached.inputs.media, inputs.media) &&
      identical(cached.inputs.tagsByMedia, inputs.tagsByMedia) &&
      identical(
        cached.inputs.identificationsByMedia,
        inputs.identificationsByMedia,
      ) &&
      identical(cached.profile, profile)) {
    return cached.positions;
  }
  final positions = speciesProfilePositions(
    sightings: sightings,
    media: inputs.media,
    tagsByMedia: inputs.tagsByMedia,
    identificationsByMedia: inputs.identificationsByMedia,
    profile: profile,
  );
  _positionsMemo[sightings] = (
    inputs: inputs,
    profile: profile,
    positions: positions,
  );
  return positions;
}

/// What the chart and the pinned strip draw for the selected species.
@immutable
class SpeciesProfileHighlight {
  const SpeciesProfileHighlight({required this.positions, required this.color});

  final SpeciesProfilePositions positions;

  /// The species' category colour, the same as its row's avatar.
  final Color color;
}

/// The highlight for the species selected on [dive]'s profile, or null when
/// none is selected or the selected one has no position.
SpeciesProfileHighlight? watchSpeciesHighlight(
  WidgetRef ref,
  Dive dive, {
  required Brightness brightness,
}) {
  final speciesId = ref.watch(selectedProfileSpeciesProvider(dive.id));
  if (speciesId == null) return null;
  final positions = watchSpeciesPositions(ref, dive)[speciesId];
  if (positions == null || positions.isEmpty) return null;
  final sightings =
      ref.watch(diveSightingsProvider(dive.id)).value ?? const <Sighting>[];
  final category = sightings
      .where((s) => s.speciesId == speciesId)
      .firstOrNull
      ?.speciesCategory;
  final color = colorForSpeciesCategory(category, brightness);
  // The same object while its positions and colour are: the pinned strip
  // rebuilds its layers only for inputs that are not identical, and it
  // builds on every scroll frame.
  final cached = _highlightMemo[positions];
  if (cached != null && cached.color == color) return cached;
  return _highlightMemo[positions] = SpeciesProfileHighlight(
    positions: positions,
    color: color,
  );
}

final Expando<SpeciesProfileHighlight> _highlightMemo = Expando(
  'speciesProfileHighlight',
);
