import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/performance/perf_timer.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_parent_links.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_sites/data/mappers/dive_site_row_mapper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_catalogue_claims.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_children.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_links.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_sea_search.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_classification.dart';
import 'package:submersion/features/dive_sites/domain/site_dive_type_ids_codec.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as domain;
import 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_merge_claims.dart';
import 'package:submersion/features/dive_sites/domain/services/site_country_code.dart';
import 'package:submersion/features/dive_sites/domain/services/site_location_merge.dart';
import 'package:submersion/features/dive_sites/domain/services/water_type_suggestion.dart';
import 'package:submersion/features/divers/data/repositories/item_shares_repository.dart';
import 'package:submersion/features/divers/data/repositories/profile_hides_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_restore.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_dive_links.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';

export 'package:submersion/features/dive_sites/data/repositories/site_links.dart'
    show SiteLinks, SiteUsage;

// Re-exported so the many existing `site_repository_impl.dart` importers of
// SiteWithDiveCount keep compiling after the class moved to the domain layer.
export 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';

class SiteRepository {
  /// Injectable seams mirror [DiveRepository]: tests hand in a coordinator
  /// over an in-memory queue, production builds the default. A redirecting
  /// GENERATIVE constructor (not a factory) so existing test fakes that
  /// `extends SiteRepository` keep their implicit super() call.
  SiteRepository({
    MediaRepository? mediaRepository,
    MediaDeletionCoordinator? mediaDeletionCoordinator,
    Future<SeaAreaIndex?> Function()? seaAreas,
  }) : this._(
         mediaRepository ?? MediaRepository(),
         mediaDeletionCoordinator,
         seaAreas ?? SeaAreaService.load,
       );

  SiteRepository._(
    this._mediaRepository,
    MediaDeletionCoordinator? coordinator,
    this._seaAreas,
  ) : _mediaDeletionCoordinator =
          coordinator ??
          MediaDeletionCoordinator(
            mediaRepository: _mediaRepository,
            queue: () => MediaTransferQueueRepository(),
            // No worker kick from the data layer (provider cycles): queued
            // intents drain on the next connectivity event, app start, or
            // any other kick; the Verify Library sweep is the backstop.
          );

  final MediaRepository _mediaRepository;
  final MediaDeletionCoordinator _mediaDeletionCoordinator;

  /// The sea table, for a search that names a sea (#4990).
  final Future<SeaAreaIndex?> Function() _seaAreas;
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final LibraryEditStamper _libraryStamper = LibraryEditStamper();
  final SiteClassificationRepository _classification =
      SiteClassificationRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(SiteRepository);

  /// Writes [classification] for [siteId] inside the caller's transaction;
  /// the caller notifies sync once afterwards. A null classification writes
  /// nothing (issue #1765).
  Future<void> _writeClassification(
    String siteId,
    SiteClassification? classification,
  ) async {
    if (classification == null) return;
    await _classification.replaceTypes(
      siteId,
      classification.typeIds,
      notify: false,
    );
    await _classification.replaceTags(
      siteId,
      classification.tagIds,
      notify: false,
    );
  }

