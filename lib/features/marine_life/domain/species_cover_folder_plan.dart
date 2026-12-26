import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_file_matcher.dart';

/// One species a folder of pictures names (issue #5694).
class FolderCoverRow {
  const FolderCoverRow({
    required this.species,
    required this.files,
    required this.chosen,
    required this.ticked,
    this.current,
  });

  final Species species;

  /// Every file naming the species, by file name.
  final List<String> files;

  /// The one of [files] that would become the cover.
  final String chosen;

  /// Whether confirming sets this cover.
  final bool ticked;

  /// The picture that stands for the species now. Null when it has none, or
  /// when that could not be read.
  final SpeciesPicture? current;

  FolderCoverRow copyWith({String? chosen, bool? ticked}) => FolderCoverRow(
    species: species,
    files: files,
    chosen: chosen ?? this.chosen,
    ticked: ticked ?? this.ticked,
    current: current,
  );
}

/// What a folder of pictures would set, for the diver to look over before
/// anything is written.
class FolderCoverPlan {
  const FolderCoverPlan({
    required this.ready,
    required this.covered,
    required this.unmatched,
  });

  /// Species with no picture known, by scientific name.
  final List<FolderCoverRow> ready;

  /// Species that have a picture already, by scientific name.
  final List<FolderCoverRow> covered;

  /// Photos whose names hold no scientific name.
  final List<String> unmatched;

  Iterable<FolderCoverRow> get rows => ready.followedBy(covered);

  int get photoCount =>
      rows.fold(unmatched.length, (sum, row) => sum + row.files.length);

  int get tickedCount => rows.where((row) => row.ticked).length;

  /// This plan with [change] made to the row of [speciesId].
  FolderCoverPlan updating(
    String speciesId,
    FolderCoverRow Function(FolderCoverRow row) change,
  ) => _mapping((row) => row.species.id == speciesId ? change(row) : row);

  /// This plan with every row of one section ticked or unticked.
  FolderCoverPlan tickingSection({
    required bool covered,
    required bool ticked,
  }) {
    final section = covered ? this.covered : ready;
    final ids = {for (final row in section) row.species.id};
    return _mapping(
      (row) =>
          ids.contains(row.species.id) ? row.copyWith(ticked: ticked) : row,
    );
  }

  FolderCoverPlan _mapping(FolderCoverRow Function(FolderCoverRow) change) =>
      FolderCoverPlan(
        ready: [for (final row in ready) change(row)],
        covered: [for (final row in covered) change(row)],
        unmatched: unmatched,
      );
}

/// Lays [matches] out for review. A species starts ticked only when it is
/// known to have no picture of any kind, so confirming at once replaces
/// nothing. With [picturesComplete] false a species missing from [pictures]
/// may still have one, and starts unticked.
FolderCoverPlan buildFolderCoverPlan({
  required SpeciesFileMatches matches,
  required List<Species> species,
  required Map<String, SpeciesPicture> pictures,
  required bool picturesComplete,
}) {
  final ready = <FolderCoverRow>[];
  final covered = <FolderCoverRow>[];
  final matched = [
    for (final s in species)
      if (matches.filesBySpecies.containsKey(s.id)) s,
  ]..sort(_byScientificName);
  for (final s in matched) {
    final files = matches.filesBySpecies[s.id]!;
    final picture = pictures[s.id];
    final current = picture is NoPicture ? null : picture;
    (current == null ? ready : covered).add(
      FolderCoverRow(
        species: s,
        files: files,
        chosen: files.first,
        ticked: current == null && (picturesComplete || picture is NoPicture),
        current: current,
      ),
    );
  }
  return FolderCoverPlan(
    ready: ready,
    covered: covered,
    unmatched: matches.unmatched,
  );
}

int _byScientificName(Species a, Species b) =>
    compareTextForSort(a.scientificName ?? '', b.scientificName ?? '');
