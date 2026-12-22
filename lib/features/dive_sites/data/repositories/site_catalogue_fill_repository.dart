import 'package:drift/drift.dart';

import 'package:submersion/features/dive_sites/domain/services/catalogue_site_mapping.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_sites/data/mappers/dive_site_row_mapper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_gap_field.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_offer.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as domain;
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';

/// What became of one request to fill a site from a catalogue record.
enum CatalogueFillOutcome {
  /// The write went through. It may still have written nothing, when the
  /// site had filled every chosen field in the meantime.
  applied,

  /// Another of the diver's sites has claimed the record since the pair
  /// was offered.
  claimedElsewhere,

  /// The site has been linked to a different record since.
  siteChanged,

  /// A shared library site this profile may not edit.
  notEditable,

  /// The site no longer exists.
  missing,
}

/// The result of [SiteCatalogueFillRepository.applyFill].
class CatalogueFillWrite {
  const CatalogueFillWrite(
    this.outcome, {
    this.linked = false,
    this.filled = const {},
    this.updated = const {},
  });

  final CatalogueFillOutcome outcome;

  /// Whether this write set the site's link.
  final bool linked;

  /// The fields this write filled: the chosen ones the site still had
  /// empty.
  final Set<CatalogueGapField> filled;

  /// The updates this write took (issue #5218): those asked for that the
  /// site still held the shown value for.
  final Set<CatalogueGapField> updated;
}

/// Writes what a diver accepted from a built-in catalogue record onto one
/// of their existing sites, and what they answered about it.
///
/// Kept apart from [SiteRepository]: the ordinary site save deliberately
/// never writes the catalogue link or the answers, and this is the one
/// place an existing site gains them by the diver's own choice.
class SiteCatalogueFillRepository {
  SiteCatalogueFillRepository({
    LibraryEditStamper? stamper,
    SiteClassificationRepository? classification,
    SiteRepository? sites,
  }) : _stamper = stamper ?? LibraryEditStamper(),
       _classification = classification ?? SiteClassificationRepository(),
       _sites = sites ?? SiteRepository();

  final LibraryEditStamper _stamper;
  final SiteClassificationRepository _classification;
  final SiteRepository _sites;
  final SyncRepository _syncRepository = SyncRepository();
  final _log = LoggerService.forClass(SiteCatalogueFillRepository);

  AppDatabase get _db => DatabaseService.instance.database;

