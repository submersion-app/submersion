import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/dive_profile_match_finder.dart';

/// Two logged dives that are one dive on two computers, and which of them
/// stays.
class ProfileDuplicatePair {
  const ProfileDuplicatePair({
    required this.keepDiveId,
    required this.mergeDiveId,
    required this.clockDifference,
    required this.meanDepthDifference,
    required this.placementSeconds,
    this.keepComputer,
    this.mergeComputer,
  });

  /// The dive that keeps its date, time and entries: the one logged first,
  /// unless the diver swapped the two.
  final String keepDiveId;
  final String mergeDiveId;

  /// Never negative.
  final Duration clockDifference;

  /// Metres.
  final double meanDepthDifference;

  /// Seconds to add to the merged recording's timestamps to land on the kept
  /// dive's timeline.
  final int placementSeconds;

  /// The model that recorded [keepDiveId], when known.
  final String? keepComputer;

  /// The model that recorded [mergeDiveId], when known.
  final String? mergeComputer;

  /// The same pair with the other dive staying.
  ProfileDuplicatePair swapped() => ProfileDuplicatePair(
    keepDiveId: mergeDiveId,
    mergeDiveId: keepDiveId,
    keepComputer: mergeComputer,
    mergeComputer: keepComputer,
    clockDifference: clockDifference,
    meanDepthDifference: meanDepthDifference,
    placementSeconds: -placementSeconds,
  );
}

/// What a bulk merge did, and what its Undo needs.
class ProfileDuplicateMergeResult {
  const ProfileDuplicateMergeResult({
    required this.merged,
    required this.failed,
    required this.snapshots,
  });

  final List<ProfileDuplicatePair> merged;
  final int failed;

  /// In the order the merges ran.
  final List<DiveMergeSnapshot> snapshots;

  List<String> get diveIds => [
    for (final p in merged) ...[p.keepDiveId, p.mergeDiveId],
  ];
}

/// Merges the dive pairs the duplicate check found by their depth profile
/// (issue #6392), many in one go.
class ProfileDuplicateMergeService {
  ProfileDuplicateMergeService({
    required DiveConsolidationService consolidation,
    DiveProfileMatchFinder Function() createFinder = DiveProfileMatchFinder.new,
  }) : _consolidation = consolidation,
       _createFinder = createFinder;

  static final _log = LoggerService.forClass(ProfileDuplicateMergeService);

  final DiveConsolidationService _consolidation;
  final DiveProfileMatchFinder Function() _createFinder;

  AppDatabase get _db => DatabaseService.instance.database;

  /// The findings of [shown] that name such a pair.
  static List<QualityFinding> candidatesIn(Iterable<QualityFinding> shown) => [
    for (final f in shown)
      if (f.detectorId == 'duplicate' &&
          f.params['profileMatch'] == true &&
          f.relatedDiveId != null)
        f,
  ];

  /// The pairs of [findings] that still match, earliest dive first. The
  /// dives may have been edited, merged or deleted since the scan, so each
  /// pair is searched again.
  Future<List<ProfileDuplicatePair>> previewAll(
    Iterable<QualityFinding> findings,
  ) async {
    final finder = _createFinder();
    final pairs = <({ProfileDuplicatePair pair, int startMs})>[];
    final seen = <String>{};
    for (final f in candidatesIn(findings)) {
      final match = await finder.findForDive(f.diveId);
      if (match == null || match.diveId != f.relatedDiveId) continue;
      if (seen.contains(f.diveId) || seen.contains(match.diveId)) continue;
      final sides = await _loggedOrder(f.diveId, match.diveId);
      if (sides.length != 2) continue;
      seen.addAll([f.diveId, match.diveId]);
      final keep = sides.first;
      final merge = sides.last;
      pairs.add((
        startMs: keep.read<int>('start_ms'),
        pair: ProfileDuplicatePair(
          keepDiveId: keep.read<String>('id'),
          mergeDiveId: merge.read<String>('id'),
          keepComputer: keep.read<String?>('model'),
          mergeComputer: merge.read<String?>('model'),
          clockDifference: Duration(seconds: match.clockOffsetSeconds.abs()),
          meanDepthDifference: match.fit.meanDepthDifference,
          // The fit places the searched dive on the one it found.
          placementSeconds: merge.read<String>('id') == f.diveId
              ? match.fit.offsetSeconds
              : -match.fit.offsetSeconds,
        ),
      ));
    }
    pairs.sort((a, b) => a.startMs.compareTo(b.startMs));
    return [for (final p in pairs) p.pair];
  }

  /// Both dives, the one logged first leading.
  Future<List<QueryRow>> _loggedOrder(String a, String b) => _db
      .customSelect(
        'SELECT d.id, COALESCE(d.entry_time, d.dive_date_time) AS start_ms, '
        "COALESCE(NULLIF(TRIM(d.dive_computer_model), ''), c.model) AS model "
        'FROM dives d LEFT JOIN dive_computers c ON c.id = d.computer_id '
        'WHERE d.id IN (?1, ?2) ORDER BY d.created_at, d.id',
        variables: [Variable<String>(a), Variable<String>(b)],
      )
      .get();

  /// Merges each of [pairs] on its own, so one that fails leaves the others
  /// done, and each stands as its own entry in the change log.
  Future<ProfileDuplicateMergeResult> mergeAll(
    List<ProfileDuplicatePair> pairs, {
    void Function(int done, int total)? onProgress,
  }) async {
    final merged = <ProfileDuplicatePair>[];
    final snapshots = <DiveMergeSnapshot>[];
    var failed = 0;
    for (final (i, pair) in pairs.indexed) {
      try {
        final outcome = await _consolidation.apply(
          targetDiveId: pair.keepDiveId,
          secondaryDiveIds: [pair.mergeDiveId],
          placements: {pair.mergeDiveId: pair.placementSeconds},
        );
        merged.add(pair);
        snapshots.add(outcome.snapshot);
      } catch (e, st) {
        failed++;
        _log.error(
          'Merging a profile duplicate failed',
          error: e,
          stackTrace: st,
        );
      }
      onProgress?.call(i + 1, pairs.length);
    }
    return ProfileDuplicateMergeResult(
      merged: merged,
      failed: failed,
      snapshots: snapshots,
    );
  }

  /// Takes every merge of [result] back, the last one first. Returns whether
  /// all of them could be.
  Future<bool> undo(ProfileDuplicateMergeResult result) async {
    var whole = true;
    for (final snapshot in result.snapshots.reversed) {
      try {
        await _consolidation.undo(snapshot);
      } catch (e, st) {
        whole = false;
        _log.error(
          'Undoing a profile duplicate merge failed',
          error: e,
          stackTrace: st,
        );
      }
    }
    return whole;
  }
}
