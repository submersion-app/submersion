import 'dart:async';

import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/services/catalogue_sea_name.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_site_mapping.dart';

const _log = LoggerService('CatalogueAdoption');

/// What adopting a catalogue site came to: the diver's site, and whether
/// this call made it.
///
/// [created] is false when the diver already had the site. Callers run the
/// diver's "after creating by hand" rules only on a site that was created:
/// re-running them on a site the diver has since edited would undo that.
class CatalogueAdoption {
  const CatalogueAdoption({required this.site, required this.created});

  final DiveSite site;
  final bool created;
}

/// Makes one of the diver's sites from a built-in catalogue record.
///
/// The one path every screen that offers built-in sites goes through: the
/// site picker, GPS matching, a record's own page and the map. So a site
/// adopted anywhere carries the same details and the same link.
class CatalogueAdoptionService {
  CatalogueAdoptionService({
    required SiteRepository siteRepository,
    this.fetchElevation,
    this.loadSeas,
    this.placeNameLanguage,
    this.catalogueDate,
  }) : _siteRepository = siteRepository;

  final SiteRepository _siteRepository;

  /// Altitude for a point, or null when unknown. Absent in tests and
  /// wherever the caller fills altitudes itself.
  final Future<double?> Function(GeoPoint point)? fetchElevation;

  /// The sea table, or null when it cannot be read. With
  /// [placeNameLanguage], an adopted site's sea is named in the diver's
  /// place-name language. Absent in tests that are not about that.
  final Future<SeaAreaIndex?> Function()? loadSeas;

  /// The diver's place-name language code, read when a site is adopted.
  final String Function()? placeNameLanguage;

  /// The date of the site catalogue the record was read from (issue
  /// #5218). An adopted site remembers what its record said, dated by it,
  /// so a later correction of the catalogue is offered; with no date it
  /// remembers nothing and the catch-up seeds it.
  final Future<DateTime?> Function()? catalogueDate;

  /// Adoptions under way, by diver and catalogue id. "Has the diver this
  /// site?" and "create it" are two steps, so two callers asking at once
  /// (the map and the picker, two taps on two screens) would both create
  /// it; the second waits for the first here instead.
  final Map<String, Future<CatalogueAdoption>> _inFlight = {};

  /// The diver's site for [site], creating it if they have none.
  ///
  /// A diver who already adopted this record gets that site back, so a
  /// second tap, or a stale list, never makes a second site. Two devices
  /// that each adopt the same record before they sync still end with two
  /// sites: nothing local can see the other device's write.
  ///
  /// With [fillAltitude], a new site's altitude is then looked up in the
  /// background: the returned site does not wait for it, and a failed
  /// lookup leaves the altitude empty. Pass false from inside a
  /// transaction, where the caller fills altitudes after it commits.
  Future<CatalogueAdoption> adopt(
    CatalogueSite site, {
    required String? diverId,
    bool fillAltitude = true,
  }) async {
    final key = '${diverId ?? ''}|${site.id}';
    final running = _inFlight[key];
    if (running != null) {
      // The other caller is the one that creates it.
      final first = await running;
      return CatalogueAdoption(site: first.site, created: false);
    }
    final adoption = _adopt(site, diverId: diverId, fillAltitude: fillAltitude);
    _inFlight[key] = adoption;
    try {
      return await adoption;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<CatalogueAdoption> _adopt(
    CatalogueSite site, {
    required String? diverId,
    required bool fillAltitude,
  }) async {
    final existing = await _siteRepository.getSiteByCatalogueId(
      site.id,
      diverId: diverId,
    );
    if (existing != null) {
      return CatalogueAdoption(site: existing, created: false);
    }

    final sea = await catalogueSeaInDiversLanguage(
      site,
      loadSeas: loadSeas,
      placeNameLanguage: placeNameLanguage,
    );
    final date = await catalogueDate?.call();
    final created = await _siteRepository.createSite(
      catalogueSiteToDiveSite(site, diverId: diverId).copyWith(
        bodyOfWater: sea,
        catalogueAnswers: date == null
            ? null
            : SiteCatalogueAnswers.empty.withSeen(
                site.id,
                date,
                siteCatalogueSeenValues(site, bodyOfWaterShown: sea),
              ),
      ),
      classification: catalogueSiteClassification(site),
    );
    _log.info('Adopted catalogue site ${site.id} as ${created.id}');

    final location = created.location;
    final fetch = fetchElevation;
    if (fillAltitude && location != null && fetch != null) {
      unawaited(_fillAltitude(created.id, location, fetch));
    }
    return CatalogueAdoption(site: created, created: true);
  }

  Future<void> _fillAltitude(
    String siteId,
    GeoPoint location,
    Future<double?> Function(GeoPoint point) fetch,
  ) async {
    try {
      final meters = await fetch(location);
      if (meters != null) {
        await _siteRepository.updateSiteAltitude(siteId, meters);
      }
    } catch (error, stackTrace) {
      _log.warning(
        'Altitude lookup failed for adopted site $siteId',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
