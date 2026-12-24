import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/repairs/duplicate_cylinder_rules.dart';
import 'package:submersion/features/dive_log/data/repositories/cylinder_numbers_query.dart';
import 'package:submersion/features/dive_log/data/repositories/duplicate_cylinder_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

const _log = LoggerService('DuplicateCylinderService');

/// One cylinder of a merge, as the confirmation shows it.
class CylinderSummary {
  const CylinderSummary({
    required this.id,
    required this.number,
    required this.name,
    required this.o2,
    required this.he,
  });

  final String id;

  /// Its 1-based position among the dive's tanks (by tank order, then
  /// insertion), the "Tank n" the finding card and the dive's screens show.
  final int number;

  /// Its own name when it has a non-blank one, as the finding card shows it.
  final String? name;
  final double o2;
  final double he;
}

/// What removing one dive's duplicate rows of one cylinder would do.
class CylinderMergePreview {
  const CylinderMergePreview({
    required this.diveId,
    required this.survivorId,
    required this.duplicateIds,
    required this.cylinders,
    required this.findingIds,
  });

  final String diveId;
  final String survivorId;
  final List<String> duplicateIds;

  /// Every row of the group, survivor included, in dive order.
  final List<CylinderSummary> cylinders;

  /// The findings this merge answers; resolved when it lands.
  final List<String> findingIds;

  /// Whether any two rows disagree on gas, so the diver must say which it
  /// held. Every pair, by the merge rules' own [mixesClose]: rows can each
  /// sit near the first while drifting apart from one another.
  bool get mixesDiffer {
    final mixes = [for (final c in cylinders) (o2: c.o2, he: c.he)];
    return mixes.any((a) => mixes.any((b) => !mixesClose(a, b)));
  }

  CylinderSummary get survivor =>
      cylinders.firstWhere((c) => c.id == survivorId);
}

/// What a removal did, for its summary and its Undo.
class DuplicateRemovalResult {
  const DuplicateRemovalResult({
    required this.merged,
    required this.skippedMixes,
    required this.failed,
    required this.operationId,
    this.failedDives = 0,
    this.diveIds = const [],
  });

  final int merged;
  final int skippedMixes;

  /// Cylinder groups whose merge failed: one dive can hold two.
  final int failed;

  /// Dives with at least one group whose merge failed.
  final int failedDives;

  /// The change log operation the whole run filed under; reverting it undoes
  /// every merge. Null with no database to log to.
  final String? operationId;

  /// The dives a merge changed, to rescan after an Undo.
  final List<String> diveIds;
}

/// Removes duplicate cylinders for one twin finding or for every
/// serial-proven one (issue #4393).
///
/// Each run is one change log operation labelled
/// [ChangeLogLabels.removeDuplicateCylinders], which also records the
/// pressure series a merge moves, so one revert restores everything. It
/// always opens its own operation, even inside another scope.
class DuplicateCylinderService {
  /// [database] is the one previews read and the default repository writes,
  /// so the two never look at different databases.
  DuplicateCylinderService({
    AppDatabase? database,
    DuplicateCylinderRepository? repository,
    QualityFindingsRepository? findings,
  }) : _database = database,
       _repository =
           repository ?? DuplicateCylinderRepository(database: database),
       _findings = findings ?? QualityFindingsRepository();

  final AppDatabase? _database;
  final DuplicateCylinderRepository _repository;
  final QualityFindingsRepository _findings;

  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  static bool _isTwin(QualityFinding f) =>
      f.detectorId == 'tank_assignment' &&
      f.params['tankIdA'] is String &&
      f.params['tankIdB'] is String;

  /// The open twin findings the bulk action may act on: those whose rows
  /// share a transmitter serial. A match by pressure curve alone could be a
  /// real twinset, so it stays with the per-card action.
  List<QualityFinding> bulkCandidates(Iterable<QualityFinding> open) =>
      candidatesIn(open);

  /// [bulkCandidates] without a service, for the toolbar's count.
  static List<QualityFinding> candidatesIn(Iterable<QualityFinding> open) => [
    for (final f in open)
      if (_isTwin(f) && f.params['sameTransmitter'] == true) f,
  ];

