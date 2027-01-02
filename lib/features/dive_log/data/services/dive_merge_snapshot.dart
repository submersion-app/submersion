import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_fold.dart';
import 'package:submersion/features/media/data/repositories/media_dive_relink.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_credits.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_findings.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_trip_costs.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_links.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';

/// Plain-data capture of every row touched by a dive merge (#449), taken
/// before mutation so a merge can later be undone.
///
/// `Dive`, `DiveTank`, `DiveWeight`, `Sighting`, `DiveCustomField` here are
/// the Drift row classes (from database.dart), not the domain entities of
/// the same name.
class DiveMergeSnapshot {
  const DiveMergeSnapshot({
    required this.mergedDiveId,
    required this.diveRows,
    required this.tankRows,
    required this.weightRows,
    required this.customFieldRows,
    required this.equipmentRows,
    required this.diveTypeRows,
    this.diveCourseRows = const [],
    required this.tagRows,
    required this.buddyRows,
    required this.sightingRows,
    required this.eventRows,
    required this.gasSwitchRows,
    required this.dataSourceRows,
    required this.tideRows,
    this.healthRows = const [],
    this.energyRows = const [],
    required this.mediaDiveIds,
    this.documentDiveIds = const {},
    this.diverRoleRows = const [],
    this.buddyRoleRows = const [],
    this.profileSeriesRows = const [],
    this.tankSeriesRows = const [],
    this.profileRevisions = const [],
    this.navTrackRows = const [],
    this.linkedRows = const [],
    this.scenarioRows = const [],
    this.courseCreditRows = const [],
    this.creditCourses = const {},
    this.planLinks = const [],
    this.tripCostLinks = const [],
    this.speciesTagRows = const [],
    this.findings = const DiveFoldFindings(),
    this.foldedDives = const {},
  });

  /// The id assigned to the new merged dive.
  final String mergedDiveId;

  final List<Dive> diveRows;
  final List<DiveTank> tankRows;
  final List<DiveWeight> weightRows;
  final List<DiveCustomField> customFieldRows;
  final List<DiveEquipmentData> equipmentRows;
  final List<DiveDiveType> diveTypeRows;

  /// The dives' course links (issue #2515).
  final List<DiveCourseRow> diveCourseRows;
  final List<DiveTag> tagRows;
  final List<DiveBuddy> buddyRows;
  final List<Sighting> sightingRows;
  final List<DiveProfileEvent> eventRows;
  final List<GasSwitche> gasSwitchRows;
  final List<DiveDataSourcesData> dataSourceRows;
  final List<TideRecord> tideRows;

  /// The dives' Apple Health readings (issue #637).
  final List<DiveHealthRecord> healthRows;

  /// The dives' active energy candidates. Device-local, so an undo restores
  /// them without marking them for sync.
  final List<DiveEnergyRecordRow> energyRows;

  /// The role junction rows of the captured dives (issue #1221).
  final List<DiveDiverRole> diverRoleRows;
  final List<DiveBuddyRole> buddyRoleRows;

  /// Each person's resolved role set per captured dive, keyed
  /// (diveId, buddyId), from [buddyRows] and [buddyRoleRows].
  Map<(String, String), List<String>> resolvedBuddyRoles() {
    final junction = <(String, String), List<String>>{};
    for (final r in buddyRoleRows) {
      junction.putIfAbsent((r.diveId, r.buddyId), () => []).add(r.roleId);
    }
    return {
      for (final link in buddyRows)
        (link.diveId, link.buddyId): DiveRoleSet.resolveBuddy(
          scalar: link.role,
          junction: junction[(link.diveId, link.buddyId)] ?? const [],
        ),
    };
  }

  /// Each captured dive's resolved diver role set, from [diveRows] and
  /// [diverRoleRows].
  Map<String, List<String>> resolvedDiverRoles() {
    final junction = <String, List<String>>{};
    for (final r in diverRoleRows) {
      junction.putIfAbsent(r.diveId, () => []).add(r.roleId);
    }
    return {
      for (final d in diveRows)
        d.id: DiveRoleSet.resolve(
          scalar: d.diverRole,
          junction: junction[d.id] ?? const [],
        ),
    };
  }

  /// Media id -> its source dives (issue #5272: maybe several), so an undo
  /// can put the photo back on them.
  final Map<String, Set<String>> mediaDiveIds;

  /// Document id -> original dive id (issue #2613), so an undo can file
  /// each document under its source dive again.
  final Map<String, String> documentDiveIds;

  /// Raw packed profile / tank pressure series rows of [diveIds], undecoded,
  /// for an undo to restore verbatim. The only sample capture there is: v183
  /// dropped the row-per-sample tables this class used to snapshot too.
  final List<DiveProfileSeriesRow> profileSeriesRows;
  final List<TankPressureSeriesRow> tankSeriesRows;

  /// The revision nodes of [profileSeriesRows], which their delete cascades
  /// away and no series row carries (issue #4014).
  final List<ProfileSeriesRevision> profileRevisions;

  /// The routes linked to the captured dives (issue #3918), with `points`
  /// left empty: an undo restores only their link columns.
  final List<NavTrackRow> navTrackRows;

  /// The other records that point at the captured dives (issue #3918), for
  /// an undo to point back.
  final List<DiveLinkedRow> linkedRows;

  /// The Dive Lab scenarios of the captured dives, which a fold moves to the
  /// dive it keeps along the combined timeline, for an undo to put back on
  /// their own dives and branch points.
  final List<DiveScenario> scenarioRows;

