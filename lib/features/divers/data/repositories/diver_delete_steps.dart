/// The rows the diver deletion removes, table by table, and the entity type
/// each one's tombstone carries.
///
/// A peer learns of these rows' fate only from the deletion log. Their
/// `diver_id` references `divers` with no ON DELETE action, so the diver's
/// own tombstone cascades to nothing there: the peer's FK repair sets the
/// dangling `diver_id` to NULL instead, and readers such as
/// `BuddyRepository`'s exact-name lookup take an ownerless row to mean
/// "shared with every diver". Without a tombstone per row, the deleted
/// diver's dives, gear, buddies and tags would surface for every diver on
/// the other devices, and a base snapshot published there would spread them
/// further.
///
/// Each list carries the children that table's own repository delete
/// tombstones. Children the repository leaves to an ON DELETE CASCADE (a
/// dive's tanks, a site's links) get none: the peer's own cascade takes them
/// when the parent's tombstone lands.
library;

import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

/// One step of the diver deletion: the rows of [table] matching [where], in
/// which `?1` stands for the diver id, deleted and tombstoned as
/// [entityType].
typedef DiverDeleteStep = ({String table, String entityType, String where});

/// The ids [sql] selects, binding [args] as its arguments.
Future<List<String>> diverRowIds(
  AppDatabase db,
  String sql,
  List<String> args,
) async {
  final rows = await db
      .customSelect(
        sql,
        variables: [for (final a in args) Variable.withString(a)],
      )
      .get();
  return [for (final r in rows) r.read<String>('id')];
}

/// Runs [steps] in order for [diverId], logging a deletion for every row
/// each one deletes. Run it inside the caller's transaction.
///
/// The tombstones go in one batch per step, so a diver with thousands of
/// dives costs one pass over the deletion log instead of a transaction per
/// dive.
Future<void> deleteDiverRows(
  AppDatabase db,
  SyncRepository syncRepository,
  String diverId,
  List<DiverDeleteStep> steps,
) async {
  for (final step in steps) {
    final ids = await diverRowIds(
      db,
      'SELECT id FROM ${step.table} WHERE ${step.where}',
      [diverId],
    );
    if (ids.isEmpty) continue;
    await db.customStatement('DELETE FROM ${step.table} WHERE ${step.where}', [
      diverId,
    ]);
    await syncRepository.logDeletions(
      entityType: step.entityType,
      recordIds: ids,
    );
  }
}

/// The diver's dives. Their children (tanks, profile series, tag links...)
/// cascade here and, from each dive's tombstone, on a peer: the tombstones
/// `DiveRepository.bulkDeleteDives` writes, one per dive.
// stats-scope-exempt: deletion cascade. Deletes the diver's dives, excluded
// ones included.
const List<DiverDeleteStep> diverDiveSteps = [
  // People tags first (issue #1745): the diver's own Me tags and their
  // buddies' tags, which the buddies' cascade later would drop untombstoned.
  (
    table: 'media_people',
    entityType: 'mediaPeople',
    where:
        'diver_id = ?1 OR buddy_id IN (SELECT id FROM buddies WHERE '
        'diver_id = ?1)',
  ),
  // Documents first: their owner links (dive, site, trip, gear, course,
  // cert, buddy, center) point at rows deleted below, and documents.diver_id
  // has no ON DELETE action. Documents follow the diver who filed them,
  // including those on a shared site that survives the delete (#2613).
  (
    table: 'document_pages',
    entityType: 'documentPages',
    where: 'document_id IN (SELECT id FROM documents WHERE diver_id = ?1)',
  ),
  (
    table: 'document_tags',
    entityType: 'documentTags',
    where: 'document_id IN (SELECT id FROM documents WHERE diver_id = ?1)',
  ),
  (
    table: 'document_owner_links',
    entityType: 'documentOwnerLinks',
    where: 'document_id IN (SELECT id FROM documents WHERE diver_id = ?1)',
  ),
  (table: 'documents', entityType: 'documents', where: 'diver_id = ?1'),
  // Photos on the diver's dives (issue #5272): a photo that survives the
  // delete on another record loses the link, tombstoned.
  (
    table: 'media_owner_links',
    entityType: 'mediaOwnerLinks',
    where: 'dive_id IN (SELECT id FROM dives WHERE diver_id = ?1)',
  ),
  (table: 'dives', entityType: 'dives', where: 'diver_id = ?1'),
];