  /// The merge [twin] asks for, or null when fewer than two of its rows are
  /// still on the dive.
  Future<CylinderMergePreview?> previewFor(QualityFinding twin) async {
    final previews = await previewAll([twin]);
    return previews.firstOrNull;
  }

  /// One merge per dive and serial group among [candidates]. Every dive's
  /// tanks and primary source come in two reads, however many dives.
  Future<List<CylinderMergePreview>> previewAll(
    List<QualityFinding> candidates,
  ) async {
    final byDive = <String, List<QualityFinding>>{};
    for (final f in candidates) {
      (byDive[f.diveId] ??= []).add(f);
    }
    if (byDive.isEmpty) return const [];
    final (:tanksByDive, :primaryByDive) = await _load(byDive.keys.toList());
    return [
      for (final entry in byDive.entries)
        ..._previewDive(
          entry.key,
          entry.value,
          tanksByDive[entry.key] ?? const [],
          primaryByDive[entry.key],
        ),
    ];
  }

  /// One merge per group of [diveIds]' cylinders that share a transmitter
  /// serial and hold a row of [tankIds], answering no finding: the rows a
  /// serial correction just made one transmitter's (issue #5782). A group
  /// none of [tankIds] is in was the diver's before, and is left to its own
  /// twin finding.
  Future<List<CylinderMergePreview>> previewSerialGroups(
    List<String> diveIds, {
    required Set<String> tankIds,
  }) async {
    if (diveIds.isEmpty || tankIds.isEmpty) return const [];
    final (:tanksByDive, :primaryByDive) = await _load(diveIds);
    return [
      for (final entry in tanksByDive.entries)
        for (final group in serialGroups(entry.value))
          if (group.any(tankIds.contains))
            _preview(
              entry.key,
              entry.value,
              group,
              const [],
              primaryByDive[entry.key],
            ),
    ];
  }

  /// Every dive's tanks, in card order, and its primary source, in two reads
  /// however many dives.
  Future<
    ({
      Map<String, List<DiveTank>> tanksByDive,
      Map<String, DiveDataSourcesData> primaryByDive,
    })
  >
  _load(List<String> diveIds) async {
    final tanksByDive = <String, List<DiveTank>>{};
    final primaryByDive = <String, DiveDataSourcesData>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final tanks =
          await (_db.select(_db.diveTanks)
                ..where((t) => t.diveId.isIn(chunk))
                // Tank order, then insertion: the finding card numbers tanks
                // the same way.
                ..orderBy([
                  (t) => OrderingTerm.asc(t.tankOrder),
                  (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
                ]))
              .get();
      for (final t in tanks) {
        (tanksByDive[t.diveId] ??= []).add(t);
      }
      final primaries = await (_db.select(
        _db.diveDataSources,
      )..where((s) => s.diveId.isIn(chunk) & s.isPrimary.equals(true))).get();
      for (final s in primaries) {
        primaryByDive.putIfAbsent(s.diveId, () => s);
      }
    }
    return (tanksByDive: tanksByDive, primaryByDive: primaryByDive);
  }

  List<CylinderMergePreview> _previewDive(
    String diveId,
    List<QualityFinding> twins,
    List<DiveTank> tanks,
    DiveDataSourcesData? primary,
  ) {
    final byGroup = <String, ({List<String> ids, List<String> findings})>{};
    for (final f in twins) {
      final ids = duplicateGroupFor(
        tankIdA: f.params['tankIdA']! as String,
        tankIdB: f.params['tankIdB']! as String,
        sameTransmitter: f.params['sameTransmitter'] == true,
        tanks: tanks,
      );
      if (ids.isEmpty) continue;
      final entry = byGroup[ids.join('|')] ??= (ids: ids, findings: []);
      entry.findings.add(f.id);
    }
    return [
      for (final group in byGroup.values)
        _preview(diveId, tanks, group.ids, group.findings, primary),
    ];
  }