  /// The dives' course requirement credits and the plan links to them,
  /// which a fold moves to the dive it keeps, for an undo to put back.
  final List<CourseRequirementDiveRow> courseCreditRows;

  /// The course of each requirement [courseCreditRows] credit, as it was
  /// when captured (see `DiveFoldCredits.restore`).
  final Map<String, String> creditCourses;
  final List<PlanDiveLink> planLinks;

  /// The trip cost lines the dives used (issue #5959), which a fold moves to
  /// the dive it keeps, for an undo to put back.
  final List<TripCostDiveRow> tripCostLinks;

  /// The photo species tags on [sightingRows], whose link a fold moves to
  /// the kept dive's sighting, for an undo to point back.
  final List<MediaSpecy> speciesTagRows;

  /// The dives' safety review and quality findings, dismissals included,
  /// which cascade with the dive, for an undo to restore.
  final DiveFoldFindings findings;

  /// The dives a fold moves onto the dive it keeps, in its order of
  /// precedence (a combine's earliest segment first, a consolidation's
  /// secondaries as given), each with the seconds it is moved along the
  /// kept dive's timeline. An undo reads from it what the fold itself left
  /// on the kept dive, so a change the diver made there since is kept.
  final Map<String, int> foldedDives;

  /// The sync key (entity type, record id) of every data source, tide record,
  /// health record and gear link, the children an undo restores by a verbatim batch insert
  /// and then marks pending (#2670).
  List<(String, String)> get batchRestoredChildKeys => [
    for (final r in dataSourceRows) ('diveDataSources', r.id),
    for (final r in tideRows) ('tideRecords', r.id),
    for (final r in healthRows) ('diveHealthRecords', r.id),
    for (final r in equipmentRows)
      ('diveEquipment', '${r.diveId}|${r.equipmentId}'),
  ];

  /// Reads (does not mutate) every row belonging to [diveIds] so a merge
  /// can later be applied and, if needed, undone.
  ///
  /// [foldedDives] is recorded as [DiveMergeSnapshot.foldedDives].
  static Future<DiveMergeSnapshot> capture(
    AppDatabase db,
    List<String> diveIds,
    String mergedDiveId, {
    Map<String, int> foldedDives = const {},
  }) async {
    final series = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
    final sightingRows = await (db.select(
      db.sightings,
    )..where((t) => t.diveId.isIn(diveIds))).get();
    final credits = DiveFoldCredits(db, SyncRepository(database: db));
    final creditRows = await credits.readCredits(diveIds);

    return DiveMergeSnapshot(
      mergedDiveId: mergedDiveId,
      diveRows: await (db.select(
        db.dives,
      )..where((t) => t.id.isIn(diveIds))).get(),
      tankRows: await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      weightRows: await (db.select(
        db.diveWeights,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      customFieldRows: await (db.select(
        db.diveCustomFields,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      equipmentRows: await (db.select(
        db.diveEquipment,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      diveTypeRows: await (db.select(
        db.diveDiveTypes,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      diveCourseRows: await (db.select(
        db.diveCourses,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      tagRows: await (db.select(
        db.diveTags,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      buddyRows: await (db.select(
        db.diveBuddies,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      sightingRows: sightingRows,
      eventRows: await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      gasSwitchRows: await (db.select(
        db.gasSwitches,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      dataSourceRows: await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      tideRows: await (db.select(
        db.tideRecords,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      healthRows: await (db.select(
        db.diveHealthRecords,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      energyRows: await DiveEnergyFold.read(db, diveIds),
      diverRoleRows: await (db.select(
        db.diveDiverRoles,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      buddyRoleRows: await (db.select(
        db.diveBuddyRoles,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      mediaDiveIds: await readMediaDiveIds(db, diveIds),
      documentDiveIds: await _documentDiveIds(db, diveIds),
      profileSeriesRows: await series.getRowsForDives(diveIds),
      tankSeriesRows: await TankPressureSeriesRepository(
        database: db,
        syncRepository: SyncRepository(database: db),
      ).getRowsForDives(diveIds),
      profileRevisions: [
        for (final nodes in (await series.getRevisionsForDives(diveIds)).values)
          ...nodes,
      ],
      navTrackRows: await NavTrackRepository().linkedRowsForDives(diveIds),
      linkedRows: await DiveFoldLinks().read(diveIds),
      scenarioRows: await (db.select(
        db.diveScenarios,
      )..where((t) => t.diveId.isIn(diveIds))).get(),
      courseCreditRows: creditRows,
      creditCourses: await credits.coursesOf({
        for (final r in creditRows) r.requirementId,
      }),
      planLinks: await credits.readPlanLinks(diveIds),
      tripCostLinks: await DiveFoldTripCosts(
        db,
        SyncRepository(database: db),
      ).readLinks(diveIds),
      speciesTagRows: await readSightingTags(db, [
        for (final r in sightingRows) r.id,
      ]),
      findings: await DiveFoldFindings.read(db, diveIds),
      foldedDives: foldedDives,
    );
  }
}

/// Document id -> its first source dive among [diveIds] (issue #5272: a
/// document can be filed under several).
Future<Map<String, String>> _documentDiveIds(
  AppDatabase db,
  List<String> diveIds,
) async {
  final links =
      await (db.select(db.documentOwnerLinks)
            ..where((t) => t.diveId.isIn(diveIds))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();
  final out = <String, String>{};
  for (final l in links) {
    out.putIfAbsent(l.documentId, () => l.diveId!);
  }
  return out;
}