  /// Links [siteId] to [record] if it has no link, and writes those of
  /// [fields] the site still has empty.
  ///
  /// The offer is worked out again from the stored row inside the
  /// transaction, so a value the diver typed after the pair was shown is
  /// never overwritten. [declined] joins the fields the site has turned
  /// down for this record. [bodyOfWater] replaces the record's own sea
  /// name, which the catalogue holds in English.
  ///
  /// [take] are updates to values the site holds (issue #5218): each is
  /// written only while the site still holds the value the offer showed
  /// ([SiteFieldUpdate.yours]) and the record still says what it showed. A
  /// type the diver added is never removed. [keep] are updates the diver
  /// answered by keeping their own value. What the diver saw of the record
  /// is remembered ([siteAnswersSeeing]), dated [catalogueDate]; an update
  /// neither taken nor kept stays offered.
  ///
  /// The site is stamped and marked for sync once, and only when something
  /// changed. [stampLibrary] false leaves the library stamp and the sync
  /// nudge to the caller: an editing sitting writes inside its own
  /// transaction and stamps once that has committed (issue #4527).
  Future<CatalogueFillWrite> applyFill({
    required String siteId,
    required CatalogueSite record,
    required Set<CatalogueGapField> fields,
    Set<CatalogueGapField> declined = const {},
    Map<CatalogueGapField, SiteFieldUpdate> take = const {},
    Set<CatalogueGapField> keep = const {},
    DateTime? catalogueDate,
    String? bodyOfWater,
    String? actingDiverId,
    bool stampLibrary = true,
  }) async {
    try {
      if (!await _stamper.mayEdit(siteId, actingDiverId: actingDiverId)) {
        return const CatalogueFillWrite(CatalogueFillOutcome.notEditable);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      domain.DiveSite? before;
      var typesAdded = false;
      var wrote = false;

      final write = await _db.transaction(() async {
        final row = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();
        if (row == null) {
          return const CatalogueFillWrite(CatalogueFillOutcome.missing);
        }
        final site = mapDiveSiteRow(row);
        before = site;
        if (site.catalogueId != null && site.catalogueId != record.id) {
          return const CatalogueFillWrite(CatalogueFillOutcome.siteChanged);
        }
        // Only a site about to be linked can be beaten to the record. One
        // already linked to it keeps its claim, also when an older site
        // holds the same link (two devices adopted the record before they
        // synced): both are the diver's, and both may be filled.
        final claimant = site.catalogueId == null
            ? await _sites.getSiteByCatalogueId(
                record.id,
                diverId: site.diverId ?? actingDiverId,
              )
            : null;
        if (claimant != null && claimant.id != siteId) {
          return const CatalogueFillWrite(
            CatalogueFillOutcome.claimedElsewhere,
          );
        }

        final typeIds = {
          ...?(await _classification.getTypeIdsBySite([siteId]))[siteId],
        };
        final filled = catalogueOfferFor(
          site,
          siteHasTypes: typeIds.isNotEmpty,
          record: record,
        ).intersection(fields);
        final linking = site.catalogueId == null;
        // The updates as the site is stored now: one asked for is taken
        // only while it is still the one the diver was shown.
        final current = linking
            ? const <CatalogueGapField, SiteFieldUpdate>{}
            : catalogueUpdatesFor(
                site,
                record: record,
                siteTypeIds: typeIds,
                catalogueDate: catalogueDate,
              );
        final taken = {
          for (final MapEntry(key: field, value: asked) in take.entries)
            if (current[field] case final now?)
              if (catalogueSeenEquals(now.yours, asked.yours) &&
                  catalogueSeenEquals(now.now, asked.now))
                field: now,
        };
        final unsettled = current.keys
            .where((f) => !taken.containsKey(f) && !keep.contains(f))
            .toSet();
        final writesSea =
            filled.contains(CatalogueGapField.bodyOfWater) ||
            taken.containsKey(CatalogueGapField.bodyOfWater);
        final answers = siteAnswersSeeing(
          site.catalogueAnswers.withDeclined(record.id, [
            for (final field in declined) field.name,
          ]),
          record,
          linking: linking,
          catalogueDate: catalogueDate,
          unsettled: unsettled,
          bodyOfWaterShown: writesSea ? bodyOfWater : null,
        );
        final answersChanged =
            answers.encode() != site.catalogueAnswers.encode();
        if (filled.isEmpty && taken.isEmpty && !linking && !answersChanged) {
          return const CatalogueFillWrite(CatalogueFillOutcome.applied);
        }

        await (_db.update(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).write(
          _companion(
            record,
            {...filled, ...taken.keys},
            bodyOfWater: bodyOfWater,
            // A depth taken as an update keeps a bound the record no longer
            // states: a record that drops a value never clears the diver's.
            keepDepthOf: taken.containsKey(CatalogueGapField.depth)
                ? site
                : null,
          ).copyWith(
            catalogueId: linking ? Value(record.id) : const Value.absent(),
            catalogueAnswers: answersChanged
                ? Value(answers.encode())
                : const Value.absent(),
            updatedAt: Value(now),
          ),
        );
        wrote = true;
        if (filled.contains(CatalogueGapField.siteTypes)) {
          await _classification.addTypesToSites({siteId: record.typeIds});
          typesAdded = true;
        }
        if (taken[CatalogueGapField.siteTypes] case final types?) {
          final after = siteTypesAfterUpdate(
            current: typeIds,
            was: types.was as List<Object?>,
            now: types.now as List<Object?>,
          );
          final added = after.difference(typeIds).toList();
          final dropped = typeIds.difference(after).toList();
          if (added.isNotEmpty) {
            await _classification.addTypesToSites({siteId: added});
          }
          if (dropped.isNotEmpty) {
            await _classification.removeTypesFromSites([siteId], dropped);
          }
          typesAdded = true;
        }
        await _syncRepository.markRecordPending(
          entityType: 'diveSites',
          recordId: siteId,
          localUpdatedAt: now,
        );
        // A library site's link and answers are this profile's own and
        // travel in its own record. Kept in the same transaction as the
        // row: a link only this device knew would never reach the others.
        if (site.isLibrarySite) {
          await _stamper.keepCatalogue(
            siteId,
            catalogueId: linking ? record.id : site.catalogueId,
            answers: answers,
            actingDiverId: actingDiverId,
          );
        }
        return CatalogueFillWrite(
          CatalogueFillOutcome.applied,
          linked: linking,
          filled: filled,
          updated: taken.keys.toSet(),
        );
      });

      if (!wrote || !stampLibrary) return write;
      final was = before;
      if (was != null && was.isLibrarySite) {
        final after = await _sites.getSiteById(siteId);
        if (after != null) {
          // The filled fields are shared: they go to the library.
          await _stamper.stamp(siteId, {
            ...LibraryEditStamper.changedFields(was, after),
            if (typesAdded) 'siteTypes',
          }, actingDiverId: actingDiverId);
        }
      }
      SyncEventBus.notifyLocalChange();
      _log.info(
        'Filled site $siteId from catalogue record ${record.id}: '
        '${write.filled.map((f) => f.name).join(', ')}',
      );
      return write;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to fill site $siteId from catalogue record ${record.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Rewrites what the diver has settled about catalogue records for
  /// [siteId] with [change], and marks the site for sync. A change that
  /// leaves the answers as they were writes nothing, and so does one for a
  /// shared library site this profile may not edit: such a site takes no
  /// part in pairing, whatever the caller still holds from before it lost
  /// the right.
  ///
  /// Returns false when that is why nothing was written, so a caller that
  /// must know (an editing sitting, issue #4527) can refuse.
  ///
  /// With [whenLinkedTo], nothing is written unless the row is still
  /// linked to that record (issue #5218): an answer about a record is not
  /// written onto a site relinked since it was read.
  Future<bool> updateAnswers(
    String siteId,
    SiteCatalogueAnswers Function(SiteCatalogueAnswers current) change, {
    String? actingDiverId,
    String? whenLinkedTo,
  }) async {
    try {
      if (!await _stamper.mayEdit(siteId, actingDiverId: actingDiverId)) {
        return false;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed = await _db.transaction(() async {
        final row = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();
        if (row == null) return false;
        if (whenLinkedTo != null && row.catalogueId != whenLinkedTo) {
          return false;
        }
        final current = SiteCatalogueAnswers.decode(row.catalogueAnswers);
        final answers = change(current);
        final next = answers.encode();
        if (next == current.encode()) return false;
        await (_db.update(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).write(
          DiveSitesCompanion(
            catalogueAnswers: Value(next),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'diveSites',
          recordId: siteId,
          localUpdatedAt: now,
        );
        // With the row, as in [applyFill]: the answer is the profile's own.
        if (row.sharedLibraryId != null) {
          await _stamper.keepCatalogue(
            siteId,
            catalogueId: row.catalogueId,
            answers: answers,
            actingDiverId: actingDiverId,
          );
        }
        return true;
      });
      if (changed) SyncEventBus.notifyLocalChange();
      return true;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update catalogue answers of site $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The columns [filled] writes, from [record].
  DiveSitesCompanion _companion(
    CatalogueSite record,
    Set<CatalogueGapField> filled, {
    String? bodyOfWater,
    domain.DiveSite? keepDepthOf,
  }) {
    Value<T> when<T>(CatalogueGapField field, T value) =>
        filled.contains(field) ? Value(value) : const Value.absent();

    return DiveSitesCompanion(
      latitude: when(CatalogueGapField.position, record.location?.latitude),
      longitude: when(CatalogueGapField.position, record.location?.longitude),
      // Whichever depth the record has. The other stays empty: the offer
      // is made only to a site that has neither.
      minDepth: when(
        CatalogueGapField.depth,
        record.minDepth ?? keepDepthOf?.minDepth,
      ),
      maxDepth: when(
        CatalogueGapField.depth,
        record.maxDepth ?? keepDepthOf?.maxDepth,
      ),
      country: when(CatalogueGapField.country, record.country?.trim()),
      // A country always arrives with its code.
      countryCode: when(
        CatalogueGapField.country,
        record.countryCode ?? countryCodeFor(record.country),
      ),
      region: when(CatalogueGapField.region, record.region?.trim()),
      city: when(CatalogueGapField.city, record.locality?.trim()),
      island: when(CatalogueGapField.island, record.island?.trim()),
      bodyOfWater: when(
        CatalogueGapField.bodyOfWater,
        bodyOfWater ?? record.bodyOfWater?.trim(),
      ),
      waterType: when(CatalogueGapField.waterType, record.waterType?.name),
      entryMethod: when(
        CatalogueGapField.entry,
        encodeEntryMethods(record.entryMethods),
      ),
      difficulty: when(CatalogueGapField.difficulty, record.difficulty?.name),
      hazards: when(CatalogueGapField.hazards, record.hazards?.trim()),
      website: when(
        CatalogueGapField.website,
        catalogueWebsiteText(record.website),
      ),
      description: filled.contains(CatalogueGapField.description)
          ? Value(record.description!.trim())
          : const Value.absent(),
    );
  }
}