  /// Get all sites ordered by name, or only those of [ids] when named.
  Future<List<domain.DiveSite>> getAllSites({
    String? diverId,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      return await PerfTimer.measure('getAllSites', () async {
        final query = _db.select(_db.diveSites)
          ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);
        if (ids != null) query.where((t) => t.id.isIn(ids));

        VisibilityFilter.applyToDiveSites(_db, query, diverId);

        final rows = await query.get();
        return sortedByText(rows, (r) => r.name).map(_mapRowToSite).toList();
      });
    } catch (e, stackTrace) {
      _log.error('Failed to get all sites', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Emits whenever the `dive_sites` table, or a profile's hidden or shared
  /// sites, change, so list providers refresh after a sync or any other
  /// write (a hide or a share changes which sites a profile sees, issues
  /// #2594, #2151).
  Stream<void> watchSitesChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.diveSites),
      TableUpdateQuery.onTable(_db.siteHides),
      TableUpdateQuery.onTable(_db.siteShares),
    ]),
  );

  /// Get a single site by ID
  Future<domain.DiveSite?> getSiteById(String id) async {
    try {
      final query = _db.select(_db.diveSites)..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      return row != null ? _mapRowToSite(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The site of [diverId] that claims the built-in catalogue record
  /// [catalogueId], or null: the one adopted from it, or one that stands
  /// for it since a merge. See [SiteCatalogueClaims.claimant].
  Future<domain.DiveSite?> getSiteByCatalogueId(
    String catalogueId, {
    String? diverId,
  }) async {
    try {
      return await SiteCatalogueClaims(
        _db,
      ).claimant(catalogueId, diverId: diverId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site by catalogue id: $catalogueId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a new site. A [classification] (issue #1765) is written in the
  /// same transaction, so a failure leaves neither the row nor its links.
  Future<domain.DiveSite> createSite(
    domain.DiveSite site, {
    SiteClassification? classification,
  }) async {
    try {
      _log.info('Creating site: ${site.name}');
      final id = site.id.isEmpty ? _uuid.v4() : site.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        await _db
            .into(_db.diveSites)
            .insert(
              DiveSitesCompanion(
                id: Value(id),
                diverId: Value(site.diverId),
                name: Value(site.name),
                description: Value(site.description),
                latitude: Value(site.location?.latitude),
                longitude: Value(site.location?.longitude),
                minDepth: Value(site.minDepth),
                maxDepth: Value(site.maxDepth),
                difficulty: Value(site.difficulty?.name),
                waterType: Value(site.waterType?.name),
                country: Value(site.country),
                countryCode: Value(reconciledCountryCode(site)),
                region: Value(site.region),
                city: Value(site.city),
                island: Value(site.island),
                bodyOfWater: Value(site.bodyOfWater),
                rating: Value(site.rating),
                notes: Value(site.notes),
                hazards: Value(site.hazards),
                accessNotes: Value(site.accessNotes),
                mooringNumber: Value(site.mooringNumber),
                parkingInfo: Value(site.parkingInfo),
                address: Value(_textOrNull(site.address)),
                phone: Value(_textOrNull(site.phone)),
                email: Value(_textOrNull(site.email)),
                website: Value(_textOrNull(site.website)),
                openingHours: Value(encodeOpeningHours(site.openingHours)),
                altitude: Value(site.altitude),
                entryMethod: Value(encodeEntryMethods(site.entryMethods)),
                exitMethod: Value(encodeEntryMethods(site.exitMethods)),
                shoreBearingDeg: Value(site.shoreBearingDeg),
                diveTypeIds: Value(encodeSiteDiveTypeIds(site.diveTypeIds)),
                isShared: Value(site.isShared),
                sharedLibraryId: Value(site.sharedLibraryId),
                catalogueId: Value(site.catalogueId),
                catalogueAnswers: Value(
                  site.catalogueAnswers
                      .withSeenOnlyFor(site.catalogueId)
                      .encode(),
                ),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );

        await _syncRepository.markRecordPending(
          entityType: 'diveSites',
          recordId: id,
          localUpdatedAt: now,
        );
        await _writeClassification(id, classification);
      });
      SyncEventBus.notifyLocalChange();

      _log.info('Created site with id: $id');
      return site.copyWith(id: id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create site: ${site.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update an existing site. With a [classification] (issue #1765) the
  /// site's types and tags become exactly those, in the same transaction.
  /// Without one the junctions are never touched: several callers pass a
  /// partially loaded site (#1187), and none of them may clear its types or
  /// tags.
  ///
  /// [stampLibrary] false leaves a library site's edit stamp to the caller
  /// ([stampLibraryEdit]): an editing sitting writes the site inside its own
  /// transaction, and stamps only once that has committed, since the stamp
  /// goes to the shared library store, which a rollback would not undo.
  Future<void> updateSite(
    domain.DiveSite site, {
    SiteClassification? classification,
    String? actingDiverId,
    bool stampLibrary = true,
  }) => _writeSiteUpdate(
    site,
    classification: classification,
    actingDiverId: actingDiverId,
    stampLibrary: stampLibrary,
  );

  /// Records which fields a write changed on a library site, and the
  /// profile's private notes and rating, as [updateSite] does after its own
  /// write (issue #2567): for a write made with `stampLibrary: false`.
  /// [before] is the site as it was, [after] as it is now stored. Does
  /// nothing for a site in no library.
  Future<void> stampLibraryEdit(
    domain.DiveSite before,
    domain.DiveSite after, {
    String? actingDiverId,
  }) async {
    if (!before.isLibrarySite) return;
    await _stampLibraryEdit(
      before,
      after,
      LibraryEditStamper.changedFields(before, after),
      actingDiverId: actingDiverId,
    );
  }

  Future<void> _stampLibraryEdit(
    domain.DiveSite before,
    domain.DiveSite site,
    Set<String> changed, {
    String? actingDiverId,
  }) async {
    await _libraryStamper.stamp(site.id, changed, actingDiverId: actingDiverId);
    // The profile's private notes and rating: never in the library, kept
    // for personal sync to carry to its other devices.
    if (before.notes != site.notes || before.rating != site.rating) {
      await _libraryStamper.keepPrivate(
        site.id,
        notes: site.notes,
        rating: site.rating,
        actingDiverId: actingDiverId,
      );
    }
  }

  /// Update an existing site and, in the same statement, apply importer-only
  /// columns that do not flow through the [domain.DiveSite] entity.
  ///
  /// The UDDF importer's overwrite path needs both halves to land together:
  /// writing the core fields and then patching `waterType`/`bodyOfWater` in a
  /// second statement would leave the row with new core data and stale
  /// metadata if the second write threw. Merging them into one UPDATE makes
  /// the pair atomic without a transaction, and marks the row pending for
  /// sync exactly once.
  ///
  /// Columns set on [metadataPatch] win over the values derived from [site].
  Future<void> updateSiteWithImportedMetadata(
    domain.DiveSite site,
    DiveSitesCompanion metadataPatch,
  ) => _writeSiteUpdate(site, metadataPatch: metadataPatch);

  Future<void> _writeSiteUpdate(
    domain.DiveSite site, {
    DiveSitesCompanion? metadataPatch,
    SiteClassification? classification,
    String? actingDiverId,
    bool stampLibrary = true,
  }) async {
    try {
      _log.info('Updating site: ${site.id}');
      final now = DateTime.now().millisecondsSinceEpoch;
      // A library site records which fields this save changes (issue
      // #2567); the comparison needs the row as it was.
      final before = await getSiteById(site.id);
      final libraryEdit = before?.isLibrarySite ?? false;
      // A library site this profile may not edit (a reader's, say through
      // an import) keeps the library's values: only the profile's private
      // notes and rating are saved, which never leave it.
      if (libraryEdit &&
          !await _libraryStamper.mayEdit(
            site.id,
            actingDiverId: actingDiverId,
          )) {
        site = before!.copyWith(
          notes: site.notes,
          rating: site.rating,
          clearRating: site.rating == null,
        );
        metadataPatch = null;
        classification = null;
      }
      final typesBefore = libraryEdit && classification != null
          ? (await _classification.getTypesForSite(
              site.id,
            )).map((t) => t.id).toSet()
          : const <String>{};
      final tagsBefore = libraryEdit && classification != null
          ? (await _classification.getTagsForSite(
              site.id,
            )).map((t) => t.id).toSet()
          : const <String>{};

      var companion = DiveSitesCompanion(
        name: Value(site.name),
        description: Value(site.description),
        latitude: Value(site.location?.latitude),
        longitude: Value(site.location?.longitude),
        minDepth: Value(site.minDepth),
        maxDepth: Value(site.maxDepth),
        difficulty: Value(site.difficulty?.name),
        waterType: Value(site.waterType?.name),
        country: Value(site.country),
        countryCode: Value(reconciledCountryCode(site, before: before)),
        region: Value(site.region),
        city: Value(site.city),
        island: Value(site.island),
        bodyOfWater: Value(site.bodyOfWater),
        rating: Value(site.rating),
        notes: Value(site.notes),
        hazards: Value(site.hazards),
        accessNotes: Value(site.accessNotes),
        mooringNumber: Value(site.mooringNumber),
        parkingInfo: Value(site.parkingInfo),
        address: Value(_textOrNull(site.address)),
        phone: Value(_textOrNull(site.phone)),
        email: Value(_textOrNull(site.email)),
        website: Value(_textOrNull(site.website)),
        openingHours: Value(encodeOpeningHours(site.openingHours)),
        altitude: Value(site.altitude),
        entryMethod: Value(encodeEntryMethods(site.entryMethods)),
        exitMethod: Value(encodeEntryMethods(site.exitMethods)),
        shoreBearingDeg: Value(site.shoreBearingDeg),
        diveTypeIds: Value(encodeSiteDiveTypeIds(site.diveTypeIds)),
        isShared: Value(site.isShared),
        // catalogueId and catalogueAnswers are deliberately not written
        // here, like sharedLibraryId: the site edit page saves an entity
        // built fresh from its form, so writing them would erase both on
        // every edit. They are set by createSite and carried by a merge.
        updatedAt: Value(now),
      );
      if (metadataPatch != null) {
        // Only the columns actually present on the patch override the
        // entity-derived values; `Value.absent()` leaves them alone.
        if (metadataPatch.waterType.present) {
          companion = companion.copyWith(waterType: metadataPatch.waterType);
        }
        if (metadataPatch.bodyOfWater.present) {
          companion = companion.copyWith(
            bodyOfWater: metadataPatch.bodyOfWater,
          );
        }
        // The one way an update sets the catalogue link: an import that
        // carries it, for a site that had none.
        if (metadataPatch.catalogueId.present) {
          companion = companion.copyWith(
            catalogueId: metadataPatch.catalogueId,
          );
        }
        // The diver's answers about catalogue records come the same way.
        if (metadataPatch.catalogueAnswers.present) {
          companion = companion.copyWith(
            catalogueAnswers: metadataPatch.catalogueAnswers,
          );
        }
      }
      // Only the owner changes sharing (issue #2594): another profile's save
      // keeps the stored flag, whatever its page state says.
      if ((await _siteOwnership([site.id], actingDiverId)).refused.isNotEmpty) {
        companion = companion.copyWith(isShared: const Value.absent());
      }

      await _db.transaction(() async {
        // A save that changes only the site's types or tags must not
        // re-stamp the site: the junctions sync as clockless children
        // (#1769), and a fresh updated_at would let this copy of the other
        // fields beat a newer edit made on another device.
        if (classification == null ||
            await _siteColumnsChange(site.id, companion)) {
          await (_db.update(
            _db.diveSites,
          )..where((t) => t.id.equals(site.id))).write(companion);
          await _syncRepository.markRecordPending(
            entityType: 'diveSites',
            recordId: site.id,
            localUpdatedAt: now,
          );
        }
        await _writeClassification(site.id, classification);
      });
      // A dive with no water of its own reads this site's for its SAC metrics.
      if (before?.waterType?.name != companion.waterType.value) {
        DerivedMetricsScheduler.instance.scheduleStaleSweep();
      }
      if (stampLibrary && libraryEdit && before != null) {
        final changed = LibraryEditStamper.changedFields(before, site);
        if (classification != null) {
          if (classification.typeIds.toSet() != typesBefore) {
            changed.add('siteTypes');
          }
          if (classification.tagIds.toSet() != tagsBefore) changed.add('tags');
        }
        await _stampLibraryEdit(
          before,
          site,
          changed,
          actingDiverId: actingDiverId,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Updated site: ${site.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update site: ${site.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether writing [companion] would change any stored column of [siteId]
  /// other than `updated_at`. A missing row counts as a change.
  Future<bool> _siteColumnsChange(
    String siteId,
    DiveSitesCompanion companion,
  ) async {
    final current = await (_db.select(
      _db.diveSites,
    )..where((t) => t.id.equals(siteId))).getSingleOrNull();
    if (current == null) return true;
    final written = current.copyWithCompanion(
      companion.copyWith(updatedAt: Value(current.updatedAt)),
    );
    return written != current;
  }

  /// Apply a partial [DiveSitesCompanion] update to a site row.
  ///
  /// Used by the UDDF importer to persist columns that do not flow through
  /// the [domain.DiveSite] entity (e.g. MacDive waterType).
  /// Stores a looked-up altitude for [siteId] without touching any other
  /// column. Use this, never `updateSite` with a copied entity, for the
  /// altitude write-back (issue #1187).
  Future<void> updateSiteAltitude(String siteId, double altitudeMeters) =>
      applyImportedMetadata(
        siteId,
        DiveSitesCompanion(altitude: Value(altitudeMeters)),
      );

  /// Stores a looked-up altitude for [siteId] only while the site still has
  /// none. A sitting holds the copy of a lookup it made because the site had
  /// no altitude, and writes it when it is saved; an altitude the site
  /// gained meanwhile (typed on the site page, or brought in by a sync) is
  /// newer than that lookup and is kept (issue #4527). Returns true when the
  /// altitude was stored: read back, as the write declines a shared library
  /// site this profile may not edit without saying so.
  ///
  /// One transaction, so an altitude stored between the read and the write
  /// (a sync landing while the lookup's answer is written) is not
  /// overwritten.
  Future<bool> fillSiteAltitudeIfEmpty(String siteId, double altitudeMeters) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();
        if (row == null || row.altitude != null) return false;
        await updateSiteAltitude(siteId, altitudeMeters);
        final stored = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();
        return stored?.altitude == altitudeMeters;
      });

  /// Stores coordinates (and optionally an altitude) for [siteId] without
  /// touching any other column.
  Future<void> updateSiteCoordinates(
    String siteId,
    domain.GeoPoint location, {
    double? altitude,
  }) => applyImportedMetadata(
    siteId,
    DiveSitesCompanion(
      latitude: Value(location.latitude),
      longitude: Value(location.longitude),
      altitude: altitude == null ? const Value.absent() : Value(altitude),
    ),
  );

  /// Writes country (with its ISO code), region, city and body of water on
  /// [siteId] from
  /// [found], leaving every other column untouched (issue #1187). With
  /// [overwrite] false only columns that are still empty are written; with
  /// it true a differing stored value is replaced too, which is how sites
  /// geocoded in another place name language are brought back into line.
  /// The rule itself lives in [mergeLocationDetails]. An empty water type is
  /// filled when the position is sure of it ([suggestWaterType], issue
  /// #6387), but not with [overwrite], which is asked for place names only:
  /// dives without a water type of their own take the site's. A recorded
  /// one is never replaced. Returns true when a column was written; the row
  /// is marked pending for sync only then.
  ///
  /// With [onlyAt], nothing is written unless the row is still at those
  /// coordinates, checked inside the write's transaction: [found] answers
  /// for the point that was looked up, and a site moved meanwhile (a sync,
  /// another edit) must not take place names from where it used to be
  /// (issue #4992).
  Future<bool> applyLocationDetails(
    String siteId,
    PlaceLookup found, {
    required bool overwrite,
    domain.GeoPoint? onlyAt,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final before = await getSiteById(siteId);
      // A library site this profile may not edit (a reader's) keeps the
      // library's values: the change could never be uploaded.
      if ((before?.isLibrarySite ?? false) &&
          !await _libraryStamper.mayEdit(siteId)) {
        return false;
      }
      var filledWater = false;
      final changed = await _db.transaction(() async {
        final row = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();
        if (row == null) return false;
        if (onlyAt != null &&
            (row.latitude != onlyAt.latitude ||
                row.longitude != onlyAt.longitude)) {
          return false;
        }

        final merged = mergeLocationDetails(
          current: SiteLocationDetails.ofSite(_mapRowToSite(row)),
          found: found,
          overwrite: overwrite,
        );
        final water = !overwrite && row.waterType == null && found.water != null
            ? suggestWaterType(found.water, await _typeIdsOf(siteId))
            : null;
        filledWater = water != null && water.certain;
        if (merged == null && !filledWater) return false;

        Value<String?> column(String? value) =>
            value == null ? const Value.absent() : Value(value);
        await (_db.update(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).write(
          DiveSitesCompanion(
            country: column(merged?.country),
            countryCode: merged?.clearCountryCode ?? false
                ? const Value(null)
                : column(merged?.countryCode),
            region: column(merged?.region),
            city: column(merged?.city),
            bodyOfWater: column(merged?.bodyOfWater),
            waterType: column(filledWater ? water?.type.name : null),
            updatedAt: Value(now),
          ),
        );
        return true;
      });
      if (!changed) return false;

      await _syncRepository.markRecordPending(
        entityType: 'diveSites',
        recordId: siteId,
        localUpdatedAt: now,
      );
      // A dive with no water of its own reads this site's for its SAC metrics.
      if (filledWater) DerivedMetricsScheduler.instance.scheduleStaleSweep();
      if (before?.isLibrarySite ?? false) {
        final after = await getSiteById(siteId);
        if (after != null) {
          await _libraryStamper.stamp(
            siteId,
            LibraryEditStamper.changedFields(before!, after),
          );
        }
      }
      SyncEventBus.notifyLocalChange();
      return true;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to fill location details for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<List<String>> _typeIdsOf(String siteId) async {
    final rows = await (_db.select(
      _db.siteSiteTypes,
    )..where((t) => t.siteId.equals(siteId))).get();
    return [for (final row in rows) row.siteTypeId];
  }

  /// Sites per statement in [appendDescriptionToAll], well under SQLite's
  /// bound-variable limit.
  static const _appendChunk = 500;

  /// Appends [text] to each of [siteIds]' descriptions, as a new Markdown
  /// paragraph when one already holds text (logbook rules, #3513; #3683).
  /// Marks the sites pending; the caller notifies.
  Future<void> appendDescriptionToAll(List<String> siteIds, String text) async {
    if (text.isEmpty || siteIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final chunk in siteIds.slices(_appendChunk)) {
      await _db.customUpdate(
        "UPDATE dive_sites SET description = CASE WHEN description = '' "
        "THEN ? ELSE description || char(10) || char(10) || ? END, "
        'updated_at = ? '
        "WHERE id IN (${List.filled(chunk.length, '?').join(', ')})",
        variables: [
          Variable.withString(text),
          Variable.withString(text),
          Variable.withInt(now),
          for (final id in chunk) Variable.withString(id),
        ],
        updates: {_db.diveSites},
      );
    }
    await _syncRepository.markRecordsPending(
      entityType: 'diveSites',
      recordIds: siteIds,
      localUpdatedAt: now,
    );
  }

  /// Only columns set on [patch] are written; others are left untouched.
  /// Marks the row pending for sync.
  Future<void> applyImportedMetadata(
    String siteId,
    DiveSitesCompanion patch,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // A shared site library clock goes only on a column whose value changes
      // (issue #2567): rewriting the same altitude must not beat a newer
      // edit by another member.
      final before = await getSiteById(siteId);
      // As for location details: a library site this profile may not edit
      // keeps the library's values.
      if (before != null &&
          before.isLibrarySite &&
          !await _libraryStamper.mayEdit(siteId)) {
        return;
      }
      await (_db.update(_db.diveSites)..where((t) => t.id.equals(siteId)))
          .write(patch.copyWith(updatedAt: Value(now)));
      await _syncRepository.markRecordPending(
        entityType: 'diveSites',
        recordId: siteId,
        localUpdatedAt: now,
      );
      if (before != null && before.isLibrarySite) {
        final after = await getSiteById(siteId);
        if (after != null) {
          await _libraryStamper.stamp(
            siteId,
            LibraryEditStamper.changedFields(before, after),
          );
        }
      }
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to apply imported metadata to site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The existing sites among [ids], split by whether [actingDiverId] may
  /// destroy them (issue #2594): its own, ownerless ones, and all of them
  /// for a caller that names no profile, against the other profiles'. An
  /// id with no row is in neither list.
  Future<({List<String> allowed, List<String> refused})> _siteOwnership(
    List<String> ids,
    String? actingDiverId,
  ) async {
    if (ids.isEmpty) {
      return (allowed: const <String>[], refused: const <String>[]);
    }
    final rows = await (_db.select(
      _db.diveSites,
    )..where((t) => t.id.isIn(ids))).get();
    final allowed = <String>[];
    final refused = <String>[];
    for (final r in rows) {
      (canDestroySharedItem(ownerId: r.diverId, activeDiverId: actingDiverId)
              ? allowed
              : refused)
          .add(r.id);
    }
    return (allowed: allowed, refused: refused);
  }

  /// Deletes the site rows and, when [cascadeMedia], their media: site-only
  /// rows die with the site (rows + tombstones + blob-delete intents via the
  /// coordinator's enqueue-before-delete path); dive-linked and
  /// library-level rows survive with siteId nulled and HLC-stamped. Mirrors
  /// DiveRepository._cascadeMediaForDiveDeletion; without it the silent FK
  /// SET NULL on media.site_id writes no HLC stamp and peers diverge.
  ///
  /// The dives logged and plans set at the sites survive with the site
  /// cleared, stamped and marked pending: `dives.site_id` and
  /// `dive_plans.site_id` have no ON DELETE action, so a row still pointing
  /// at a site would fail its delete (issue #1952). The clearing shares the
  /// delete's transaction, so a failed delete leaves them linked.
  ///
  /// The media split is read before that transaction, while media.site_id
  /// still names the sites, and applied only after it commits, so a failed
  /// delete deletes and unlinks no media. Deliberately not inside the
  /// transaction: the coordinator's queue writes live in another database,
  /// and every step is individually idempotent/tombstoned. Site merge
  /// relinks media to the survivor inside its own transaction BEFORE
  /// deleting duplicates, so it never needs this cascade.
  ///
  /// Returns the links, hides and cascaded children it cleared, read in the
  /// same transaction, so an undo covers exactly the rows the delete
  /// touched, and the media rows and links it is about to remove, read
  /// with the split (issue #2718), when [undoable]. An [undoable] delete
  /// also leaves the media worker alone, so the undo can still cancel the
  /// blob deletes.
  Future<SiteLinks> _deleteSiteRows(
    List<String> ids, {
    required bool cascadeMedia,
    bool undoable = false,
    Set<String> skipTombstones = const {},
  }) async {
    final split = cascadeMedia
        ? await _mediaRepository.partitionMediaForSiteDeletion(ids)
        : null;
    final doomedMedia = undoable && split != null
        ? await readMediaRows(_db, [for (final item in split.doomed) item.id])
        : const MediaRowsSnapshot();
    final mediaSiteIds = undoable
        ? await readMediaSiteIds(_db, ids)
        : const <String, Set<String>>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    final links = await _db.transaction(() async {
      final cleared = await readLinksToSites(_db, ids, clearedAt: now);
      final children = await readSiteChildren(_db, ids);
      await clearDiveSiteLinks(_db, _syncRepository, ids, now: now);
      await clearPlanLinksToSites(_db, _syncRepository, ids, now: now);
      // Every profile's hide of the sites (issue #2594), tombstoned, and
      // kept for the undo (issue #2680).
      final hides = await ProfileHidesRepository().deleteHides(
        SharedItemKind.site,
        ids,
      );
      // Every share row of the sites (issue #2151), likewise.
      final shares = await ItemSharesRepository().deleteShares(
        SharedItemKind.site,
        ids,
      );
      // The sites' documents go with them, tombstoned (issue #2613), kept
      // for the undo. A merge re-points them to the survivor first.
      final documents = undoable
          ? await DocumentRepository().captureForOwners(
              DocumentOwnerKind.site,
              ids,
            )
          : const <DocumentSnapshotEntry>[];
      await DocumentRepository().deleteForOwners(DocumentOwnerKind.site, ids);
      await (_db.delete(_db.diveSites)..where((t) => t.id.isIn(ids))).go();
      // One batch for every tombstone, not a transaction per site. A library
      // library site has no personal tombstone (issue #2567).
      final tombstoned = [
        for (final id in ids)
          if (!skipTombstones.contains(id)) id,
      ];
      if (tombstoned.isNotEmpty) {
        await _syncRepository.logDeletions(
          entityType: 'diveSites',
          recordIds: tombstoned,
        );
      }
      return cleared.copyWith(
        documents: documents,
        hides: hides,
        shares: shares,
        children: children,
        media: doomedMedia,
        mediaSiteIds: mediaSiteIds,
      );
    });
    if (split == null) return links;
    // The sites are gone by now, so a failure here cannot undo the delete
    // and must not be reported as one. What it leaves behind is recoverable:
    // site-only media stay as unlinked rows the orphan sweep collects, and
    // peers null media.site_id themselves when they apply the tombstone.
    try {
      if (split.doomed.isNotEmpty) {
        await _mediaDeletionCoordinator.deleteMediaItems(
          split.doomed,
          holdRemoteDelete: undoable,
        );
      }
      if (split.unlinkIds.isNotEmpty) {
        await _mediaRepository.unlinkMediaFromDeletedSites(
          split.unlinkIds,
          ids,
        );
      }
    } catch (e, stackTrace) {
      _log.error(
        'Deleted sites $ids, but could not clean up their media',
        error: e,
        stackTrace: stackTrace,
      );
    }
    return links;
  }

  /// Delete a site.
  ///
  /// [cascadeMedia] is true for user-intent deletions (the site's direct
  /// attachments go with the site). Restore/undo flows that re-point media
  /// afterwards pass false so the cascade cannot eat rows they are about
  /// to restore.
  ///
  /// Returns false, with nothing changed, for a site another profile owns
  /// (issue #2594). A site already gone (deleted on another device) counts
  /// as deleted and returns true.
  ///
  /// [holdRemoteMedia] leaves the media's remote blobs alone for now, for a
  /// delete that can still go back.
  Future<bool> deleteSite(
    String id, {
    bool cascadeMedia = true,
    bool holdRemoteMedia = false,
    String? actingDiverId,
    bool? logTombstones,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () => _deleteSiteInner(
      id,
      cascadeMedia: cascadeMedia,
      holdRemoteMedia: holdRemoteMedia,
      actingDiverId: actingDiverId,
      logTombstones: logTombstones,
    ),
  );

  Future<bool> _deleteSiteInner(
    String id, {
    bool cascadeMedia = true,
    bool holdRemoteMedia = false,
    String? actingDiverId,
    bool? logTombstones,
  }) async {
    try {
      final ownership = await _siteOwnership([id], actingDiverId);
      if (ownership.refused.isNotEmpty) {
        _log.warning('Refused to delete site $id: another profile owns it');
        return false;
      }
      // Already gone (deleted on another device): nothing to delete, and no
      // tombstone for the peers, as deleteTrip does.
      if (ownership.allowed.isEmpty) return true;
      _log.info('Deleting site: $id');
      // A shared site library site leaves no personal tombstone (issue #2567)
      // unless the caller says otherwise.
      final tombstone =
          logTombstones ?? !((await getSiteById(id))?.isLibrarySite ?? false);
      await _deleteSiteRows(
        [id],
        cascadeMedia: cascadeMedia,
        undoable: holdRemoteMedia,
        skipTombstones: tombstone ? const {} : {id},
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted site: $id');
      return true;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete site: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many dives and plans a delete of [siteIds] would leave without a
  /// site, for its confirmation.
  Future<SiteUsage> getSiteUsage(List<String> siteIds) =>
      countLinksToSites(_db, siteIds);

  /// Undo for a bulk delete: points the dives and plans of [links] (what
  /// [bulkDeleteSites] returned) back at their re-created sites, leaving any
  /// row edited since, and puts back every profile's hide of them (issue
  /// #2680), their species, features, types and tags, and their media
  /// (issue #2718).
  ///
  /// The rows go back in one transaction. The media worker's queue lives in
  /// another database, so repairing media whose blob delete already ran
  /// follows the commit, as the delete's media cleanup does.
  Future<void> restoreSiteLinks(SiteLinks links) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final restoredMedia = await _db.transaction(() async {
      await restoreLinksToSites(_db, _syncRepository, links, now: now);
      await ProfileHidesRepository().restoreHides(
        SharedItemKind.site,
        links.hides,
      );
      await ItemSharesRepository().restoreShares(
        SharedItemKind.site,
        links.shares,
      );
      await restoreSiteChildren(_db, _syncRepository, links.children, now: now);
      final restored = await restoreMediaRows(
        _db,
        _syncRepository,
        links.media,
        now: now,
      );
      await relinkMediaToSites(
        _db,
        _syncRepository,
        links.mediaSiteIds,
        now: now,
      );
      return restored;
    });
    // After the commit: each save is its own transaction and notifies.
    await DocumentRepository().restoreSnapshot(links.documents);
    SyncEventBus.notifyLocalChange();
    await _mediaDeletionCoordinator.repairRestoredMedia(restoredMedia);
  }

  /// Get multiple sites by IDs
  Future<List<domain.DiveSite>> getSitesByIds(List<String> ids) async {
    if (ids.isEmpty) return [];
    try {
      final query = _db.select(_db.diveSites)..where((t) => t.id.isIn(ids));
      final rows = await query.get();
      return rows.map(_mapRowToSite).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get sites by ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bulk delete multiple sites: only those [actingDiverId] may destroy
  /// (issue #2594); the rest are skipped. Returns the dive and plan links
  /// and the hides the delete cleared, for [restoreSiteLinks] to undo.
  Future<SiteLinks> bulkDeleteSites(
    List<String> ids, {
    bool cascadeMedia = true,
    String? actingDiverId,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkDelete,
    body: () => _bulkDeleteSitesInner(
      ids,
      cascadeMedia: cascadeMedia,
      actingDiverId: actingDiverId,
    ),
  );

  Future<SiteLinks> _bulkDeleteSitesInner(
    List<String> ids, {
    bool cascadeMedia = true,
    String? actingDiverId,
  }) async {
    if (ids.isEmpty) return const SiteLinks();
    try {
      final allowed = (await _siteOwnership(ids, actingDiverId)).allowed;
      if (allowed.length < ids.length) {
        _log.warning(
          'Bulk delete skipped ${ids.length - allowed.length} sites another '
          'profile owns',
        );
      }
      if (allowed.isEmpty) return const SiteLinks();
      _log.info('Bulk deleting ${allowed.length} sites');
      // Shared site library sites among them leave no personal tombstone (issue
      // #2567).
      final libraryIds = {
        for (final site in await getSitesByIds(allowed))
          if (site.isLibrarySite) site.id,
      };
      // The site list offers Undo (issue #2718).
      final links = await _deleteSiteRows(
        allowed,
        cascadeMedia: cascadeMedia,
        undoable: true,
        skipTombstones: libraryIds,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Bulk deleted ${allowed.length} sites');
      return links;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk delete sites',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Merge multiple sites into the first site in [siteIds].
  ///
  /// The first ID is treated as the survivor. The survivor is updated with
  /// [mergedSite], dependent records are re-linked to it, expected species are
  /// unioned by species ID, and the remaining sites are deleted.
  ///
  /// Returns a [MergeSnapshot] that can be passed to [undoMerge] to reverse
  /// the operation, or `null` if the merge was a no-op.
  Future<MergeSnapshot?> mergeSites({
    required domain.DiveSite mergedSite,
    required List<String> siteIds,
    String? actingDiverId,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.merge,
    body: () => _mergeSitesInner(
      mergedSite: mergedSite,
      siteIds: siteIds,
      actingDiverId: actingDiverId,
    ),
  );

  Future<MergeSnapshot?> _mergeSitesInner({
    required domain.DiveSite mergedSite,
    required List<String> siteIds,
    String? actingDiverId,
  }) async {
    final orderedIds = siteIds.toSet().toList(growable: false);
    if (orderedIds.length < 2) return null;

    final survivorId = orderedIds.first;
    final duplicateIds = orderedIds.skip(1).toList(growable: false);
    // Only sites the profile may destroy are merged away (issue #2594); a
    // survivor another profile owns keeps its owner and sharing.
    // A duplicate that is gone falls through to the 'Sites not found'
    // check below rather than being taken for another profile's.
    if ((await _siteOwnership(
      duplicateIds,
      actingDiverId,
    )).refused.isNotEmpty) {
      _log.warning('Refused to merge away sites another profile owns');
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final survivorSite = mergedSite.copyWith(id: survivorId);

    try {
      _log.info(
        'Merging ${orderedIds.length} sites into survivor: $survivorId',
      );

      // Validate all sites exist before mutating
      final originalSurvivor = await getSiteById(survivorId);
      if (originalSurvivor == null) {
        throw StateError('Survivor site $survivorId does not exist');
      }
      final guardedSurvivor =
          canDestroySharedItem(
            ownerId: originalSurvivor.diverId,
            activeDiverId: actingDiverId,
          )
          ? survivorSite
          : survivorSite.copyWith(
              diverId: originalSurvivor.diverId,
              isShared: originalSurvivor.isShared,
            );
      final deletedSites = await getSitesByIds(duplicateIds);
      if (deletedSites.length != duplicateIds.length) {
        final found = deletedSites.map((s) => s.id).toSet();
        final missing = duplicateIds.where((id) => !found.contains(id));
        throw StateError('Sites not found: ${missing.join(', ')}');
      }
      // The catalogue link and answers are not the caller's to choose: the
      // merge page builds [mergedSite] from its form, which knows nothing
      // of them. The survivor keeps its own link, else takes the first
      // merged site's, and stands for every other record merged in.
      final deletedById = {for (final site in deletedSites) site.id: site};
      final claims = mergedCatalogueClaims(
        survivor: originalSurvivor,
        mergedAway: [for (final id in duplicateIds) ?deletedById[id]],
      );
      // The cover photo (issue #2023) is not the merge page's either: the
      // survivor keeps its own, else takes the first merged site's, whose
      // photo moves to it with the merge, as gear's fold does.
      final cover =
          originalSurvivor.coverMediaId ??
          [
            for (final id in duplicateIds) deletedById[id]?.coverMediaId,
          ].nonNulls.firstOrNull;
      final linkedSurvivor = guardedSurvivor.copyWith(
        catalogueId: claims.link,
        clearCatalogueId: claims.link == null,
        catalogueAnswers: claims.answers,
        coverMediaId: cover,
        clearCoverMediaId: cover == null,
      );

      final affectedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.siteId.isIn(duplicateIds))).get();
      final diveOriginalSiteIds = {
        for (final dive in affectedDives)
          if (dive.siteId != null) dive.id: dive.siteId!,
      };

      // The merged-away sites each photo was on (issue #5272: maybe
      // several), and which of them were on the survivor already.
      final mediaOriginalSiteIds = await readMediaSiteIds(_db, duplicateIds);
      final mediaOnSurvivor = (await readMediaSiteIds(_db, [
        originalSurvivor.id,
      ])).keys.toSet();

      final affectedFeatures = await (_db.select(
        _db.siteFeatures,
      )..where((t) => t.siteId.isIn(duplicateIds))).get();
      final featureOriginalSiteIds = {
        for (final f in affectedFeatures) f.id: f.siteId,
      };

      // Capture raw timestamps for deleted sites (domain entity lacks these)
      final rawSiteRows = await (_db.select(
        _db.diveSites,
      )..where((t) => t.id.isIn(orderedIds))).get();
      final siteTimestamps = {
        for (final row in rawSiteRows)
          row.id: (createdAt: row.createdAt, updatedAt: row.updatedAt),
      };

      final allSpeciesRows = await (_db.select(
        _db.siteSpecies,
      )..where((t) => t.siteId.isIn(orderedIds))).get();
      final speciesSnapshots = allSpeciesRows
          .map(
            (row) => SiteSpeciesSnapshot(
              id: row.id,
              siteId: row.siteId,
              speciesId: row.speciesId,
              notes: row.notes,
              createdAt: row.createdAt,
            ),
          )
          .toList(growable: false);

      // Every merged site's types and tags, for undo (issue #1765).
      final typeIdsBySite = await _classification.getTypeIdsBySite(orderedIds);
      final tagIdsBySite = await _classification.getTagIdsBySite(orderedIds);

      // Returns the plans it moved, read inside the transaction so a plan
      // set at a duplicate meanwhile is moved too rather than failing the
      // duplicate's delete, and the hides it removed.
      final merged = await _db.transaction(() async {
        await _updateSiteRow(linkedSurvivor, now);
        await _syncRepository.markRecordPending(
          entityType: 'diveSites',
          recordId: survivorId,
          localUpdatedAt: now,
        );

        await _relinkDives(duplicateIds, survivorId, now);
        final movedPlans = await _relinkPlans(duplicateIds, survivorId, now);
        await _relinkMedia(duplicateIds, survivorId, now);
        await _relinkSiteFeatures(duplicateIds, survivorId, now);
        await _mergeExpectedSpecies(
          orderedSiteIds: orderedIds,
          survivorId: survivorId,
          now: now,
        );
        // Before the duplicate rows go: deleting them would cascade the
        // links away.
        await _classification.relinkForMerge(duplicateIds, survivorId);

        // The duplicates' documents move to the survivor (issue #2613).
        final documents = await DocumentRepository().reassignOwner(
          DocumentOwnerKind.site,
          duplicateIds,
          survivorId,
        );
        // Every profile's hide of a merged-away site (issue #2594), kept
        // for the undo (issue #2710).
        final hides = await ProfileHidesRepository().deleteHides(
          SharedItemKind.site,
          duplicateIds,
        );
        // The profiles a merged-away site was shared with keep seeing the
        // site their dives now point at (issue #2151): its share rows go,
        // and the survivor is shared with those profiles, unless it is
        // shared with everyone. Both kept for the undo.
        final shareRepo = ItemSharesRepository();
        final shares = await shareRepo.deleteShares(
          SharedItemKind.site,
          duplicateIds,
        );
        final carried = await shareRepo.carryShares(
          SharedItemKind.site,
          shares,
          survivorId,
          now: now,
        );
        for (final duplicateId in duplicateIds) {
          await (_db.delete(
            _db.diveSites,
          )..where((t) => t.id.equals(duplicateId))).go();
          await _syncRepository.logDeletion(
            entityType: 'diveSites',
            recordId: duplicateId,
          );
        }
        return (
          plans: movedPlans,
          hides: hides,
          shares: shares,
          carried: carried,
          documents: documents,
        );
      });

      // A library survivor's row is outside personal sync: what the merge
      // left it claiming is kept for the profile, like its notes.
      if (linkedSurvivor.isLibrarySite &&
          (linkedSurvivor.catalogueId != originalSurvivor.catalogueId ||
              linkedSurvivor.catalogueAnswers !=
                  originalSurvivor.catalogueAnswers)) {
        await _libraryStamper.keepCatalogue(
          survivorId,
          catalogueId: linkedSurvivor.catalogueId,
          answers: linkedSurvivor.catalogueAnswers,
          actingDiverId: actingDiverId,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Merged ${orderedIds.length} sites into survivor: $survivorId');

      // Separate snapshots into deleted vs modified for undo
      final postMergeSpecies = await (_db.select(
        _db.siteSpecies,
      )..where((t) => t.siteId.equals(survivorId))).get();
      final survivingIds = postMergeSpecies.map((row) => row.id).toSet();

      final deletedSpecies = speciesSnapshots
          .where((s) => !survivingIds.contains(s.id))
          .toList(growable: false);
      final modifiedSpecies = speciesSnapshots
          .where(
            (s) =>
                survivingIds.contains(s.id) &&
                (s.siteId != survivorId ||
                    s.notes != _findPostMergeNotes(postMergeSpecies, s.id)),
          )
          .toList(growable: false);

      return MergeSnapshot(
        originalSurvivor: originalSurvivor,
        deletedSites: deletedSites,
        diveOriginalSiteIds: diveOriginalSiteIds,
        mediaOriginalSiteIds: mediaOriginalSiteIds,
        mediaOnSurvivor: mediaOnSurvivor,
        featureOriginalSiteIds: featureOriginalSiteIds,
        planOriginalSiteIds: merged.plans,
        deletedSpeciesEntries: deletedSpecies,
        modifiedSpeciesEntries: modifiedSpecies,
        deletedSiteTimestamps: {
          for (final id in duplicateIds)
            if (siteTimestamps.containsKey(id)) id: siteTimestamps[id]!,
        },
        survivorTimestamps: siteTimestamps[survivorId],
        siteTypeIdsBySite: typeIdsBySite,
        siteTagIdsBySite: tagIdsBySite,
        deletedHides: merged.hides,
        deletedShares: merged.shares,
        createdShareIds: merged.carried,
        documentOriginalSiteIds: merged.documents,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to merge sites: $siteIds',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  String _findPostMergeNotes(List<SiteSpecy> rows, String id) {
    return rows.where((r) => r.id == id).firstOrNull?.notes ?? '';
  }

  /// Reverse a merge operation using a previously captured [MergeSnapshot].
  Future<void> undoMerge(MergeSnapshot snapshot) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.undoMerge,
    body: () => _undoMergeInner(snapshot),
  );

  Future<void> _undoMergeInner(MergeSnapshot snapshot) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      _log.info(
        'Undoing merge: restoring ${snapshot.deletedSites.length} sites',
      );
      // The survivor as the merge left it, to see what the undo changes.
      final merged = await getSiteById(snapshot.originalSurvivor.id);

      await _db.transaction(() async {
        // 1. Restore the survivor to its original state
        await _updateSiteRow(snapshot.originalSurvivor, now);
        await _syncRepository.markRecordPending(
          entityType: 'diveSites',
          recordId: snapshot.originalSurvivor.id,
          localUpdatedAt: now,
        );

        // 2. Re-create deleted sites
        for (final site in snapshot.deletedSites) {
          final ts = snapshot.deletedSiteTimestamps[site.id];
          await _db
              .into(_db.diveSites)
              .insert(
                DiveSitesCompanion(
                  id: Value(site.id),
                  diverId: Value(site.diverId),
                  name: Value(site.name),
                  description: Value(site.description),
                  latitude: Value(site.location?.latitude),
                  longitude: Value(site.location?.longitude),
                  minDepth: Value(site.minDepth),
                  maxDepth: Value(site.maxDepth),
                  difficulty: Value(site.difficulty?.name),
                  waterType: Value(site.waterType?.name),
                  country: Value(site.country),
                  countryCode: Value(site.countryCode),
                  region: Value(site.region),
                  city: Value(site.city),
                  island: Value(site.island),
                  bodyOfWater: Value(site.bodyOfWater),
                  rating: Value(site.rating),
                  notes: Value(site.notes),
                  hazards: Value(site.hazards),
                  accessNotes: Value(site.accessNotes),
                  mooringNumber: Value(site.mooringNumber),
                  parkingInfo: Value(site.parkingInfo),
                  address: Value(_textOrNull(site.address)),
                  phone: Value(_textOrNull(site.phone)),
                  email: Value(_textOrNull(site.email)),
                  website: Value(_textOrNull(site.website)),
                  openingHours: Value(encodeOpeningHours(site.openingHours)),
                  altitude: Value(site.altitude),
                  entryMethod: Value(encodeEntryMethods(site.entryMethods)),
                  exitMethod: Value(encodeEntryMethods(site.exitMethods)),
                  shoreBearingDeg: Value(site.shoreBearingDeg),
                  diveTypeIds: Value(encodeSiteDiveTypeIds(site.diveTypeIds)),
                  isShared: Value(site.isShared),
                  catalogueId: Value(site.catalogueId),
                  catalogueAnswers: Value(
                    site.catalogueAnswers
                        .withSeenOnlyFor(site.catalogueId)
                        .encode(),
                  ),
                  // The cover comes back with the site; its photo moves
                  // back below (issue #2023).
                  coverMediaId: Value(site.coverMediaId),
                  createdAt: Value(ts?.createdAt ?? now),
                  updatedAt: Value(ts?.updatedAt ?? now),
                ),
              );
          await _syncRepository.markRecordPending(
            entityType: 'diveSites',
            recordId: site.id,
            localUpdatedAt: now,
          );
        }

        // 2b. Put back every merged site's types and tags (issue #1765).
        // The sites exist again, so their junction rows can.
        final restoredIds = {
          snapshot.originalSurvivor.id,
          for (final s in snapshot.deletedSites) s.id,
        };
        for (final siteId in restoredIds) {
          await _classification.replaceTypes(
            siteId,
            snapshot.siteTypeIdsBySite[siteId] ?? const [],
            notify: false,
          );
          await _classification.replaceTags(
            siteId,
            snapshot.siteTagIdsBySite[siteId] ?? const [],
            notify: false,
          );
        }

        // 2c. Put back every profile's hide of the merged-away sites
        // (issue #2710), which exist again.
        await ProfileHidesRepository().restoreHides(
          SharedItemKind.site,
          snapshot.deletedHides,
        );
        // 2d. The survivor's carried share rows go, and the merged-away
        // sites' come back (issue #2151).
        final shareRepo = ItemSharesRepository();
        await shareRepo.dropShareRows(
          SharedItemKind.site,
          snapshot.createdShareIds,
        );
        await shareRepo.restoreShares(
          SharedItemKind.site,
          snapshot.deletedShares,
        );

        // 3. Re-point dives back to their original sites
        for (final entry in snapshot.diveOriginalSiteIds.entries) {
          await (_db.update(
            _db.dives,
          )..where((t) => t.id.equals(entry.key))).write(
            DivesCompanion(siteId: Value(entry.value), updatedAt: Value(now)),
          );
          await _syncRepository.markRecordPending(
            entityType: 'dives',
            recordId: entry.key,
            localUpdatedAt: now,
          );
        }

        // 4. Re-link media to their original sites, and off the survivor
        // where the merge put them there (issue #5272).
        await relinkMediaToSites(
          _db,
          _syncRepository,
          snapshot.mediaOriginalSiteIds,
          now: now,
        );
        final links = MediaOwnerLinkRepository(syncRepository: _syncRepository);
        for (final mediaId in snapshot.mediaOriginalSiteIds.keys) {
          if (snapshot.mediaOnSurvivor.contains(mediaId)) continue;
          await links.unlink(
            mediaId,
            MediaOwnerRef(MediaOwnerKind.site, snapshot.originalSurvivor.id),
            notify: false,
          );
        }

        // 4a. Re-point documents back to their original sites (#2613)
        await DocumentRepository().restoreOwners(
          DocumentOwnerKind.site,
          snapshot.documentOriginalSiteIds,
          movedTo: snapshot.originalSurvivor.id,
        );

        // 4b. Re-point site features back to their original sites
        for (final entry in snapshot.featureOriginalSiteIds.entries) {
          await (_db.update(
            _db.siteFeatures,
          )..where((t) => t.id.equals(entry.key))).write(
            SiteFeaturesCompanion(
              siteId: Value(entry.value),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'siteFeatures',
            recordId: entry.key,
            localUpdatedAt: now,
          );
        }

        // 4c. Re-point dive plans back to their original sites
        for (final entry in snapshot.planOriginalSiteIds.entries) {
          await (_db.update(
            _db.divePlans,
          )..where((t) => t.id.equals(entry.key))).write(
            DivePlansCompanion(
              siteId: Value(entry.value),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'divePlans',
            recordId: entry.key,
            localUpdatedAt: now,
          );
        }

        // 5. Restore deleted species entries
        for (final entry in snapshot.deletedSpeciesEntries) {
          await _db
              .into(_db.siteSpecies)
              .insert(
                SiteSpeciesCompanion(
                  id: Value(entry.id),
                  siteId: Value(entry.siteId),
                  speciesId: Value(entry.speciesId),
                  notes: Value(entry.notes),
                  createdAt: Value(entry.createdAt),
                ),
              );
          await _syncRepository.markRecordPending(
            entityType: 'siteSpecies',
            recordId: entry.id,
            localUpdatedAt: now,
          );
        }

        // 6. Restore modified species entries to original state
        for (final entry in snapshot.modifiedSpeciesEntries) {
          await (_db.update(
            _db.siteSpecies,
          )..where((t) => t.id.equals(entry.id))).write(
            SiteSpeciesCompanion(
              siteId: Value(entry.siteId),
              notes: Value(entry.notes),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'siteSpecies',
            recordId: entry.id,
            localUpdatedAt: now,
          );
        }
      });

      // A library survivor's claims are also kept for the profile; what
      // the merge put there is taken back, or the next copy-back would
      // return it to the row.
      final original = snapshot.originalSurvivor;
      if (original.isLibrarySite &&
          merged != null &&
          (merged.catalogueId != original.catalogueId ||
              merged.catalogueAnswers != original.catalogueAnswers)) {
        await _libraryStamper.keepCatalogue(
          original.id,
          catalogueId: original.catalogueId,
          answers: original.catalogueAnswers,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Undo merge complete');
    } catch (e, stackTrace) {
      _log.error('Failed to undo merge', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Search sites by name, location or contact details, ignoring case.
  ///
  /// Each column is folded by `unicode_lower` to meet the Dart-lowered
  /// needle: LIKE folds ASCII only, so "österreich" missed "Österreich"
  /// (#3377). A query naming a country in any language also matches the
  /// sites stored with that country's code, so "Thailand" finds a site whose
  /// country reads "ประเทศไทย" (#4520). One naming a sea, in any language,
  /// matches the sites in it and in the seas inside it (#4990).
  Future<List<domain.DiveSite>> searchSites(
    String query, {
    String? diverId,
  }) async {
    try {
      return await PerfTimer.measure('searchSites', () async {
        final needle = foldForSearch(query);
        final countryCodes = countryCodesMatching(query);
        final uncodedCountries = countryCodes.isEmpty
            ? const <String>[]
            : await _uncodedCountriesNaming(countryCodes);
        final seaTexts = await storedSeasNaming(_db, query, _seaAreas);
        final searchQuery = _db.select(_db.diveSites)
          ..where(
            (t) => [
              t.name.searchFold().contains(needle),
              t.country.searchFold().contains(needle),
              t.region.searchFold().contains(needle),
              t.city.searchFold().contains(needle),
              t.island.searchFold().contains(needle),
              t.bodyOfWater.searchFold().contains(needle),
              // Contact details (issue #5073): a postcode, a number or a
              // web address finds its site.
              t.address.searchFold().contains(needle),
              t.phone.searchFold().contains(needle),
              t.email.searchFold().contains(needle),
              t.website.searchFold().contains(needle),
              if (countryCodes.isNotEmpty) t.countryCode.isIn(countryCodes),
              if (uncodedCountries.isNotEmpty) t.country.isIn(uncodedCountries),
              if (seaTexts.isNotEmpty) t.bodyOfWater.isIn(seaTexts),
            ].reduce((a, b) => a | b),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);

        VisibilityFilter.applyToDiveSites(_db, searchQuery, diverId);

        final rows = await searchQuery.get();
        return sortedByText(rows, (r) => r.name).map(_mapRowToSite).toList();
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to search sites: $query',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Stored country texts with no code beside them that name one of [codes]
  /// (#4520). The v361 backfill ran once, so a name the recognizer learned
  /// later ("ประเทศไทย") is still stored without its code.
  Future<List<String>> _uncodedCountriesNaming(Set<String> codes) async {
    final rows = await _db
        .customSelect(
          'SELECT DISTINCT country FROM dive_sites '
          'WHERE country_code IS NULL AND country IS NOT NULL',
          readsFrom: {_db.diveSites},
        )
        .get();
    return [
      for (final row in rows)
        if (codes.contains(countryCodeFor(row.read<String>('country'))))
          row.read<String>('country'),
    ];
  }

  /// Dive count per site. Kept for callers that only need the count; the
  /// list path uses [getDiveAggregatesBySite].
  Future<Map<String, int>> getDiveCountsBySite() async {
    final aggregates = await getDiveAggregatesBySite();
    return aggregates.map((siteId, a) => MapEntry(siteId, a.diveCount));
  }

  /// One GROUP BY over the dives table: per site, how many dives, the span
  /// they cover, and the depths and durations they reached. Sites with no
  /// dives are absent.
  ///
  /// Every figure the site list and its cards can show comes from this one
  /// query, so adding a column here is free where a per-site lookup would be
  /// an N+1 over the whole list.
  ///
  /// Durations coalesce runtime to bottom time, matching
  /// `InsightsRepository.getSiteDiveStatistics`; a dive carrying neither
  /// is counted but contributes to neither duration figure.
  Future<Map<String, SiteDiveAggregate>> getDiveAggregatesBySite() =>
      _diveAggregatesBySite();

  /// [getDiveAggregatesBySite] over [diverId]'s dives alone when named: a
  /// shared site holds several divers' dives, and each diver's list shows
  /// their own, as a shared trip's stats do.
  Future<Map<String, SiteDiveAggregate>> _diveAggregatesBySite({
    String? diverId,
    List<String>? siteIds,
  }) async {
    if (siteIds != null && siteIds.isEmpty) return const {};
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT site_id,
               COUNT(*) AS dive_count,
               MAX(dive_date_time) AS last_dived,
               MIN(dive_date_time) AS first_dived,
               MAX(max_depth) AS max_depth_reached,
               AVG(max_depth) AS avg_depth_reached,
               MAX(${measuredRuntimeSecondsSql('dives')}) AS longest_dive_seconds,
               AVG(${measuredRuntimeSecondsSql('dives')}) AS avg_duration_seconds
        FROM dives
        WHERE site_id IS NOT NULL${DiveStatsScope.and(alias: 'dives')}
          ${diverId == null ? '' : 'AND diver_id = ?'}
          ${siteIds == null ? '' : 'AND site_id IN (${_placeholders(siteIds)})'}
        GROUP BY site_id
      ''',
            variables: [
              if (diverId != null) Variable.withString(diverId),
              ...?siteIds?.map(Variable.withString),
            ],
          )
          .get();

      // dive_date_time is a wall clock flagged UTC; a local decode would
      // shift both dates by the device's UTC offset (issue #2808).
      DateTime? readDate(Object? ms) =>
          ms == null ? null : wallClockUtcFromMillis(ms as int);

      return {
        for (final row in result)
          row.data['site_id'] as String: SiteDiveAggregate(
            diveCount: row.data['dive_count'] as int,
            lastDivedAt: readDate(row.data['last_dived']),
            firstDivedAt: readDate(row.data['first_dived']),
            maxDepthReached: (row.data['max_depth_reached'] as num?)
                ?.toDouble(),
            averageDepthReached: (row.data['avg_depth_reached'] as num?)
                ?.toDouble(),
            longestDiveSeconds: (row.data['longest_dive_seconds'] as num?)
                ?.round(),
            averageDurationSeconds: (row.data['avg_duration_seconds'] as num?)
                ?.toDouble(),
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive aggregates by site',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Distinct `site_features.type` names per site, ordered by the first
  /// feature of each type. One query for the whole list, so a card can show
  /// feature chips without a per-row lookup; [siteIds] narrows it to those
  /// sites, and an empty [siteIds] reads nothing.
  Future<Map<String, List<String>>> getFeatureTypesBySite({
    List<String>? siteIds,
  }) async {
    if (siteIds != null && siteIds.isEmpty) return const {};
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT site_id, type, MIN(created_at) AS first_seen
        FROM site_features
        ${siteIds == null ? '' : 'WHERE site_id IN (${_placeholders(siteIds)})'}
        GROUP BY site_id, type
        ORDER BY site_id, first_seen
      ''',
            variables: [...?siteIds?.map(Variable.withString)],
          )
          .get();

      final types = <String, List<String>>{};
      for (final row in result) {
        types
            .putIfAbsent(row.data['site_id'] as String, () => [])
            .add(row.data['type'] as String);
      }
      return types;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get feature types by site',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get sites with dive counts: every site [diverId] sees, or only those
  /// of [ids] (Global Search's few rows, issue #4247), each read narrowed to
  /// them so a handful costs no more than a handful.
  Future<List<SiteWithDiveCount>> getSitesWithDiveCounts({
    String? diverId,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      return await PerfTimer.measure('getSitesWithDiveCounts', () async {
        final sites = await getAllSites(diverId: diverId, ids: ids);
        final aggregates = await _diveAggregatesBySite(
          diverId: diverId,
          siteIds: ids,
        );
        final featureTypes = await getFeatureTypesBySite(siteIds: ids);
        // Two grouped reads for every site at once (issue #1765), so the
        // list's statement count does not grow with the number of sites.
        final typesBySite = await _classification.getTypesBySite(siteIds: ids);
        final tagsBySite = await _classification.getTagsBySite(siteIds: ids);

        return sites.map((site) {
          final a = aggregates[site.id];
          return SiteWithDiveCount(
            site: site,
            diveCount: a?.diveCount ?? 0,
            lastDivedAt: a?.lastDivedAt,
            firstDivedAt: a?.firstDivedAt,
            maxDepthReached: a?.maxDepthReached,
            averageDepthReached: a?.averageDepthReached,
            longestDiveSeconds: a?.longestDiveSeconds,
            averageDurationSeconds: a?.averageDurationSeconds,
            featureTypes: featureTypes[site.id] ?? const [],
            siteTypes: typesBySite[site.id] ?? const [],
            tags: tagsBySite[site.id] ?? const [],
          );
        }).toList()..sort((a, b) => b.diveCount.compareTo(a.diveCount));
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get sites with dive counts',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  domain.DiveSite _mapRowToSite(DiveSite row) => mapDiveSiteRow(row);

  static String _placeholders(List<String> ids) =>
      List.filled(ids.length, '?').join(', ');

  Future<void> _updateSiteRow(domain.DiveSite site, int now) async {
    await (_db.update(_db.diveSites)..where((t) => t.id.equals(site.id))).write(
      DiveSitesCompanion(
        // A merge and its undo: the survivor's cover as the merge chose it,
        // or as it was before (issue #2023).
        coverMediaId: Value(site.coverMediaId),
        name: Value(site.name),
        description: Value(site.description),
        latitude: Value(site.location?.latitude),
        longitude: Value(site.location?.longitude),
        minDepth: Value(site.minDepth),
        maxDepth: Value(site.maxDepth),
        difficulty: Value(site.difficulty?.name),
        waterType: Value(site.waterType?.name),
        country: Value(site.country),
        countryCode: Value(site.countryCode),
        region: Value(site.region),
        city: Value(site.city),
        island: Value(site.island),
        bodyOfWater: Value(site.bodyOfWater),
        rating: Value(site.rating),
        notes: Value(site.notes),
        hazards: Value(site.hazards),
        accessNotes: Value(site.accessNotes),
        mooringNumber: Value(site.mooringNumber),
        parkingInfo: Value(site.parkingInfo),
        address: Value(_textOrNull(site.address)),
        phone: Value(_textOrNull(site.phone)),
        email: Value(_textOrNull(site.email)),
        website: Value(_textOrNull(site.website)),
        openingHours: Value(encodeOpeningHours(site.openingHours)),
        altitude: Value(site.altitude),
        entryMethod: Value(encodeEntryMethods(site.entryMethods)),
        exitMethod: Value(encodeEntryMethods(site.exitMethods)),
        shoreBearingDeg: Value(site.shoreBearingDeg),
        diveTypeIds: Value(encodeSiteDiveTypeIds(site.diveTypeIds)),
        isShared: Value(site.isShared),
        sharedLibraryId: Value(site.sharedLibraryId),
        catalogueId: Value(site.catalogueId),
        catalogueAnswers: Value(
          site.catalogueAnswers.withSeenOnlyFor(site.catalogueId).encode(),
        ),
        updatedAt: Value(now),
      ),
    );
  }

  /// Points every row that references [from] at [to] (issue #2567): dives,
  /// plans, media, documents, features, species, types and tags. The merge
  /// helpers do the work; [from] is left as an empty site for the caller to
  /// delete, whose delete would otherwise take the documents with it.
  Future<void> relinkSiteReferences({
    required String from,
    required String to,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _relinkDives([from], to, now);
    await _relinkPlans([from], to, now);
    await _relinkMedia([from], to, now);
    await _relinkSiteFeatures([from], to, now);
    await DocumentRepository().reassignOwner(DocumentOwnerKind.site, [
      from,
    ], to);
    await _classification.relinkForMerge([from], to);
    await _mergeExpectedSpecies(
      orderedSiteIds: [to, from],
      survivorId: to,
      now: now,
    );
  }

  /// Whether any dive or plan on this device links to [siteId].
  Future<bool> hasLinks(String siteId) async {
    final usage = await countLinksToSites(_db, [siteId]);
    return usage.dives > 0 || usage.plans > 0;
  }

  Future<void> _relinkDives(
    List<String> duplicateIds,
    String survivorId,
    int now,
  ) async {
    if (duplicateIds.isEmpty) return;

    final affectedDives = await (_db.select(
      _db.dives,
    )..where((t) => t.siteId.isIn(duplicateIds))).get();

    if (affectedDives.isEmpty) return;

    await (_db.update(
      _db.dives,
    )..where((t) => t.siteId.isIn(duplicateIds))).write(
      DivesCompanion(siteId: Value(survivorId), updatedAt: Value(now)),
    );

    for (final dive in affectedDives) {
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: dive.id,
        localUpdatedAt: now,
      );
    }
  }

  /// Moves the dive plans set at [duplicateIds] to the survivor, returning
  /// each moved plan's original site for undo. `dive_plans.site_id` has no
  /// ON DELETE action, so a plan left pointing at a duplicate would fail the
  /// duplicate's delete.
  Future<Map<String, String>> _relinkPlans(
    List<String> duplicateIds,
    String survivorId,
    int now,
  ) async {
    if (duplicateIds.isEmpty) return const {};

    final affected = await (_db.select(
      _db.divePlans,
    )..where((t) => t.siteId.isIn(duplicateIds))).get();
    if (affected.isEmpty) return const {};

    await (_db.update(
      _db.divePlans,
    )..where((t) => t.siteId.isIn(duplicateIds))).write(
      DivePlansCompanion(siteId: Value(survivorId), updatedAt: Value(now)),
    );

    for (final plan in affected) {
      await _syncRepository.markRecordPending(
        entityType: 'divePlans',
        recordId: plan.id,
        localUpdatedAt: now,
      );
    }
    return {for (final plan in affected) plan.id: plan.siteId!};
  }

  /// Diver-placed annotations follow their site: a simple re-point with
  /// no dedupe key (two moorings at one site are legitimate, and any
  /// genuine duplicates are visible on the map and hand-fixable).
  Future<void> _relinkSiteFeatures(
    List<String> duplicateIds,
    String survivorId,
    int now,
  ) async {
    if (duplicateIds.isEmpty) return;

    final affected = await (_db.select(
      _db.siteFeatures,
    )..where((t) => t.siteId.isIn(duplicateIds))).get();

    if (affected.isEmpty) return;

    await (_db.update(
      _db.siteFeatures,
    )..where((t) => t.siteId.isIn(duplicateIds))).write(
      SiteFeaturesCompanion(siteId: Value(survivorId), updatedAt: Value(now)),
    );

    for (final feature in affected) {
      await _syncRepository.markRecordPending(
        entityType: 'siteFeatures',
        recordId: feature.id,
        localUpdatedAt: now,
      );
    }
  }

  Future<void> _relinkMedia(
    List<String> duplicateIds,
    String survivorId,
    int now,
  ) async {
    if (duplicateIds.isEmpty) return;
    // Each photo on a merged-away site moves its link to the survivor; one
    // on two of them, or already on the survivor, ends with one link there
    // (issue #5272).
    final links = MediaOwnerLinkRepository(syncRepository: _syncRepository);
    for (final MapEntry(key: mediaId, value: sites) in (await readMediaSiteIds(
      _db,
      duplicateIds,
    )).entries) {
      await links.link(
        mediaId,
        MediaOwnerRef(MediaOwnerKind.site, survivorId),
        notify: false,
      );
      for (final siteId in sites) {
        await links.unlink(
          mediaId,
          MediaOwnerRef(MediaOwnerKind.site, siteId),
          notify: false,
        );
      }
    }
  }

  Future<void> _mergeExpectedSpecies({
    required List<String> orderedSiteIds,
    required String survivorId,
    required int now,
  }) async {
    final speciesRows = await (_db.select(
      _db.siteSpecies,
    )..where((t) => t.siteId.isIn(orderedSiteIds))).get();

    if (speciesRows.isEmpty) return;

    final siteOrder = <String, int>{
      for (var i = 0; i < orderedSiteIds.length; i++) orderedSiteIds[i]: i,
    };

    final bySpecies = <String, List<SiteSpecy>>{};
    for (final row in speciesRows) {
      bySpecies.putIfAbsent(row.speciesId, () => []).add(row);
    }

    for (final rows in bySpecies.values) {
      rows.sort(
        (a, b) => (siteOrder[a.siteId] ?? orderedSiteIds.length).compareTo(
          siteOrder[b.siteId] ?? orderedSiteIds.length,
        ),
      );

      final primary = rows.first;
      final mergedNotes = rows
          .map((row) => row.notes.trim())
          .firstWhere((notes) => notes.isNotEmpty, orElse: () => '');

      final primaryNeedsSiteMove = primary.siteId != survivorId;
      final primaryNeedsNoteUpdate = primary.notes != mergedNotes;

      if (primaryNeedsSiteMove || primaryNeedsNoteUpdate) {
        await (_db.update(
          _db.siteSpecies,
        )..where((t) => t.id.equals(primary.id))).write(
          SiteSpeciesCompanion(
            siteId: Value(survivorId),
            notes: Value(mergedNotes),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'siteSpecies',
          recordId: primary.id,
          localUpdatedAt: now,
        );
      }

      for (final duplicate in rows.skip(1)) {
        await (_db.delete(
          _db.siteSpecies,
        )..where((t) => t.id.equals(duplicate.id))).go();
        await _syncRepository.logDeletion(
          entityType: 'siteSpecies',
          recordId: duplicate.id,
        );
      }
    }
  }
}

/// Result returned from a merge operation, containing the survivor ID
/// and an optional snapshot for undo.
class SiteMergeResult {
  final String survivorId;
  final MergeSnapshot? snapshot;

  const SiteMergeResult({required this.survivorId, this.snapshot});
}

/// Snapshot captured before a merge so the operation can be reversed.
class MergeSnapshot {
  final domain.DiveSite originalSurvivor;
  final List<domain.DiveSite> deletedSites;
  final Map<String, String> diveOriginalSiteIds;

  /// The merged-away sites each photo was on (issue #5272).
  final Map<String, Set<String>> mediaOriginalSiteIds;

  /// The photos among [mediaOriginalSiteIds] already on the survivor before
  /// the merge, which an undo leaves there.
  final Set<String> mediaOnSurvivor;

  /// Site feature id -> the site it belonged to before the merge.
  final Map<String, String> featureOriginalSiteIds;

  /// Dive plan id -> the site it was set at before the merge.
  final Map<String, String> planOriginalSiteIds;
  final List<SiteSpeciesSnapshot> deletedSpeciesEntries;
  final List<SiteSpeciesSnapshot> modifiedSpeciesEntries;

  /// Original createdAt/updatedAt for each deleted site, keyed by site ID.
  /// DiveSite domain entity does not carry timestamps, so they are captured
  /// separately from the database row before deletion.
  final Map<String, ({int createdAt, int updatedAt})> deletedSiteTimestamps;

  /// Original createdAt/updatedAt for the survivor site before merge.
  final ({int createdAt, int updatedAt})? survivorTimestamps;

  /// Each merged site's type ids and tag ids before the merge (issue #1765),
  /// so undo can put every site's classification back.
  final Map<String, List<String>> siteTypeIdsBySite;
  final Map<String, List<String>> siteTagIdsBySite;

  /// Every profile's hide of the merged-away sites, which the merge
  /// removed (issue #2710).
  final List<ProfileHide> deletedHides;

  /// The merged-away sites' share rows, which the merge removed (issue
  /// #2151).
  final List<ItemShare> deletedShares;

  /// The share rows the merge added to the survivor in their place.
  final List<String> createdShareIds;

  const MergeSnapshot({
    required this.originalSurvivor,
    required this.deletedSites,
    required this.diveOriginalSiteIds,
    required this.mediaOriginalSiteIds,
    this.mediaOnSurvivor = const {},
    this.featureOriginalSiteIds = const {},
    this.planOriginalSiteIds = const {},
    required this.deletedSpeciesEntries,
    required this.modifiedSpeciesEntries,
    this.deletedSiteTimestamps = const {},
    this.survivorTimestamps,
    this.siteTypeIdsBySite = const {},
    this.siteTagIdsBySite = const {},
    this.deletedHides = const [],
    this.deletedShares = const [],
    this.createdShareIds = const [],
    this.documentOriginalSiteIds = const {},
  });

  /// Document id -> the site it was filed under before the merge
  /// (issue #2613).
  final Map<String, String> documentOriginalSiteIds;
}

/// Lightweight snapshot of a site_species row for undo.
class SiteSpeciesSnapshot {
  final String id;
  final String siteId;
  final String speciesId;
  final String notes;
  final int createdAt;

  const SiteSpeciesSnapshot({
    required this.id,
    required this.siteId,
    required this.speciesId,
    required this.notes,
    required this.createdAt,
  });
}

/// A free-text contact value as stored: trimmed, and null when blank
/// (issue #5073).
String? _textOrNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
