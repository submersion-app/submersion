import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';

/// The numbers on the Species list's chips (issue #5905). Each is how many
/// species tapping its chip would show, given whatever else is on. Groups
/// (issue #5692) are shown but never counted.
class SpeciesChipCounts {
  const SpeciesChipCounts({
    required this.all,
    required this.byCategory,
    required this.withoutPhoto,
    this.groupOnlyCategories = const {},
  });

  /// What All would show.
  final int all;

  /// What each category's chip would show. A category with none is absent.
  final Map<SpeciesCategory, int> byCategory;

  /// The categories whose chip would show groups and no species, so it has
  /// something to show and no number.
  final Set<SpeciesCategory> groupOnlyCategories;

  /// What Without photo would show.
  final int withoutPhoto;
}

/// Counts [entries] for the chips, with [category] selected and the
/// without-photo filter at [noPhotoOnly].
///
/// A chip ignores the filter it sets and follows the other: All and the
/// categories follow [noPhotoOnly] and ignore [category]; Without photo
/// follows [category] and ignores [noPhotoOnly]. [hasPicture] is passed in
/// because pictures are known to the page, not to the entries.
SpeciesChipCounts countSpeciesChips(
  List<SeenSpecies> entries, {
  required SpeciesCategory? category,
  required bool noPhotoOnly,
  required bool Function(SeenSpecies entry) hasPicture,
}) {
  var all = 0;
  var withoutPhoto = 0;
  final byCategory = <SpeciesCategory, int>{};
  final withGroups = <SpeciesCategory>{};
  for (final entry in entries) {
    final pictured = hasPicture(entry);
    final entryCategory = entry.species.category;
    if (entry.species.isGroup) {
      if (!noPhotoOnly || !pictured) withGroups.add(entryCategory);
      continue;
    }
    if (!noPhotoOnly || !pictured) {
      all++;
      byCategory[entryCategory] = (byCategory[entryCategory] ?? 0) + 1;
    }
    if (!pictured && (category == null || entryCategory == category)) {
      withoutPhoto++;
    }
  }
  return SpeciesChipCounts(
    all: all,
    byCategory: Map.unmodifiable(byCategory),
    withoutPhoto: withoutPhoto,
    groupOnlyCategories: Set.unmodifiable(
      withGroups.difference(byCategory.keys.toSet()),
    ),
  );
}
