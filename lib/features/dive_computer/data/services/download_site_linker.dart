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

/// The download's switches, read when the download starts and again when the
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

/// Reverts what the change-log operation [operationId] did to [diveIds]. A
/// value the diver changed since stays, and so does anything the log does
/// not hold.
Future<void> _defaultUndoOperation(
  String operationId,
  Set<String> diveIds,
) async {
  await undoChangeLogOperation(
    operationId,
    onlyRoots: {for (final id in diveIds) (table: 'dives', id: id)},
    includeChangedSince: false,
  );
}

/// One download wizard's automatic site link (issue #5967): starts the
/// phone's position capture with the download, links the written dives once
/// the import is done, and undoes it from the summary.
class DownloadSiteLinker {
  DownloadSiteLinker({
    required DownloadSiteLinkSettings Function() settings,
    required Future<void> Function() settingsLoaded,
    required DownloadSiteAssigner Function(double radiusMeters, PhoneFix? fix)
    assignerFor,
    required void Function(Map<String, GeoPoint> points) recordPhonePoints,
    this.phoneAvailable = false,
    DownloadPhoneFixCapture Function()? captureFactory,
    ChangeLogRunner? changeLog,
    Future<void> Function(String operationId, Set<String> diveIds)?
    undoOperation,
  }) : _settings = settings,
       _settingsLoaded = settingsLoaded,
       _assignerFor = assignerFor,
       _recordPhonePoints = recordPhonePoints,
       _captureFactory = captureFactory ?? DownloadPhoneFixCapture.new,
       _changeLog = changeLog ?? _defaultChangeLog,
       _undoOperation = undoOperation ?? _defaultUndoOperation;

  final DownloadSiteLinkSettings Function() _settings;

  /// Completes once [_settings] gives the diver's own choices. Until then it
  /// gives the defaults, with both switches on, or the previous profile's.
  final Future<void> Function() _settingsLoaded;
  final DownloadSiteAssigner Function(double radiusMeters, PhoneFix? fix)
  _assignerFor;
  final void Function(Map<String, GeoPoint> points) _recordPhonePoints;
  final DownloadPhoneFixCapture Function() _captureFactory;
  final ChangeLogRunner _changeLog;
  final Future<void> Function(String operationId, Set<String> diveIds)
  _undoOperation;

  /// Whether this device can give a phone position at all: Android and iOS.
  final bool phoneAvailable;

  DownloadPhoneFixCapture? _capture;
  DownloadSiteAssigner? _assigner;
  String? _operationId;

  /// A [start] is waiting for the settings.
  bool _starting = false;

  /// The download has ended and none runs since: see [downloadEnded].
  bool _downloadEnded = false;

  /// Set once a position could no longer be used: the link ran, or the
  /// wizard went away.
  bool _ended = false;

  /// Starts the phone's position capture for a download, when both switches
  /// are on and the device has a receiver. A download tried again starts it
  /// afresh: the diver may have moved since the last one, so a position from
  /// then no longer counts. Never throws.
  ///
  /// It may ask for the location permission, so call it once every other
  /// permission the download needs is settled: Android answers one request
  /// at a time, and drops a second without an answer.
  Future<void> start() async {
    _downloadEnded = false;
    if (_starting || _ended || !phoneAvailable) return;
    _starting = true;
    try {
      try {
        await _settingsLoaded();
      } finally {
        _starting = false;
      }
      if (_ended) return;
      final settings = _settings();
      if (!settings.enabled || !settings.usePhone) return;
      final capture = _capture ??= _captureFactory();
      final started = capture.start();
      // It ended while the settings were still loading.
      if (_downloadEnded) capture.settleFor(settings.radiusMeters);
      await started;
    } catch (e, stackTrace) {
      // Without the diver's own choice the phone is left alone.
      _log.warning(
        'Could not start the phone position capture',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// The download is over, whatever came of it, while the diver reviews the
  /// dives. The phone may leave the site from now on, so its position is
  /// settled: the one held when that is accurate enough to be used, else the
  /// next one that is.
  void downloadEnded() {
    _downloadEnded = true;
    _capture?.settleFor(_settings().radiusMeters);
  }

  /// Links the dives [result] wrote as new, each profile against its own
  /// sites; [activeDiverId] owns [UnifiedImportResult.importedDiveIds].
  /// Ends the phone capture. Never throws.
  Future<AutoSiteAssignment> link(
    UnifiedImportResult result, {
    String? activeDiverId,
  }) async {
    _ended = true;
    try {
      final capture = _capture;
      await capture?.stop();
      await _settingsLoaded();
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
        () => assigner.assign(
          profiles,
          newestDiveId: result.newestDownloadedDiveId,
        ),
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

  /// Undoes what [link] linked, for the dives still on the site it chose:
  /// one the diver gave another site since, or deleted, is left as it is.
  ///
  /// Reverts the link's change-log operation first, which also takes back
  /// what the site brought along. Logging never blocks a write, so the log
  /// may hold less than was written, or nothing: whatever is still linked
  /// afterwards is unlinked here. A dive placed by the phone keeps that
  /// position for the site review, also when this fails part way: a second
  /// try no longer sees the dives the first one unlinked. Throws when a
  /// write fails.
  Future<void> undo(List<AutoAssignedDive> linked) async {
    final assigner = _assigner;
    final operationId = _operationId;
    if (assigner == null || operationId == null) return;
    final undoing = await assigner.stillLinked(linked);
    if (undoing.isEmpty) return;
    // Before any write. The review passes over a dive that still has a
    // located site, so a position kept for one does no harm.
    final phonePoints = {
      for (final entry in undoing)
        if (entry.source == AutoSitePointSource.phone)
          entry.diveId: entry.point,
    };
    if (phonePoints.isNotEmpty) _recordPhonePoints(phonePoints);
    await _undoOperation(operationId, {
      for (final entry in undoing) entry.diveId,
    });
    final left = await assigner.stillLinked(undoing);
    if (left.isNotEmpty) {
      await _changeLog(
        ChangeLogLabels.undoAutoSiteLink,
        const Uuid().v4(),
        () => assigner.undo(left),
      );
    }
  }

  /// Stops the phone capture when the wizard goes away.
  Future<void> dispose() async {
    _ended = true;
    await _capture?.stop();
  }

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
