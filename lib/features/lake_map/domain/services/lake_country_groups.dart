import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// The waters of one country in the lake list (issue #6007).
class LakeCountryGroup {
  const LakeCountryGroup({
    required this.code,
    required this.name,
    required this.waters,
  });

  /// ISO 3166-1 alpha-2, as the pack manifest gives it.
  final String code;

  /// The country as the list shows it.
  final String name;

  /// Sorted by name.
  final List<LakeWater> waters;
}

/// [waters] grouped by their country, the groups sorted by the name
/// [nameOf] gives each country code and the waters in each by name. A border
/// lake is in the group of every country it lies in, so a diver finds it
/// under their own.
///
/// Built from the manifest alone, so a country or lake a later pack release
/// adds lands in its group with no change to the app. Two countries that
/// happen to share a shown name stay apart, ordered by code.
List<LakeCountryGroup> groupLakesByCountry(
  Iterable<LakeWater> waters,
  String Function(String code) nameOf,
) {
  final byCode = <String, List<LakeWater>>{};
  for (final water in waters) {
    for (final code in water.countries) {
      (byCode[code] ??= []).add(water);
    }
  }
  final groups = [
    for (final MapEntry(key: code, value: members) in byCode.entries)
      LakeCountryGroup(
        code: code,
        name: nameOf(code),
        waters: List.unmodifiable(
          [...members]..sort((a, b) => compareTextForSort(a.name, b.name)),
        ),
      ),
  ];
  groups.sort((a, b) {
    final byName = compareTextForSort(a.name, b.name);
    return byName != 0 ? byName : a.code.compareTo(b.code);
  });
  return List.unmodifiable(groups);
}
