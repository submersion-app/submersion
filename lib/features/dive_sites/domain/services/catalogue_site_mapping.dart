import 'package:submersion/core/util/web_link.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_classification.dart';

/// The diver's site a built-in catalogue record becomes when it is adopted.
///
/// Carries every detail the record holds and its id as the link back.
/// Nothing is written into the fields the diver owns: no "imported from"
/// note, and the record's loose descriptive tags (drift, sharks) stay in
/// the catalogue. Rating, access notes, exit methods and altitude are left
/// for the diver (altitude is then filled from the elevation service).
///
/// The id is empty: the repository assigns one.
DiveSite catalogueSiteToDiveSite(CatalogueSite site, {String? diverId}) =>
    DiveSite(
      id: '',
      diverId: diverId,
      name: site.name,
      description: site.description ?? '',
      location: site.location,
      minDepth: site.minDepth,
      maxDepth: site.maxDepth,
      difficulty: site.difficulty,
      waterType: site.waterType,
      country: site.country,
      countryCode: site.countryCode,
      region: site.region,
      city: site.locality,
      island: site.island,
      bodyOfWater: site.bodyOfWater,
      hazards: site.hazards,
      entryMethods: site.entryMethods,
      website: catalogueWebsiteText(site.website),
      catalogueId: site.id,
    );

/// Domains whose pages are gone, though source tags still name them
/// (issue #5300: dive-links.com answers 404 and is for sale). A record's
/// website on one of these, or on a subdomain of one, is treated as none,
/// so it is never shown, adopted or offered, whatever catalogue the diver
/// has installed. The catalogue drops them at build time too.
const deadCatalogueWebsiteDomains = {'dive-links.com'};

/// Whether [host] is a dead domain or under one. A trailing dot (the
/// absolute form, `www.dive-links.com.`) names the same host.
bool _onDeadDomain(String host) {
  final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
  return deadCatalogueWebsiteDomains.any(
    (domain) => name == domain || name.endsWith('.$domain'),
  );
}

/// A catalogue record's website as a site stores it (issue #5073): the
/// trimmed text when it is a web address, else null. The value comes from
/// a source anyone can edit, so a phone number or another app's scheme in
/// the tag never becomes the site's website. It must name its scheme, and
/// pass the same check the site's contact card opens it with, so the text
/// shown and the host a tap opens always agree. A website on a dead domain
/// ([deadCatalogueWebsiteDomains]) is null too.
String? catalogueWebsiteText(String? raw) {
  final text = raw?.trim() ?? '';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  if (_onDeadDomain(uri.host)) return null;
  if (parseWebLink(text) == null) return null;
  return text;
}

/// The site types an adopted [site] starts with.
SiteClassification catalogueSiteClassification(CatalogueSite site) =>
    SiteClassification(typeIds: site.typeIds);
