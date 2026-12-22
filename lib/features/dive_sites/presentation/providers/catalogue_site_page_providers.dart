import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/features/dive_sites/data/services/catalogue_sea_name.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_nearby.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_site_visibility.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// What a built-in record's page needs beyond the record itself, and the
/// Nearby card the diver's own site page shares with it.

/// The id of the diver's site that stands for the catalogue record
/// [catalogueId], or null when the record is not theirs.
///
/// The site adopted from the record comes first; failing that, one a merge
/// folded a site adopted from it into. Null while the diver's sites load.
///
/// A record that has an owner never shows its built-in page: the page
/// opens the owner's own page instead, and does so again whenever this
/// changes (the site is added from the page, from another screen, or by a
/// sync).
// no-tick: derived from sitesWithCountsProvider, which carries the tick.
final catalogueOwnerSiteIdProvider = Provider.autoDispose
    .family<String?, String>((ref, catalogueId) {
      final sites = ref.watch(sitesWithCountsProvider).value;
      if (sites == null) return null;
      return catalogueOwnerSiteId(
        sites.map((entry) => entry.site),
        catalogueId,
      );
    });

/// How many records of each kind are read to find a built-in record's
/// neighbours: ten times what its page lists, so the list is still full
/// when the diver already has dozens of the nearest.
const _nearbyReadLimit = kCatalogueNearbyRecordLimit * 10;

/// What lies near the catalogue record [catalogueId]: the diver's own
/// sites and other built-in records. Empty for a record the catalogue
/// does not hold, or one without coordinates.
///
/// Every input is watched before anything is awaited. The catalogue is
/// read through its own provider, so a reload of the diver's sites (a
/// dive saved, a site edited) only compares again and reads no catalogue.
// no-tick: the catalogue is local cache data with no change tick, read
// again through siteCatalogueRevisionProvider when an import replaces it;
// the diver's sites it is compared with carry their own tick.
final catalogueNearbyProvider = FutureProvider.autoDispose
    .family<CatalogueNearby, String>((ref, catalogueId) async {
      final (record, candidates, userSites) = await (
        ref.watch(catalogueSiteProvider(catalogueId).future),
        ref.watch(_recordNearbyCandidatesProvider(catalogueId).future),
        ref.watch(sitesWithCountsProvider.future),
      ).wait;
      if (record == null || record.location == null) {
        return CatalogueNearby.empty;
      }
      return catalogueNearby(
        record: record,
        candidates: candidates,
        userSites: userSites,
      );
    });

/// What lies near the diver's own site [siteId], for its Nearby card
/// (issue #5159): their other sites and the built-in records they do not
/// have, as a built-in record's page lists them. Empty, with no catalogue
/// read, for a site without coordinates or one that is not there.
///
/// The site's position is read as its page reads the site, not looked up
/// in the diver's site list, which may leave the site out. Keyed by the id
/// alone, so a new position reloads the card in place: it keeps its rows
/// meanwhile rather than leaving the page and coming back. As for a
/// record, a reload of the diver's sites reads no catalogue.
// no-tick: siteProvider and sitesWithCountsProvider carry the ticks; the
// catalogue is read again through siteCatalogueRevisionProvider when an
// import replaces it.
final siteNearbyProvider = FutureProvider.autoDispose
    .family<CatalogueNearby, String>((ref, siteId) async {
      final (site, candidates, userSites) = await (
        ref.watch(siteProvider(siteId).future),
        ref.watch(_siteNearbyCandidatesProvider(siteId).future),
        ref.watch(sitesWithCountsProvider.future),
      ).wait;
      if (site == null || site.location == null) return CatalogueNearby.empty;
      return siteNearby(
        site: site,
        candidates: candidates,
        userSites: userSites,
      );
    });

/// The catalogue records the Nearby card of the record [catalogueId]
/// picks from. None, with nothing read, for a record without coordinates.
// no-tick: local cache data with no change tick, read again through
// siteCatalogueRevisionProvider when an import replaces the catalogue.
final _recordNearbyCandidatesProvider = FutureProvider.autoDispose
    .family<List<CatalogueSite>, String>((ref, catalogueId) async {
      final read = _candidateReader(ref);
      final record = await ref.watch(catalogueSiteProvider(catalogueId).future);
      return read(record?.location);
    });

/// The catalogue records the Nearby card of the diver's site [siteId]
/// picks from, around its position. None, with nothing read, for a site
/// without coordinates.
// no-tick: siteProvider carries the tick; the catalogue is local cache
// data, read again through siteCatalogueRevisionProvider when an import
// replaces it.
final _siteNearbyCandidatesProvider = FutureProvider.autoDispose
    .family<List<CatalogueSite>, String>((ref, siteId) async {
      final read = _candidateReader(ref);
      final site = await ref.watch(siteProvider(siteId).future);
      return read(site?.location);
    });

/// Reads the catalogue records a Nearby card picks from around a point,
/// for the provider [ref] belongs to: it reads again when an import
/// replaces the catalogue. Called before the provider awaits anything.
///
/// The nearest of each kind, read apart: the card lists dive sites before
/// charted wrecks and reefs, and off Florida or the Solent a single
/// nearest-first read would be hundreds of wrecks before the first dive
/// site. Each read takes more than the card lists, since the rule then
/// leaves out the diver's own.
Future<List<CatalogueSite>> Function(GeoPoint? origin) _candidateReader(
  Ref ref,
) {
  ref.watch(siteCatalogueRevisionProvider);
  final catalogue = ref.watch(siteCatalogueProvider);
  return (origin) async {
    if (origin == null) return const [];
    Future<List<CatalogueSite>> nearest(CatalogueKind kind) => catalogue.near(
      origin,
      radiusMeters: kCatalogueNearbyRadiusMeters,
      limit: _nearbyReadLimit,
      kind: kind,
    );
    final (sites, registers) = await (
      nearest(CatalogueKind.site),
      nearest(CatalogueKind.register),
    ).wait;
    return [...sites, ...registers];
  };
}

/// The sea of the catalogue record [catalogueId] as its page names it: in
/// the diver's place-name language, as the adopted site's would be, else
/// as the catalogue holds it. Null for a record with no sea.
// no-tick: local cache data with no change tick, as catalogueSiteProvider.
final catalogueSeaNameProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, catalogueId) async {
      final record = await ref.watch(catalogueSiteProvider(catalogueId).future);
      if (record == null) return null;
      final language = ref.watch(placeNameLanguageProvider);
      final translated = await catalogueSeaInDiversLanguage(
        record,
        loadSeas: SeaAreaService.load,
        placeNameLanguage: () => language,
      );
      return translated ?? record.bodyOfWater;
    });
