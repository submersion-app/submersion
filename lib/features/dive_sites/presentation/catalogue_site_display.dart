import 'package:submersion/features/dive_sites/domain/services/catalogue_site_mapping.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/utils/area_place_name.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How a built-in catalogue site is put into words on screen: in the site
/// picker's rows, on the details card and on the map.

/// Where a built-in record's own page is. A record that is already one of
/// the diver's sites opens that site's page from there.
///
/// The id is one path segment whatever it holds. Every id is path-safe
/// today, but ids come from the catalogue file, and a later source's need
/// not be.
String catalogueSitePath(String catalogueId) =>
    '/sites/catalogue/${Uri.encodeComponent(catalogueId)}';

/// A catalogue depth of [meters] in the diver's unit: whole, as a chart
/// gives one, except a depth that would round to zero, which keeps a
/// decimal. A wreck charted at 0.3 m is not at "0m".
String catalogueDepth(UnitFormatter units, double meters) => units.formatDepth(
  meters,
  decimals: units.convertDepth(meters).abs() < 0.5 ? 1 : 0,
);

/// The site's depth in the diver's unit: a range when it has both ends, the
/// one depth it has otherwise, null with none.
String? catalogueDepthRange(CatalogueSite site, UnitFormatter units) {
  final min = site.minDepth;
  final max = site.maxDepth;
  if (min != null && max != null) {
    return '${catalogueDepth(units, min)}–${catalogueDepth(units, max)}';
  }
  final only = max ?? min;
  return only == null ? null : catalogueDepth(units, only);
}

/// The one place name that best says where the site is: its island, else
/// its region, else its country.
String? cataloguePlace(CatalogueSite site) => areaPlaceName(
  island: site.island,
  region: site.region,
  country: site.country,
);

/// Every place part the site has, most local first, each once.
String catalogueLocationLine(CatalogueSite site) {
  final parts = <String>[];
  for (final part in [site.locality, site.island, site.region, site.country]) {
    final trimmed = part?.trim() ?? '';
    if (trimmed.isNotEmpty && !parts.contains(trimmed)) parts.add(trimmed);
  }
  return parts.join(', ');
}

/// The site's types by their translated names.
List<String> catalogueTypeNames(CatalogueSite site, AppLocalizations l10n) => [
  for (final id in site.typeIds) ?builtInSiteTypeName(l10n, id),
];

/// The site's entry methods by their translated names.
List<String> catalogueEntryNames(CatalogueSite site, AppLocalizations l10n) => [
  for (final method in site.entryMethods) method.localizedName(l10n),
];

/// One line for a list row: place, entry, depth and types, leaving out
/// whatever the site lacks. Empty for a site that has only a name.
String catalogueSiteSummary(
  CatalogueSite site,
  UnitFormatter units,
  AppLocalizations l10n,
) => [
  cataloguePlace(site),
  catalogueEntryNames(site, l10n).join(', '),
  catalogueDepthRange(site, units),
  catalogueTypeNames(site, l10n).join(', '),
].whereType<String>().where((part) => part.isNotEmpty).join(' · ');

/// A catalogue site's website as a link that is safe to open, or null.
///
/// The value comes from a source anyone can edit (an OpenStreetMap tag),
/// and it is opened from a button labelled "Website": only a web address
/// qualifies. A phone number, a mail address or another app's own scheme
/// would open something else behind that label.
Uri? catalogueWebsiteUri(String? raw) => switch (catalogueWebsiteText(raw)) {
  final String text => Uri.parse(text),
  null => null,
};

/// What kind of record a built-in site is, in words: a dive site, or a
/// charted wreck or reef. A register record typed as a wreck (a ship sunk
/// as a reef among them) is a wreck; any other is a reef.
String catalogueKindLabel(CatalogueSite site, AppLocalizations l10n) =>
    switch (site.kind) {
      CatalogueKind.site => l10n.diveSites_builtInPage_kindDiveSite,
      CatalogueKind.register =>
        site.typeIds.contains('wreck')
            ? l10n.diveSites_builtInPage_kindWreck
            : l10n.diveSites_builtInPage_kindReef,
    };

/// Endings of an address that is a data file to download, not a page to
/// read.
const _dataFileEndings = [
  '.kml',
  '.kmz',
  '.zip',
  '.csv',
  '.json',
  '.geojson',
  '.xml',
  '.gpx',
];

/// The page a built-in record's "Source" link opens, or null for none.
///
/// A record's `sourceRef` is the record's own page for some sources and
/// the whole dataset's for most. It is not offered when it is not a web
/// address ([catalogueWebsiteUri]), when it is the same address as the
/// [source]'s licence link beside it, or when it is a data file: a button
/// labelled "Source" should open something to read.
Uri? catalogueSourceLinkUri(CatalogueSite site, CatalogueSource? source) {
  final uri = catalogueWebsiteUri(site.sourceRef);
  if (uri == null) return null;
  if (uri == catalogueWebsiteUri(source?.licenceUrl)) return null;
  final path = uri.path.toLowerCase();
  if (_dataFileEndings.any(path.endsWith)) return null;
  return uri;
}
