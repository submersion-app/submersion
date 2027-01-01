import 'package:drift/drift.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/geography/country_code_save.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_card_columns.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_country_columns.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_affiliation_merge.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_merge_course_instructors.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_merge_snapshot.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_buddy_links.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_links.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/media/data/repositories/media_people_buddy_merge.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';

// The merge's undo snapshots, which every caller of the merge handles.
export 'package:submersion/features/buddies/data/repositories/buddy_merge_snapshot.dart';

/// Repository handling buddy merge and bulk-delete operations.
///
/// Extracted from [BuddyRepository] to keep file sizes manageable.
/// Uses the same DB/sync access pattern as [BuddyRepository].
class BuddyMergeRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final CertificationRepository _certRepo = CertificationRepository();
  final DiveRoleLinkRepository _roleLinks = DiveRoleLinkRepository();
  final _log = LoggerService.forClass(BuddyMergeRepository);

  /// Look up a buddy by [id]. Returns null if not found.
  Future<domain.Buddy?> _getBuddyById(String id) async {
    final query = _db.select(_db.buddies)..where((t) => t.id.equals(id));
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return _mapRowToBuddy(row);
  }

  domain.Buddy _mapRowToBuddy(Buddy row) {
    return domain.Buddy(
      id: row.id,
      diverId: row.diverId,
      linkedDiverId: row.linkedDiverId,
      name: row.name,
      nameSuffix: row.nameSuffix,
      email: row.email,
      phone: row.phone,
      country: row.country,
      countryCode: row.countryCode,
      // Cert level/agency are derived from the certifications table at
      // hydration (issue #553); merge snapshots don't need the derived value.
      certificationLevel: null,
      certificationAgency: null,
      photoPath: row.photoPath,
      photo: row.photo,
      notes: row.notes,
      isFavorite: row.isFavorite,
      excludedFromRankings: row.excludedFromRankings,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      // Buddy card fields (issue #3728) ride through the snapshot, so an
      // undone merge restores them.
      cardId: row.cardId,
      socialHandle: row.socialHandle,
      cardDiveCount: row.cardDiveCount,
      cardDivingSince: BuddyCardColumns.divingSince(row.cardDivingSince),
      cardLastDive: BuddyCardColumns.lastDive(row.cardLastDive),
      cardReceivedAt: BuddyCardColumns.receivedAt(row.cardReceivedAt),
    );
  }

  /// Merge multiple buddies into the first buddy in [buddyIds].
  ///
  /// The first ID is treated as the survivor. The survivor is updated with
  /// [mergedBuddy], DiveBuddies entries are re-linked with role conflict
  /// resolution, and the remaining buddies are deleted.
  ///
  /// Returns a [BuddyMergeResult] that can be used to undo the operation,
  /// or `null` if the merge was a no-op.
  Future<BuddyMergeResult?> mergeBuddies({
    required domain.Buddy mergedBuddy,
    required List<String> buddyIds,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.merge,
    body: () =>
        _mergeBuddiesInner(mergedBuddy: mergedBuddy, buddyIds: buddyIds),
  );

  Future<BuddyMergeResult?> _mergeBuddiesInner({
    required domain.Buddy mergedBuddy,
    required List<String> buddyIds,
  }) async {
    final orderedIds = buddyIds.toSet().toList(growable: false);
    if (orderedIds.length < 2) return null;

    final survivorId = orderedIds.first;
    final duplicateIds = orderedIds.skip(1).toList(growable: false);
    final now = DateTime.now().millisecondsSinceEpoch;
    final survivorBuddy = mergedBuddy.copyWith(id: survivorId);

    try {
      _log.info(
        'Merging ${orderedIds.length} buddies into survivor: $survivorId',
      );

      // Validate all buddies exist before mutating
      final originalSurvivor = await _getBuddyById(survivorId);
      if (originalSurvivor == null) {
        throw StateError('Survivor buddy $survivorId does not exist');
      }

      final deletedBuddies = <domain.Buddy>[];
      for (final id in duplicateIds) {
        final buddy = await _getBuddyById(id);
        if (buddy == null) {
          throw StateError('Buddy not found: $id');
        }
        deletedBuddies.add(buddy);
      }

      // Validate all buddies belong to the same diver
      // Null diverIds (global buddies) are allowed to merge with scoped buddies
      final allBuddies = [originalSurvivor, ...deletedBuddies];
      final nonNullDiverIds = allBuddies
          .map((b) => b.diverId)
          .whereType<String>()
          .toSet();
      if (nonNullDiverIds.length > 1) {
        throw StateError('Cannot merge buddies from different divers');
      }

      // A buddy is at most one local profile (issue #2002). Two different
      // links cannot be reconciled by picking one, so refuse; the diver
      // merge reconciles profiles first.
      final links = allBuddies
          .map((b) => b.linkedDiverId)
          .whereType<String>()
          .toSet();
      if (links.length > 1) {
        throw StateError('Cannot merge buddies linked to different profiles');
      }
      final survivingLink = links.isEmpty
          ? null
          : (mergedBuddy.linkedDiverId ?? links.single);
      final linkedSurvivor = survivingLink == null
          ? survivorBuddy.clearLinkedDiver()
          : survivorBuddy.copyWith(linkedDiverId: survivingLink);

      // Capture snapshot of all DiveBuddies for ALL buddies (survivor + duplicates)
      final allDiveBuddyRows = await (_db.select(
        _db.diveBuddies,
      )..where((t) => t.buddyId.isIn(orderedIds))).get();
      final allDiveBuddySnapshots = allDiveBuddyRows
          .map(
            (row) => DiveBuddySnapshot(
              id: row.id,
              diveId: row.diveId,
              buddyId: row.buddyId,
              role: row.role,
              createdAt: row.createdAt,
            ),
          )
          .toList(growable: false);

      // Role sets (#1221): captured before any write, both the raw rows for
      // undo and the resolved sets the union below starts from.
      final roleDiveIds = {
        for (final row in allDiveBuddyRows) row.diveId,
      }.toList(growable: false);
      final roleRows = await (_db.select(
        _db.diveBuddyRoles,
      )..where((t) => t.buddyId.isIn(orderedIds))).get();
      final roleSets = {
        for (final entry in (await _roleLinks.buddyRoleIdsForDives(
          roleDiveIds,
        )).entries)
          entry.key: {...entry.value},
      };

      final deletedDiveBuddyEntries = <DiveBuddySnapshot>[];
      final modifiedDiveBuddyEntries = <DiveBuddySnapshot>[];
      // Track which survivor rows have already been snapshotted so that
      // 3+ buddy merges don't record intermediate roles.
      final modifiedRowIds = <String>{};
      final repointedCertifications = <CertificationInstructorSnapshot>[];
      final repointedOwnerCerts = <CertificationOwnerSnapshot>[];
      // Document id -> the duplicate buddy it was filed under (#2613).
      final documentOwners = <String, String>{};
      var mediaPeople = const MediaPeopleMergeSnapshot();
      var affiliations = const BuddyAffiliationMergeSnapshot();
      var courseInstructors = const CourseInstructorMergeSnapshot();
      var placeLinks = const <String, String>{};
      final contactLinks = <GearContactRole, Map<String, SellerLinkSnapshot>>{};

      await _db.transaction(() async {
        // Update survivor with merged fields. Its country code is read
        // against the stored row, as every other write does (issue #4457).
        await _updateBuddyRow(
          linkedSurvivor,
          now,
          countryBefore: (
            country: originalSurvivor.country,
            code: originalSurvivor.countryCode,
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'buddies',
          recordId: survivorId,
          localUpdatedAt: now,
        );

        // Build survivor's current diveId -> row map for collision detection
        final survivorRows = await (_db.select(
          _db.diveBuddies,
        )..where((t) => t.buddyId.equals(survivorId))).get();
        final survivorDiveMap = {
          for (final row in survivorRows) row.diveId: row,
        };

        // Process each duplicate's DiveBuddies entries
        for (final duplicateId in duplicateIds) {
          final duplicateRows = await (_db.select(
            _db.diveBuddies,
          )..where((t) => t.buddyId.equals(duplicateId))).get();

          for (final dupRow in duplicateRows) {
            final existingSurvivorRow = survivorDiveMap[dupRow.diveId];

            if (existingSurvivorRow == null) {
              // No collision: relink to survivor
              await (_db.update(_db.diveBuddies)
                    ..where((t) => t.id.equals(dupRow.id)))
                  .write(DiveBuddiesCompanion(buddyId: Value(survivorId)));
              await _syncRepository.markRecordPending(
                entityType: 'diveBuddies',
                recordId: dupRow.id,
                localUpdatedAt: now,
              );
              // The duplicate's roles on this dive move with the link.
              final moved =
                  roleSets[dupRow.diveId]?[duplicateId] ?? [dupRow.role];
              await _roleLinks.deleteBuddyRoles(dupRow.diveId, [duplicateId]);
              await _roleLinks.writeBuddyRoles(
                dupRow.diveId,
                survivorId,
                moved,
                now: now,
              );
              (roleSets[dupRow.diveId] ??= {})[survivorId] = moved;
              // Update our local map so subsequent duplicates see updated state
              survivorDiveMap[dupRow.diveId] = DiveBuddy(
                id: dupRow.id,
                diveId: dupRow.diveId,
                buddyId: survivorId,
                role: dupRow.role,
                createdAt: dupRow.createdAt,
              );
            } else {
              // Collision: the survivor keeps every role either held on
              // this dive (issue #1221). Only snapshot the survivor row the
              // first time it is modified, so 3+ merges don't record
              // intermediate roles.
              final union = DiveRoleSet.union([
                roleSets[dupRow.diveId]?[survivorId] ??
                    [existingSurvivorRow.role],
                roleSets[dupRow.diveId]?[duplicateId] ?? [dupRow.role],
              ]);
              if (!modifiedRowIds.contains(existingSurvivorRow.id)) {
                modifiedRowIds.add(existingSurvivorRow.id);
                modifiedDiveBuddyEntries.add(
                  DiveBuddySnapshot(
                    id: existingSurvivorRow.id,
                    diveId: existingSurvivorRow.diveId,
                    buddyId: existingSurvivorRow.buddyId,
                    role: existingSurvivorRow.role,
                    createdAt: existingSurvivorRow.createdAt,
                  ),
                );
              }
              await _roleLinks.deleteBuddyRoles(dupRow.diveId, [duplicateId]);
              await _roleLinks.writeBuddyRoles(
                dupRow.diveId,
                survivorId,
                union,
                now: now,
              );
              (roleSets[dupRow.diveId] ??= {})[survivorId] = union;
              survivorDiveMap[dupRow.diveId] = DiveBuddy(
                id: existingSurvivorRow.id,
                diveId: existingSurvivorRow.diveId,
                buddyId: existingSurvivorRow.buddyId,
                role: union.first,
                createdAt: existingSurvivorRow.createdAt,
              );

              // Delete the duplicate's junction entry
              deletedDiveBuddyEntries.add(
                DiveBuddySnapshot(
                  id: dupRow.id,
                  diveId: dupRow.diveId,
                  buddyId: dupRow.buddyId,
                  role: dupRow.role,
                  createdAt: dupRow.createdAt,
                ),
              );
              await (_db.delete(
                _db.diveBuddies,
              )..where((t) => t.id.equals(dupRow.id))).go();
              await _syncRepository.logDeletion(
                entityType: 'diveBuddies',
                recordId: dupRow.id,
              );
            }
          }
        }

        // Re-point certification instructor links (issue #395).
        final linkedCerts = await (_db.select(
          _db.certifications,
        )..where((t) => t.instructorId.isIn(duplicateIds))).get();
        for (final cert in linkedCerts) {
          repointedCertifications.add(
            CertificationInstructorSnapshot(
              certificationId: cert.id,
              instructorId: cert.instructorId!,
            ),
          );
          await (_db.update(
            _db.certifications,
          )..where((t) => t.id.equals(cert.id))).write(
            CertificationsCompanion(
              instructorId: Value(survivorId),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'certifications',
            recordId: cert.id,
            localUpdatedAt: now,
          );
        }

        // Survivor inherits the union of certs: reassign owner (buddyId) from
        // duplicates to survivor so the duplicate-buddy delete below does not
        // CASCADE them away (issue #553).
        final ownedCerts = await (_db.select(
          _db.certifications,
        )..where((t) => t.buddyId.isIn(duplicateIds))).get();
        for (final cert in ownedCerts) {
          repointedOwnerCerts.add(
            CertificationOwnerSnapshot(
              certificationId: cert.id,
              previousBuddyId: cert.buddyId!,
            ),
          );
          await (_db.update(
            _db.certifications,
          )..where((t) => t.id.equals(cert.id))).write(
            CertificationsCompanion(
              buddyId: Value(survivorId),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'certifications',
            recordId: cert.id,
            localUpdatedAt: now,
          );
        }

        // The duplicates' documents move to the survivor (issue #2613).
        documentOwners.addAll(
          await DocumentRepository().reassignOwner(
            DocumentOwnerKind.buddy,
            duplicateIds,
            survivorId,
          ),
        );

        // Their group memberships and tag links move to the survivor (issue
        // #5814), before the delete, whose cascade would drop them
        // untombstoned.
        affiliations = await repointBuddyAffiliationsForMerge(
          _db,
          _syncRepository,
          fromBuddyIds: duplicateIds,
          toBuddyId: survivorId,
          now: now,
        );
        // Their course instructor links move to the survivor (#5728).
        courseInstructors = await repointCourseInstructorsForMerge(
          _db,
          _syncRepository,
          fromBuddyIds: duplicateIds,
          toBuddyId: survivorId,
          now: now,
        );
        // Their people tags move to the survivor, and albums filtered on a
        // duplicate follow (issue #1745). Before the delete, whose cascade
        // would drop the tags untombstoned.
        mediaPeople = await repointMediaPeopleForMerge(
          _db,
          _syncRepository,
          fromBuddyIds: duplicateIds,
          toBuddyId: survivorId,
          now: now,
        );
        mediaPeople = mediaPeople.withAlbumFilters(
          await repointSmartAlbumBuddies(
            _db,
            _syncRepository,
            fromBuddyIds: duplicateIds,
            toBuddyId: survivorId,
            now: now,
          ),
        );

        // Their gear places follow, before the delete's SET NULL (#3790).
        placeLinks = await repointEquipmentLocationBuddyLinks(
          _db,
          _syncRepository,
          fromBuddyIds: duplicateIds,
          toBuddyId: survivorId,
          now: now,
        );
        // So does the gear they sold or bought (issues #5140, #6254).
        for (final role in GearContactRole.values) {
          contactLinks[role] = await repointEquipmentSellerBuddyLinks(
            _db,
            _syncRepository,
            fromBuddyIds: duplicateIds,
            toBuddyId: survivorId,
            now: now,
            role: role,
          );
        }

        // Delete duplicate buddy rows (CASCADE cleans remaining junction rows)
        for (final duplicateId in duplicateIds) {
          await (_db.delete(
            _db.buddies,
          )..where((t) => t.id.equals(duplicateId))).go();
          await _syncRepository.logDeletion(
            entityType: 'buddies',
            recordId: duplicateId,
          );
        }
      });

      SyncEventBus.notifyLocalChange();
      _log.info(
        'Merged ${orderedIds.length} buddies into survivor: $survivorId',
      );

      // Categorize snapshot entries: entries from allDiveBuddySnapshots that
      // were not explicitly captured as deleted or modified were relinked (no
      // snapshot needed beyond the explicit lists above).
      // Include all pre-merge entries for duplicate buddies as deleted
      // (either explicitly deleted collisions or relinked entries that no
      // longer exist under their original id/buddyId).
      final explicitlyDeletedIds = deletedDiveBuddyEntries
          .map((s) => s.id)
          .toSet();
      final remainingDuplicateSnapshots = allDiveBuddySnapshots
          .where(
            (s) =>
                duplicateIds.contains(s.buddyId) &&
                !explicitlyDeletedIds.contains(s.id),
          )
          .toList(growable: false);
      final allDeleted = [
        ...deletedDiveBuddyEntries,
        ...remainingDuplicateSnapshots,
      ];

      return BuddyMergeResult(
        survivorId: survivorId,
        snapshot: BuddyMergeSnapshot(
          originalSurvivor: originalSurvivor,
          deletedBuddies: deletedBuddies,
          deletedDiveBuddyEntries: allDeleted,
          modifiedDiveBuddyEntries: modifiedDiveBuddyEntries,
          repointedCertifications: repointedCertifications,
          repointedOwnerCerts: repointedOwnerCerts,
          roleRows: roleRows,
          roleDiveIds: roleDiveIds,
          documentOriginalBuddyIds: documentOwners,
          mediaPeople: mediaPeople,
          affiliations: affiliations,
          courseInstructors: courseInstructors,
          placeOriginalBuddyIds: placeLinks,
          gearContactOriginals: contactLinks,
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to merge buddies: $buddyIds',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Reverse a merge operation using a previously captured [BuddyMergeSnapshot].
  Future<void> undoMerge(BuddyMergeSnapshot snapshot) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.undoMerge,
    body: () => _undoMergeInner(snapshot),
  );

  Future<void> _undoMergeInner(BuddyMergeSnapshot snapshot) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      _log.info(
        'Undoing buddy merge: restoring ${snapshot.deletedBuddies.length} buddies',
      );

      await _db.transaction(() async {
        // 1. Restore survivor to original state
        await _updateBuddyRow(snapshot.originalSurvivor, now);
        await _syncRepository.markRecordPending(
          entityType: 'buddies',
          recordId: snapshot.originalSurvivor.id,
          localUpdatedAt: now,
        );

        // 2. Re-create deleted buddies
        for (final buddy in snapshot.deletedBuddies) {
          await _db
              .into(_db.buddies)
              .insert(
                BuddyCardColumns.of(buddy).copyWith(
                  id: Value(buddy.id),
                  diverId: Value(buddy.diverId),
                  linkedDiverId: Value(buddy.linkedDiverId),
                  name: Value(buddy.name),
                  nameSuffix: Value(buddy.nameSuffix),
                  email: Value(buddy.email),
                  phone: Value(buddy.phone),
                  country: Value(buddy.country),
                  countryCode: Value(buddy.countryCode),
                  photoPath: Value(buddy.photoPath),
                  photo: Value(buddy.photo),
                  notes: Value(buddy.notes),
                  isFavorite: Value(buddy.isFavorite),
                  excludedFromRankings: Value(buddy.excludedFromRankings),
                  createdAt: Value(buddy.createdAt.millisecondsSinceEpoch),
                  updatedAt: Value(buddy.updatedAt.millisecondsSinceEpoch),
                ),
              );
          await _syncRepository.markRecordPending(
            entityType: 'buddies',
            recordId: buddy.id,
            localUpdatedAt: now,
          );
        }

        // 3. Restore deleted/relinked DiveBuddies entries.
        // Relinked entries still exist in the DB (buddyId updated to survivor),
        // so use insertOrReplace to handle both truly-deleted and relinked rows.
        for (final entry in snapshot.deletedDiveBuddyEntries) {
          await _db
              .into(_db.diveBuddies)
              .insert(
                DiveBuddiesCompanion(
                  id: Value(entry.id),
                  diveId: Value(entry.diveId),
                  buddyId: Value(entry.buddyId),
                  role: Value(entry.role),
                  createdAt: Value(entry.createdAt),
                ),
                mode: InsertMode.insertOrReplace,
              );
          await _syncRepository.markRecordPending(
            entityType: 'diveBuddies',
            recordId: entry.id,
            localUpdatedAt: now,
          );
        }

        // 4. Restore modified DiveBuddies entries (revert role changes)
        for (final entry in snapshot.modifiedDiveBuddyEntries) {
          await (_db.update(_db.diveBuddies)
                ..where((t) => t.id.equals(entry.id)))
              .write(DiveBuddiesCompanion(role: Value(entry.role)));
          await _syncRepository.markRecordPending(
            entityType: 'diveBuddies',
            recordId: entry.id,
            localUpdatedAt: now,
          );
        }

        // 4b. Restore the merged buddies' role rows (issue #1221), touching
        // no other person's roles on those dives.
        await _roleLinks.restoreRows(
          diveIds: snapshot.roleDiveIds,
          buddyRows: snapshot.roleRows,
          onlyBuddyIds: {
            snapshot.originalSurvivor.id,
            for (final b in snapshot.deletedBuddies) b.id,
          },
        );

        // 5. Restore certification instructor links.
        for (final entry in snapshot.repointedCertifications) {
          await (_db.update(
            _db.certifications,
          )..where((t) => t.id.equals(entry.certificationId))).write(
            CertificationsCompanion(
              instructorId: Value(entry.instructorId),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'certifications',
            recordId: entry.certificationId,
            localUpdatedAt: now,
          );
        }

        // 4c. Gear places back on the re-created buddies (issue #3790).
        await restoreEquipmentLocationBuddyLinks(
          _db,
          _syncRepository,
          snapshot.placeOriginalBuddyIds,
          now: now,
        );
        // 4d. Gear sellers and buyers back on the re-created buddies (issues
        // #5140, #6254).
        for (final MapEntry(key: role, value: previous)
            in snapshot.gearContactOriginals.entries) {
          await restoreEquipmentSellerBuddyLinks(
            _db,
            _syncRepository,
            previous,
            now: now,
            role: role,
          );
        }

        // 5. Group memberships and tag links back to the re-created buddies
        // (issue #5814).
        await undoBuddyAffiliationMerge(
          _db,
          _syncRepository,
          snapshot.affiliations,
          now: now,
        );
        // Course instructor links back (#5728).
        await undoCourseInstructorMerge(
          _db,
          _syncRepository,
          snapshot.courseInstructors,
          now: now,
        );

        // 5a. People tags back to the re-created buddies (issue #1745).
        await undoMediaPeopleMerge(
          _db,
          _syncRepository,
          snapshot.mediaPeople,
          now: now,
        );

        // 5b. Put documents back under the re-created buddies (#2613).
        await DocumentRepository().restoreOwners(
          DocumentOwnerKind.buddy,
          snapshot.documentOriginalBuddyIds,
          movedTo: snapshot.originalSurvivor.id,
        );

        // 6. Restore certification buddy-owner links (issue #553). The deleted
        // duplicate buddies were re-created in step 2, so the FK target exists.
        for (final entry in snapshot.repointedOwnerCerts) {
          await (_db.update(
            _db.certifications,
          )..where((t) => t.id.equals(entry.certificationId))).write(
            CertificationsCompanion(
              buddyId: Value(entry.previousBuddyId),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'certifications',
            recordId: entry.certificationId,
            localUpdatedAt: now,
          );
        }
      });

      SyncEventBus.notifyLocalChange();
      _log.info('Undo buddy merge complete');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to undo buddy merge',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bulk delete multiple buddies.
  Future<void> bulkDeleteBuddies(List<String> ids) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkDelete,
    body: () => _bulkDeleteBuddiesInner(ids),
  );

  Future<void> _bulkDeleteBuddiesInner(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      _log.info('Bulk deleting ${ids.length} buddies');
      // Atomic (issue #553 review): tombstone each buddy's certs (the cascade
      // removes them silently otherwise), delete the buddies, and tombstone
      // them -- all in one transaction.
      await _db.transaction(() async {
        // Delete + tombstone cert rows inline (no per-cert notifyLocalChange):
        // a single notify fires after commit instead of one per cert. Batch the
        // cert lookup (getCertificationsForBuddies) to avoid an N+1 per buddy.
        final certsByBuddy = await _certRepo.getCertificationsForBuddies(ids);
        // The buddies' documents and their certifications' documents go
        // with them, tombstoned (issue #2613).
        final documents = DocumentRepository();
        await documents.deleteForOwners(DocumentOwnerKind.certification, [
          for (final certs in certsByBuddy.values)
            for (final cert in certs) cert.id,
        ]);
        await documents.deleteForOwners(DocumentOwnerKind.buddy, ids);
        // Their people tags too (issue #1745).
        await MediaPeopleRepository().deleteForBuddies(ids);
        // Their group memberships and tag links (issue #5814), tombstoned.
        await tombstoneBuddyAffiliations(_db, _syncRepository, ids);
        // Their gear places stay, without the link (issue #3790).
        await clearEquipmentLocationBuddyLinks(
          _db,
          _syncRepository,
          ids,
          now: DateTime.now().millisecondsSinceEpoch,
        );
        // Gear they sold or bought keeps their name (issues #5140, #6254).
        for (final role in GearContactRole.values) {
          await clearEquipmentSellerBuddyLinks(
            _db,
            _syncRepository,
            ids,
            now: DateTime.now().millisecondsSinceEpoch,
            role: role,
          );
        }
        for (final certs in certsByBuddy.values) {
          for (final cert in certs) {
            await (_db.delete(
              _db.certifications,
            )..where((t) => t.id.equals(cert.id))).go();
            await _syncRepository.logDeletion(
              entityType: 'certifications',
              recordId: cert.id,
            );
          }
        }
        await (_db.delete(_db.buddies)..where((t) => t.id.isIn(ids))).go();
        for (final id in ids) {
          await _syncRepository.logDeletion(
            entityType: 'buddies',
            recordId: id,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Bulk deleted ${ids.length} buddies');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk delete buddies',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes [buddy] over its row. With [countryBefore] (a merge), the
  /// country goes through [BuddyCountryColumns]; without it (an undo
  /// restoring a snapshot), the stored country and code come back as they
  /// were.
  Future<void> _updateBuddyRow(
    domain.Buddy buddy,
    int now, {
    KnownCountryCode? countryBefore,
  }) async {
    final country = countryBefore == null
        ? BuddiesCompanion(
            country: Value(buddy.country),
            countryCode: Value(buddy.countryCode),
          )
        : BuddyCountryColumns.of(
            country: buddy.country,
            code: buddy.countryCode,
            before: countryBefore,
          );
    await (_db.update(_db.buddies)..where((t) => t.id.equals(buddy.id))).write(
      BuddyCardColumns.of(buddy).copyWith(
        diverId: Value(buddy.diverId),
        linkedDiverId: Value(buddy.linkedDiverId),
        name: Value(buddy.name),
        nameSuffix: Value(domain.Buddy.normalizeNameSuffix(buddy.nameSuffix)),
        email: Value(buddy.email),
        phone: Value(buddy.phone),
        country: country.country,
        countryCode: country.countryCode,
        photoPath: Value(buddy.photoPath),
        photo: Value(buddy.photo),
        notes: Value(buddy.notes),
        isFavorite: Value(buddy.isFavorite),
        excludedFromRankings: Value(buddy.excludedFromRankings),
        updatedAt: Value(now),
      ),
    );
  }
}
