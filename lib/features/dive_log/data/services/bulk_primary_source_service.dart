import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

/// What a bulk switch did, for its Undo.
class PrimarySourceSwitchResult {
  const PrimarySourceSwitchResult({
    required this.operationId,
    required this.switched,
    required this.failed,
  });

  /// The switch's one change log entry. Null when no dive was switched, or
  /// there is no database to log to.
  final String? operationId;

  /// The dives that were switched.
  final List<String> switched;

  /// How many dives were left as they were: the switch threw, or the source
  /// was gone by then.
  final int failed;
}

/// Sets the primary data source of several dives at once (issue #6318).
///
/// Every dive goes through the switch its own page makes, except that values
/// the diver set by hand stay. All of them are filed under one change log
/// entry, so one [undo] puts them back.
class BulkPrimarySourceService {
  BulkPrimarySourceService(this._dives);

  static const _log = LoggerService('BulkPrimarySourceService');

  final DiveRepository _dives;

  /// The computers [diveIds] can switch to.
  Future<List<PrimarySourceChoice>> choices(Set<String> diveIds) async =>
      primarySourceChoices(
        diveIds,
        await _dives.getDataSourcesForDives(diveIds.toList()),
      );

  /// Makes each source of [switches] its dive's primary. A dive that fails
  /// is counted and skipped; the others stay switched.
  Future<PrimarySourceSwitchResult> apply(
    List<PrimarySourceSwitch> switches, {
    void Function(int done)? onProgress,
  }) async {
    String? operationId;
    final switched = <String>[];
    var failed = 0;
    // run, not bulk: the label is what records the profile swap, and bulk
    // would join a scope already open under another one.
    await ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.setPrimarySource,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        for (final (index, (:diveId, :sourceId)) in switches.indexed) {
          try {
            final done = await _dives.setPrimaryDataSourceKeepingHandSet(
              diveId: diveId,
              computerReadingId: sourceId,
            );
            done ? switched.add(diveId) : failed++;
          } catch (error, stackTrace) {
            failed++;
            _log.warning(
              'Could not switch the primary source of dive $diveId',
              error: error,
              stackTrace: stackTrace,
            );
          }
          onProgress?.call(index + 1);
        }
      },
    );
    _refreshDerived(switched);
    return PrimarySourceSwitchResult(
      operationId: switched.isEmpty ? null : operationId,
      switched: List.unmodifiable(switched),
      failed: failed,
    );
  }

  /// Puts back what [result] switched. Returns whether all of it came back.
  Future<bool> undo(PrimarySourceSwitchResult result) async {
    final whole = await undoChangeLogOperation(result.operationId);
    _refreshDerived(result.switched);
    return whole;
  }

  /// Another source's samples drive these dives now: their findings and what
  /// is worked out from the profile are found again, as after the dive
  /// page's Set as primary.
  void _refreshDerived(List<String> diveIds) {
    if (diveIds.isEmpty) return;
    scheduleQualityScan(diveIds);
    scheduleSensorSummaryRefresh(diveIds, force: true);
    scheduleDerivedMetricsRefresh(diveIds, force: true);
  }
}