const _ofDiverTrips = 'trip_id IN (SELECT id FROM trips WHERE diver_id = ?1)';

const _ofDiverTripCylinders =
    'trip_cylinder_id IN (SELECT id FROM trip_cylinders WHERE $_ofDiverTrips)';

/// trip_checklist_sections/items reference a trip through trip_checklists
/// (issue #3356), not trips directly, so they need one more hop than
/// [_ofDiverTrips].
const _ofDiverTripChecklists =
    'checklist_id IN (SELECT id FROM trip_checklists WHERE $_ofDiverTrips)';

/// The trips and sites the diver still owns: the private ones, and the
/// shared ones too when no diver survived to take them. A trip's children
/// reference `trips` with no ON DELETE action, so they go first, tombstoned
/// as `TripRepository.deleteTrip` tombstones them. A site's own links
/// cascade, as they do from `SiteRepository.deleteSite`.
const List<DiverDeleteStep> diverTripAndSiteSteps = [
  // Photos on the diver's trips (issue #5272), as on their dives.
  (
    table: 'media_owner_links',
    entityType: 'mediaOwnerLinks',
    where: _ofDiverTrips,
  ),
  (
    table: 'liveaboard_detail_records',
    entityType: 'liveaboardDetails',
    where: _ofDiverTrips,
  ),
  (
    table: 'trip_itinerary_days',
    entityType: 'itineraryDays',
    where: _ofDiverTrips,
  ),
  (
    table: 'trip_checklist_items',
    entityType: 'tripChecklistItems',
    where: _ofDiverTripChecklists,
  ),
  (
    table: 'trip_checklist_sections',
    entityType: 'tripChecklistSections',
    where: _ofDiverTripChecklists,
  ),
  (
    table: 'trip_checklists',
    entityType: 'tripChecklists',
    where: _ofDiverTrips,
  ),
  // The ledger first: it cascades from its slot, and a cascade logs nothing.
  (
    table: 'trip_cylinder_events',
    entityType: 'tripCylinderEvents',
    where: _ofDiverTripCylinders,
  ),
  (table: 'trip_cylinders', entityType: 'tripCylinders', where: _ofDiverTrips),
  (
    table: 'trip_day_weather',
    entityType: 'tripDayWeather',
    where: _ofDiverTrips,
  ),
  (table: 'trip_equipment', entityType: 'tripEquipment', where: _ofDiverTrips),
  // The wishes on the diver's trips, and any other trip's wishes for the
  // diver's sites: they would cascade, which logs nothing.
  (
    table: 'trip_site_wishes',
    entityType: 'tripSiteWishes',
    where:
        '$_ofDiverTrips OR '
        'site_id IN (SELECT id FROM dive_sites WHERE diver_id = ?1)',
  ),
  // The courses on the diver's trips, and the diver's courses on any other
  // trip: they would cascade with the trip or the course, which logs nothing.
  (
    table: 'trip_courses',
    entityType: 'tripCourses',
    where:
        '$_ofDiverTrips OR '
        'course_id IN (SELECT id FROM courses WHERE diver_id = ?1)',
  ),
  // The diver's own cost lines, and every profile's lines on the diver's
  // trips (issue #5286); the trip side would otherwise be left pointing at
  // a deleted trip.
  // Their dives' links go first (issue #5959): they would cascade, which
  // logs nothing.
  (
    table: 'trip_cost_dives',
    entityType: 'tripCostDives',
    where:
        'trip_cost_id IN (SELECT id FROM trip_costs '
        'WHERE diver_id = ?1 OR $_ofDiverTrips)',
  ),
  (
    table: 'trip_costs',
    entityType: 'tripCosts',
    where: 'diver_id = ?1 OR $_ofDiverTrips',
  ),
  // The diver's own hides, and every profile's hides of the diver's trips
  // and sites (issue #2594). They would cascade; deleting them first
  // tombstones them.
  (
    table: 'trip_hides',
    entityType: 'tripHides',
    where: 'diver_id = ?1 OR $_ofDiverTrips',
  ),
  (
    table: 'site_hides',
    entityType: 'siteHides',
    where:
        'diver_id = ?1 OR '
        'site_id IN (SELECT id FROM dive_sites WHERE diver_id = ?1)',
  ),
  // The shares naming the diver, and every share of the diver's trips and
  // sites (issue #2151), tombstoned for the same reason. Those it shared
  // with chosen profiles were handed over before these steps run.
  (
    table: 'trip_shares',
    entityType: 'tripShares',
    where: 'diver_id = ?1 OR $_ofDiverTrips',
  ),
  (
    table: 'site_shares',
    entityType: 'siteShares',
    where:
        'diver_id = ?1 OR '
        'site_id IN (SELECT id FROM dive_sites WHERE diver_id = ?1)',
  ),
  (table: 'trips', entityType: 'trips', where: 'diver_id = ?1'),
  (table: 'dive_sites', entityType: 'diveSites', where: 'diver_id = ?1'),
];

