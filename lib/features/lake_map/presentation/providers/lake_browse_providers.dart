import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_country_groups.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';

/// How many lakes the lake pack holds, for the chip of the site catalogue
/// browser's lakes section; null until the pack is known, and with none.
///
/// From the coverage this device already knows, and nothing else: the chip
/// shows on every section, and a diver browsing dive sites has not asked
/// for the lakes. The lakes section itself fetches the pack.
final lakeCatalogueCountProvider = Provider.autoDispose<int?>((ref) {
  final waters = ref.watch(lakeLocatorProvider).value?.manifest.waters;
  return waters == null || waters.isEmpty ? null : waters.length;
});

/// The lake pack's lakes by country, the countries named in a language
/// (a language code). Kept while a lake list is on screen, so the pack's
/// thousands of lakes are grouped and sorted once, not on every keystroke.
final lakeCountryGroupsProvider = Provider.autoDispose
    .family<List<LakeCountryGroup>, String>((ref, language) {
      final waters =
          ref.watch(lakeScreenManifestProvider).value?.waters ??
          const <LakeWater>[];
      return groupLakesByCountry(
        waters,
        (code) => lakeCountryName(code, language),
      );
    });

/// The lakes of the coverage this device already knows, by country: what
/// a search of the whole catalogue looks through. Reading it fetches
/// nothing, unlike [lakeCountryGroupsProvider].
final _knownLakeCountryGroupsProvider = Provider.autoDispose
    .family<List<LakeCountryGroup>, String>((ref, language) {
      final waters =
          ref.watch(lakeLocatorProvider).value?.manifest.waters ??
          const <LakeWater>[];
      return groupLakesByCountry(
        waters,
        (code) => lakeCountryName(code, language),
      );
    });

/// The shortest text read as a country's name: anything shorter is a
/// country code at most ("ch", "che"), and far more often the start of a
/// lake's name being typed.
const int _minCountryNameLength = 4;

/// The country a search names in any language, as the search of the
/// catalogue's records beside this one reads it ("Schweiz", "Suisse"): the
/// lake groups are named in the app's language only.
Set<String> _countriesNamed(String words) =>
    words.trim().length < _minCountryNameLength
    ? const {}
    : {?countryCodeFor(words)};

/// The lakes a search of the site catalogue finds, by name: the lakes that
/// hold every word in their name or their country's name, and every lake
/// of a country the words name in any language, each once however many
/// countries it lies in.
///
/// Among the lakes this device already knows, and nothing more: a diver
/// searching for a dive site has not asked for the lake pack, and a search
/// must not fetch it. None until the pack is known.
final lakeCatalogueMatchesProvider = Provider.autoDispose
    .family<List<LakeWater>, ({String words, String language})>((ref, key) {
      final found = searchLakeGroups(
        ref.watch(_knownLakeCountryGroupsProvider(key.language)),
        key.words,
        countryCodes: _countriesNamed(key.words),
      );
      final byId = <String, LakeWater>{
        for (final group in found)
          for (final water in group.waters) water.id: water,
      };
      return byId.values.toList()
        ..sort((a, b) => compareTextForSort(a.name, b.name));
    });

/// How many sites [lakeSiteCountsProvider] asks the lake pack about before
/// it lets the app draw a frame.
const int kLakeSiteCountBatch = 250;

/// How many of the diver's located dive sites lie in each lake, by lake
/// id; a lake with none is absent. One pass over the sites, each asked of
/// the lake pack once, so a list of lakes looks its rows up and locates
/// nothing.
final lakeSiteCountsProvider = FutureProvider.autoDispose<Map<String, int>>((
  ref,
) async {
  // Both watched before anything is awaited.
  final located = ref.watch(lakeLocatorProvider.future);
  final listed = ref.watch(sitesProvider.future);
  final locator = await located;
  if (locator == null) return const {};
  final counts = <String, int>{};
  var asked = 0;
  for (final site in await listed) {
    final location = site.location;
    if (location == null) continue;
    // Each ask walks every lake of the pack, and a diver can have
    // thousands of sites: the pass stops between batches, so the list
    // that waits for it keeps drawing.
    if (asked > 0 && asked % kLakeSiteCountBatch == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    asked++;
    final water = locator.waterAt(location);
    if (water != null) counts[water.id] = (counts[water.id] ?? 0) + 1;
  }
  return counts;
});

/// How many of a country's lakes are on the device: kept offline (current
/// or an older copy), and apart from those, downloading or stopped.
typedef LakeCountryOffline = ({int offline, int unfinished});

/// The ids of the lakes that lie in a country.
final _lakeCountryIdsProvider = Provider.autoDispose
    .family<Set<String>, String>((ref, code) {
      final waters =
          ref.watch(lakeScreenManifestProvider).value?.waters ??
          const <LakeWater>[];
      return {
        for (final water in waters)
          if (water.countries.contains(code)) water.id,
      };
    });

/// [LakeCountryOffline] of a country, by its code. A download's progress
/// changes it only when a lake starts or finishes.
final lakeCountryOfflineProvider = Provider.autoDispose
    .family<LakeCountryOffline, String>((ref, code) {
      final ids = ref.watch(_lakeCountryIdsProvider(code));
      final offline = ref.watch(lakeOfflineLakesProvider).value ?? const {};
      final partial = ref.watch(lakePartialDownloadsProvider).value ?? const {};
      // Running, or stopped and to be resumed or removed: the lakes whose
      // own row shows a progress.
      final unfinished = ref.watch(
        lakeDownloadsProvider.select(
          (running) => ids
              .where(
                (id) =>
                    running.containsKey(id) ||
                    (partial.containsKey(id) && !offline.containsKey(id)),
              )
              .length,
        ),
      );
      return (
        offline: ids.where(offline.containsKey).length,
        unfinished: unfinished,
      );
    });
