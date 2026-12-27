import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How many records of a kind the catalogue holds.
// no-tick: local cache data with no change tick; refetched through
// siteCatalogueRevisionProvider when an import replaces the catalogue.
final catalogueSectionCountProvider = FutureProvider.autoDispose
    .family<int, CatalogueKind>((ref, kind) {
      ref.watch(siteCatalogueRevisionProvider);
      return ref.watch(siteCatalogueBrowseProvider).count(kind);
    });

/// The countries holding records of a kind, in the catalogue's order.
// no-tick: local cache data with no change tick; refetched through
// siteCatalogueRevisionProvider when an import replaces the catalogue.
final catalogueCountriesProvider = FutureProvider.autoDispose
    .family<List<CatalogueCountryCount>, CatalogueKind>((ref, kind) {
      ref.watch(siteCatalogueRevisionProvider);
      return ref.watch(siteCatalogueBrowseProvider).countries(kind);
    });

/// The section the browser shows for [address]: the one it names, except
/// that the lakes are the dive sites where the lake map cannot be drawn.
CatalogueSection catalogueShownSection(
  WidgetRef ref,
  SiteCatalogueAddress address,
) =>
    address.section == CatalogueSection.lakes &&
        !ref.watch(lakeMapUsableProvider)
    ? CatalogueSection.sites
    : address.section;

/// A section's name.
String catalogueSectionLabel(AppLocalizations l10n, CatalogueSection section) =>
    switch (section) {
      CatalogueSection.sites => l10n.siteCatalogue_section_sites,
      CatalogueSection.wrecks => l10n.siteCatalogue_section_wrecks,
      CatalogueSection.lakes => l10n.siteCatalogue_section_lakes,
    };

/// The name a country is listed under: in the app's language where it is
/// known, else as the catalogue names it, else its code. "Other" for the
/// records with no country.
String catalogueCountryLabel(
  BuildContext context,
  CatalogueCountryCount country,
) => catalogueCountryName(context, country.code, fallback: country.name);

/// [catalogueCountryLabel] for a bare code.
String catalogueCountryName(
  BuildContext context,
  String code, {
  String? fallback,
}) {
  if (code == kCatalogueOther) return context.l10n.siteCatalogue_other;
  final language = Localizations.localeOf(context).languageCode;
  final name = lakeCountryName(code, language);
  return name == code ? fallback ?? code : name;
}

/// [countries] by the name each is listed under, ignoring case and
/// accents, the records with no country last.
List<CatalogueCountryCount> catalogueCountriesByName(
  BuildContext context,
  List<CatalogueCountryCount> countries,
) {
  final names = {
    for (final country in countries)
      country.code: normalize(catalogueCountryLabel(context, country)),
  };
  return [...countries]..sort((a, b) {
    if (a.code == kCatalogueOther) return b.code == kCatalogueOther ? 0 : 1;
    if (b.code == kCatalogueOther) return -1;
    final byName = names[a.code]!.compareTo(names[b.code]!);
    return byName != 0 ? byName : a.code.compareTo(b.code);
  });
}

/// A country lists its regions only when it holds more records than this:
/// a short list is quicker to read than to drill into.
const kCatalogueRegionThreshold = 50;

/// Whether a country of [countryCount] records shows its [regions] before
/// its records: it has more than [kCatalogueRegionThreshold] of them, and
/// at least one names a region.
bool catalogueShowsRegions(
  int countryCount,
  List<CatalogueRegionCount> regions,
) =>
    countryCount > kCatalogueRegionThreshold &&
    regions.any((region) => region.region != null);

/// The regions of a country holding records of a kind.
// no-tick: local cache data with no change tick; refetched through
// siteCatalogueRevisionProvider when an import replaces the catalogue.
final catalogueRegionsProvider = FutureProvider.autoDispose
    .family<List<CatalogueRegionCount>, ({CatalogueKind kind, String country})>(
      (ref, key) {
        ref.watch(siteCatalogueRevisionProvider);
        return ref
            .watch(siteCatalogueBrowseProvider)
            .regions(key.kind, key.country);
      },
    );

/// The records of a scope, narrowed by words.
// no-tick: local cache data with no change tick; refetched through
// siteCatalogueRevisionProvider when an import replaces the catalogue.
final catalogueRecordsProvider = FutureProvider.autoDispose
    .family<
      List<CatalogueBrowseRecord>,
      ({CatalogueBrowseScope scope, String words})
    >((ref, key) {
      ref.watch(siteCatalogueRevisionProvider);
      return ref
          .watch(siteCatalogueBrowseProvider)
          .records(key.scope, words: key.words);
    });

/// The catalogue records the diver has, each with the id of the site of
/// theirs that stands for it. Built once per change of the diver's sites,
/// so a list of thousands of rows looks each one up and scans nothing.
// no-tick: derived from sitesWithCountsProvider, which carries the tick.
final catalogueOwnedRecordsProvider = Provider.autoDispose<Map<String, String>>(
  (ref) => catalogueOwnedRecords(
    (ref.watch(sitesWithCountsProvider).value ?? const []).map(
      (entry) => entry.site,
    ),
  ),
);

/// Every catalogue record [userSites] claim, with the claiming site's id,
/// by `catalogueOwnerSiteId`'s rule: the site adopted from a record owns
/// it before one that took it over in a merge.
Map<String, String> catalogueOwnedRecords(Iterable<DiveSite> userSites) {
  final owned = <String, String>{};
  for (final site in userSites) {
    for (final id in site.catalogueAnswers.also) {
      owned.putIfAbsent(id, () => site.id);
    }
  }
  for (final site in userSites) {
    if (site.catalogueId case final id?) owned[id] = site.id;
  }
  return owned;
}