  CylinderMergePreview _preview(
    String diveId,
    List<DiveTank> tanks,
    List<String> ids,
    List<String> findingIds,
    DiveDataSourcesData? primary,
  ) {
    final rows = [
      for (final t in tanks)
        if (ids.contains(t.id)) t,
    ];
    // [tanks] holds the whole dive, so each row gets its number on the card.
    final numberOf = cylinderNumbersOf(tanks);
    final survivorId = pickSurvivor(
      rows,
      primarySourceId: primary?.id,
      primaryComputerId: primary?.computerId,
    );
    return CylinderMergePreview(
      diveId: diveId,
      survivorId: survivorId,
      duplicateIds: [
        for (final id in ids)
          if (id != survivorId) id,
      ],
      cylinders: [
        for (final t in rows)
          CylinderSummary(
            id: t.id,
            number: numberOf[t.id]!,
            name: (t.tankName?.trim().isEmpty ?? true) ? null : t.tankName,
            o2: t.o2Percent,
            he: t.hePercent,
          ),
      ]..sort((a, b) => a.number.compareTo(b.number)),
      findingIds: findingIds,
    );
  }

  /// Merges one group. [mix] is the diver's choice when the rows disagree.
  Future<DuplicateRemovalResult> removeOne(
    CylinderMergePreview preview, {
    ({double o2, double he})? mix,
  }) => _run([preview], mix: mix, skipMixClashes: false);

  /// Merges every group whose rows agree on gas; the others are counted in
  /// [DuplicateRemovalResult.skippedMixes] and their findings stay open. A
  /// group whose rows have gone is skipped silently, and one that fails is
  /// counted without stopping the rest.
  Future<DuplicateRemovalResult> removeAll(
    List<CylinderMergePreview> previews, {
    void Function(int done, int total)? onProgress,
  }) => _run(previews, skipMixClashes: true, onProgress: onProgress);

  Future<DuplicateRemovalResult> _run(
    List<CylinderMergePreview> previews, {
    ({double o2, double he})? mix,
    required bool skipMixClashes,
    void Function(int done, int total)? onProgress,
  }) async {
    var skippedMixes = 0;
    var failed = 0;
    final failedDives = <String>{};
    String? operationId;
    final resolved = <String>[];
    final touched = <String>{};

    // run, not bulk: its own operation even inside another scope, so the
    // label that records the moved pressure series is never lost.
    await ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.removeDuplicateCylinders,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        final now = DateTime.now().millisecondsSinceEpoch;
        for (var i = 0; i < previews.length; i++) {
          final p = previews[i];
          onProgress?.call(i, previews.length);
          if (skipMixClashes && p.mixesDiffer) {
            skippedMixes++;
            continue;
          }
          try {
            final done = await _db.transaction(
              () => _repository.mergeInto(
                diveId: p.diveId,
                survivorId: p.survivorId,
                duplicateIds: p.duplicateIds,
                mix: mix,
                now: now,
              ),
            );
            if (!done) continue;
            resolved.addAll(p.findingIds);
            touched.add(p.diveId);
          } catch (error, stackTrace) {
            failed++;
            failedDives.add(p.diveId);
            _log.warning(
              'Could not merge duplicate cylinders on dive ${p.diveId}',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        onProgress?.call(previews.length, previews.length);
      },
    );

    if (touched.isNotEmpty) {
      SyncEventBus.notifyLocalChange();
      // The merges have landed; a failure to mark their findings must not
      // read as a failed run. The rescan below settles them either way.
      try {
        await _findings.resolveAll(resolved);
      } catch (error, stackTrace) {
        _log.warning(
          'Could not resolve the merged duplicate cylinder findings',
          error: error,
          stackTrace: stackTrace,
        );
      }
      final dives = touched.toList();
      scheduleQualityScan(dives);
      scheduleSensorSummaryRefresh(dives, force: true);
      scheduleDerivedMetricsRefresh(dives, force: true);
    }
    return DuplicateRemovalResult(
      // Dives, as the summary says: one dive can hold two serial groups.
      merged: touched.length,
      skippedMixes: skippedMixes,
      failed: failed,
      failedDives: failedDives.length,
      operationId: operationId,
      diveIds: touched.toList(),
    );
  }
}
