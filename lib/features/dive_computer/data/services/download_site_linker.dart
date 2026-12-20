import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';

const _log = LoggerService('DownloadSiteLinker');

/// The download's switches, read when the wizard opens and again when the
/// dives are written.
typedef DownloadSiteLinkSettings = ({
  bool enabled,
  bool usePhone,
  double radiusMeters,
});

/// Runs a body as the change-log operation [operationId] under [label].
typedef ChangeLogRunner =
    Future<T> Function<T>(
      String label,
      String operationId,
      Future<T> Function() body,
    );

Future<T> _defaultChangeLog<T>(
  String label,
  String operationId,
  Future<T> Function() body,
) => ChangeLogScope.automatic(
  DatabaseService.instance.databaseOrNull,
  label: label,
  operationId: operationId,
  body: body,
);

/// One download wizard's automatic site link (issue #5967): starts the
/// phone's position capture when the wizard opens, links the written dives
/// once the import is done, and undoes it from the summary.
class DownloadSiteLinker {
  DownloadSiteLinker({
    required DownloadSiteLinkSettings Function() settings,
    required DownloadSiteAssigner Function(double radiusMeters, PhoneFix? fix)
    assignerFor,
    required void Function(Map<String, GeoPoint> points) recordPhonePoints,
    this.phoneAvailable = false,
    DownloadPhoneFixCapture Function()? captureFactory,
    ChangeLogRunner? changeLog,
    Future<bool> Function(String operationId)? undoOperation,
  }) : _settings = settings,
       _assignerFor = assignerFor,
       _recordPhonePoints = recordPhonePoints,
       _captureFactory = captureFactory ?? DownloadPhoneFixCapture.new,
       _changeLog = changeLog ?? _defaultChangeLog,
       _undoOperation = undoOperation ?? undoChangeLogOperation;

  final DownloadSiteLinkSettings Function() _settings;
  final DownloadSiteAssigner Function(double radiusMeters, PhoneFix? fix)
  _assignerFor;
  final void Function(Map<String, GeoPoint> points) _recordPhonePoints;
  final DownloadPhoneFixCapture Function() _captureFactory;
  final ChangeLogRunner _changeLog;
  final Future<bool> Function(String operationId) _undoOperation;

  /// Whether this device can give a phone position at all: Android and iOS.
  final bool phoneAvailable;

  DownloadPhoneFixCapture? _capture;
  DownloadSiteAssigner? _assigner;
  String? _operationId;

  /// Starts the phone's position capture when both switches are on and the
  /// device has a receiver. Never throws.
  void start() {
    if (_capture != null || !phoneAvailable) return;
    final settings = _settings();
    if (!settings.enabled || !settings.usePhone) return;
    final capture = _captureFactory();
    _capture = capture;
    capture.start();
  }

  /// Links the dives [result] wrote as new, each profile against its own
  /// sites; [activeDiverId] owns [UnifiedImportResult.importedDiveIds].
  /// Ends the phone capture. Never throws.
  Future<AutoSiteAssignment> link(
    UnifiedImportResult result, {
    String? activeDiverId,
  }) async {
    try {
      final capture = _capture;
      await capture?.stop();
      final settings = _settings();
      if (!settings.enabled) return AutoSiteAssignment.empty;
      final profiles = _profilesOf(result, activeDiverId);
      if (profiles.isEmpty) return AutoSiteAssignment.empty;
      final assigner = _assignerFor(
        settings.radiusMeters,
        settings.usePhone ? capture?.bestFix : null,
      );
      _assigner = assigner;
      // One operation of its own, so Undo can revert everything a link
      // wrote: the site and what it brought along (water type, entry and
      // exit, dive types).
      final operationId = const Uuid().v4();
      _operationId = operationId;
      final assignment = await _changeLog(
        ChangeLogLabels.autoSiteLink,
        operationId,
        () => assigner.assign(profiles),
      );
      if (assignment.phonePoints.isNotEmpty) {
        _recordPhonePoints(assignment.phonePoints);
      }
      return assignment;
    } catch (e, stackTrace) {
      // The dives are imported; the review page can still place them.
      _log.warning(
        'Automatic site link failed',
        error: e,
        stackTrace: stackTrace,
      );
      return AutoSiteAssignment.empty;
    }
  }

  /// Undoes what [link] linked: reverts its change-log operation, and where
  /// that could not bring everything back (no log to read, a dive changed
  /// since), unlinks the dives still pointing at the chosen site. A dive
  /// placed by the phone keeps that position for the site review. Throws
  /// when a write fails.
  Future<void> undo(List<AutoAssignedDive> linked) async {
    final assigner = _assigner;
    final operationId = _operationId;
    if (assigner == null || operationId == null || linked.isEmpty) return;
    final whole = await _undoOperation(operationId);
    if (!whole) {
      await _changeLog(
        ChangeLogLabels.undoAutoSiteLink,
        const Uuid().v4(),
        () => assigner.undo(linked),
      );
    }
    final phonePoints = {
      for (final entry in linked)
        if (entry.source == AutoSitePointSource.phone)
          entry.diveId: entry.point,
    };
    if (phonePoints.isNotEmpty) _recordPhonePoints(phonePoints);
  }

  /// Stops the phone capture when the wizard goes away.
  Future<void> dispose() async => _capture?.stop();

  /// The new dives of [result] by profile: the active profile's
  /// [UnifiedImportResult.importedDiveIds], and each profile's own when a
  /// download went to another one. Dives merged into existing ones are
  /// left out: their site is the diver's already.
  static List<DownloadedDivesOfProfile> _profilesOf(
    UnifiedImportResult result,
    String? activeDiverId,
  ) {
    final seen = <String>{};
    final profiles = <DownloadedDivesOfProfile>[];
    void add(String? diverId, List<String> ids) {
      final fresh = [
        for (final id in ids)
          if (seen.add(id)) id,
      ];
      if (fresh.isNotEmpty) profiles.add((diverId: diverId, diveIds: fresh));
    }

    add(
      activeDiverId == null || activeDiverId.isEmpty ? null : activeDiverId,
      result.importedDiveIds,
    );
    for (final outcome in result.diverOutcomes) {
      add(outcome.diverId, outcome.diveIds);
    }
    return profiles;
  }
}