const _diverGear = 'SELECT id FROM equipment WHERE diver_id = ?1';

/// The diver's own certifications and their buddies' certifications.
const _diverCertifications =
    'SELECT id FROM certifications WHERE diver_id = ?1 '
    'OR buddy_id IN (SELECT id FROM buddies WHERE diver_id = ?1)';

/// The diver's gear, with the children `EquipmentRepository.deleteEquipment`
/// tombstones. They would cascade with the gear; deleting them first is the
/// same outcome with their ids in hand.
const List<DiverDeleteStep> diverGearSteps = [
  (
    table: 'service_schedules',
    entityType: 'serviceSchedules',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (
    table: 'service_records',
    entityType: 'serviceRecords',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (
    table: 'equipment_components',
    entityType: 'equipmentComponents',
    where:
        'parent_equipment_id IN ($_diverGear) '
        'OR component_equipment_id IN ($_diverGear)',
  ),
  (
    table: 'cylinder_pairings',
    entityType: 'cylinderPairings',
    where:
        'cylinder_a_id IN ($_diverGear) '
        'OR cylinder_b_id IN ($_diverGear)',
  ),
  (
    table: 'equipment_observations',
    entityType: 'equipmentObservations',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (
    table: 'equipment_findings',
    entityType: 'equipmentFindings',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (
    table: 'equipment_tags',
    entityType: 'equipmentTags',
    where: 'equipment_id IN ($_diverGear)',
  ),
  // Photos linked to the diver's gear (issue #5046): a photo that survives
  // the delete loses the link, tombstoned.
  (
    table: 'media_equipment',
    entityType: 'mediaEquipment',
    where: 'equipment_id IN ($_diverGear)',
  ),
  // Photos filed under the diver's gear (issue #5272).
  (
    table: 'media_owner_links',
    entityType: 'mediaOwnerLinks',
    where: 'equipment_id IN ($_diverGear)',
  ),
  // Shares of the diver's gear, and the diver's own shares of other
  // profiles' gear (issue #2046).
  (
    table: 'trip_equipment',
    entityType: 'tripEquipment',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (
    table: 'equipment_shares',
    entityType: 'equipmentShares',
    where: 'equipment_id IN ($_diverGear) OR diver_id = ?1',
  ),
  // The event log of the diver's gear. Events on other profiles' gear that
  // name this diver stay, their diver columns nulled by ON DELETE SET NULL.
  (
    table: 'equipment_ownership_events',
    entityType: 'equipmentOwnershipEvents',
    where: 'equipment_id IN ($_diverGear)',
  ),
  // The location log of the diver's gear (v268). Moves on other profiles'
  // gear stay; their places are kept by retireDiverEquipmentLocations.
  (
    table: 'equipment_location_moves',
    entityType: 'equipmentLocationMoves',
    where: 'equipment_id IN ($_diverGear)',
  ),
  (table: 'equipment', entityType: 'equipment', where: 'diver_id = ?1'),
];

/// The rest of the diver's library. A buddy's certifications cascade with
/// the buddy, so they go first, tombstoned as `BuddyRepository.deleteBuddy`
/// tombstones them; so do a set's geofences and a center's rental gear
/// notes, as `EquipmentSetRepository.deleteSet` and
/// `DiveCenterRepository.deleteDiveCenter` tombstone theirs. Built-in dive
/// types are never synced and stay.
const List<DiverDeleteStep> diverLibrarySteps = [
  // What the diver's sets carry besides gear (issue #4525): they cascade
  // with the set, the preset or the configuration, so they go first.
  (
    table: 'equipment_set_includes',
    entityType: 'equipmentSetIncludes',
    where: 'set_id IN (SELECT id FROM equipment_sets WHERE diver_id = ?1)',
  ),
  (
    table: 'equipment_set_weight_presets',
    entityType: 'equipmentSetWeightPresets',
    where: 'set_id IN (SELECT id FROM equipment_sets WHERE diver_id = ?1)',
  ),
  (
    table: 'equipment_set_cylinder_configs',
    entityType: 'equipmentSetCylinderConfigs',
    where: 'set_id IN (SELECT id FROM equipment_sets WHERE diver_id = ?1)',
  ),
  (
    table: 'equipment_set_geofences',
    entityType: 'equipmentSetGeofences',
    where: 'set_id IN (SELECT id FROM equipment_sets WHERE diver_id = ?1)',
  ),
  (
    table: 'equipment_sets',
    entityType: 'equipmentSets',
    where: 'diver_id = ?1',
  ),
  // Currency prefs and events cascade with their certification, and a
  // cascade writes no tombstones, so they are logged first, as
  // CertificationRepository.deleteCertification logs them.
  (
    table: 'certification_currency_prefs',
    entityType: 'certificationCurrencyPrefs',
    where: 'certification_id IN ($_diverCertifications)',
  ),
  (
    table: 'certification_currency_events',
    entityType: 'certificationCurrencyEvents',
    where: 'certification_id IN ($_diverCertifications)',
  ),
  (
    table: 'certifications',
    entityType: 'certifications',
    where: 'buddy_id IN (SELECT id FROM buddies WHERE diver_id = ?1)',
  ),
  // Buddy groups and their members (v451, issue #5814), before the buddies
  // the members point at: the members of this diver's groups, and this
  // diver's buddies wherever they are members, which the buddies' cascade
  // would otherwise drop without a tombstone.
  (
    table: 'buddy_group_members',
    entityType: 'buddyGroupMembers',
    where:
        'group_id IN (SELECT id FROM buddy_groups WHERE diver_id = ?1) '
        'OR buddy_id IN (SELECT id FROM buddies WHERE diver_id = ?1)',
  ),
  (table: 'buddy_groups', entityType: 'buddyGroups', where: 'diver_id = ?1'),
  (
    table: 'buddy_tags',
    entityType: 'buddyTags',
    // The diver's buddies' links, and the links of the diver's own tags on
    // any buddy, which the tags' cascade would drop untombstoned.
    where:
        'buddy_id IN (SELECT id FROM buddies WHERE diver_id = ?1) '
        'OR tag_id IN (SELECT id FROM tags WHERE diver_id = ?1)',
  ),
  (table: 'buddies', entityType: 'buddies', where: 'diver_id = ?1'),
  (
    table: 'certifications',
    entityType: 'certifications',
    where: 'diver_id = ?1',
  ),
  (
    table: 'dive_center_gear_notes',
    entityType: 'diveCenterGearNotes',
    where:
        'dive_center_id IN (SELECT id FROM dive_centers WHERE diver_id = ?1)',
  ),
  (
    table: 'dive_center_prices',
    entityType: 'diveCenterPrices',
    where:
        'dive_center_id IN (SELECT id FROM dive_centers WHERE diver_id = ?1)',
  ),
  (
    table: 'dive_center_tags',
    entityType: 'diveCenterTags',
    where:
        'dive_center_id IN (SELECT id FROM dive_centers WHERE diver_id = ?1)',
  ),
  (table: 'dive_centers', entityType: 'diveCenters', where: 'diver_id = ?1'),
  (table: 'tags', entityType: 'tags', where: 'diver_id = ?1'),
  // The diver's site type to dive type mapping (v422, issue #2026); it
  // would cascade, which logs nothing.
  (
    table: 'site_type_dive_types',
    entityType: 'siteTypeDiveTypes',
    where: 'diver_id = ?1',
  ),
  (
    table: 'dive_types',
    entityType: 'diveTypes',
    where: 'diver_id = ?1 AND is_built_in = 0',
  ),
  (table: 'tank_presets', entityType: 'tankPresets', where: 'diver_id = ?1'),
  // Before their computers: `deleteComputer` tombstones a computer's
  // connections (v279, issue #3106), so the diver delete does too.
  (
    table: 'dive_computer_connections',
    entityType: 'diveComputerConnections',
    where: 'computer_id IN (SELECT id FROM dive_computers WHERE diver_id = ?1)',
  ),
  (
    table: 'dive_computers',
    entityType: 'diveComputers',
    where: 'diver_id = ?1',
  ),
  // Health body measurements have a non-cascading diver foreign key and
  // therefore must be removed before the diver itself (v831).
  (
    table: 'diver_health_measurements',
    entityType: 'diverHealthMeasurements',
    where: 'diver_id = ?1',
  ),
  (
    table: 'diver_weight_entries',
    entityType: 'diverWeightEntries',
    where: 'diver_id = ?1',
  ),
  // Observation dismissals (#2381) would cascade; deleting them first
  // tombstones them so peers drop them too.
  (
    table: 'insight_observation_dismissals',
    entityType: 'insightObservationDismissals',
    where: 'diver_id = ?1',
  ),
  // Species covers and practice records (#5027) would cascade too.
  (
    table: 'species_covers',
    entityType: 'speciesCovers',
    where: 'diver_id = ?1',
  ),
  (
    table: 'species_practice',
    entityType: 'speciesPractice',
    where: 'diver_id = ?1',
  ),
];

/// A link a surviving dive holds to a row the diver deletion removes.
typedef _DiveLink = ({String column, String parentTable});

/// The dive columns naming a row the deletion removes. None of them has an
/// ON DELETE action, so a link left in place fails that row's DELETE with
/// SqliteException(787) and rolls the whole diver deletion back.
const List<_DiveLink> _diveLinksToDiverRows = [
  (column: 'site_id', parentTable: 'dive_sites'),
  (column: 'trip_id', parentTable: 'trips'),
  (column: 'dive_center_id', parentTable: 'dive_centers'),
];

/// Clears the links surviving dives hold to [diverId]'s sites, trips and
/// dive centers, stamping and marking each dive so the change reaches peers.
/// Run it inside the caller's transaction, after the diver's own dives are
/// deleted (so every dive still holding such a link outlives the diver) and
/// before those rows are.
///
/// Another diver typically holds one because the site or trip was shared at
/// one point and has since been made private again.
Future<void> clearDiveLinksToDiverRows(
  AppDatabase db,
  SyncRepository syncRepository,
  String diverId, {
  required int now,
}) async {
  final staged = <String>{};
  for (final link in _diveLinksToDiverRows) {
    final where =
        '${link.column} IN '
        '(SELECT id FROM ${link.parentTable} WHERE diver_id = ?1)';
    // stats-scope-exempt: deletion cascade cleanup.
    final ids = await diverRowIds(db, 'SELECT id FROM dives WHERE $where', [
      diverId,
    ]);
    if (ids.isEmpty) continue;
    await db.customStatement(
      'UPDATE dives SET ${link.column} = NULL, updated_at = ?2 WHERE $where',
      [diverId, now],
    );
    staged.addAll(ids);
  }
  // Marked once, after the clears: a dive can lose a site and a trip to the
  // same deletion.
  for (final id in staged) {
    await syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: id,
      localUpdatedAt: now,
    );
  }
}
