import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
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

/// Runs a body as one change-log operation under [label].
typedef ChangeLogRunner =
    Future<T> Function<T>(String label, Future<T> Function() body);

Future<T> _defaultChangeLog<T>(String label, Future<T> Function() body) =>
    ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.automatic,
      label: label,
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
  }) : _settings = settings,
       _assignerFor = assignerFor,
       _recordPhonePoints = recordPhonePoints,
       _captureFactory = captureFactory ?? DownloadPhoneFixCapture.new,
       _changeLog = changeLog ?? _defaultChangeLog;

  final DownloadSiteLinkSettings Function() _settings;
  final DownloadSiteAssigner Function(double radiusMeters, PhoneFix? fix)
  _assignerFor;
  final void Function(Map<String, GeoPoint> points) _recordPhonePoints;
  final DownloadPhoneFixCapture Function() _captureFactory;
  final ChangeLogRunner _changeLog;

  /// Whether this device can give a phone position at all: Android and iOS.
  final bool phoneAvailable;

  DownloadPhoneFixCapture? _capture;
  DownloadSiteAssigner? _assigner;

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
      final assignment = await _changeLog(
        ChangeLogLabels.autoSiteLink,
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

  /// Unlinks what [link] linked. Returns how many dives it unlinked;
  /// throws when a write fails.
  Future<int> undo(List<AutoAssignedDive> linked) {
    final assigner = _assigner;
    if (assigner == null || linked.isEmpty) return Future.value(0);
    return _changeLog(
      ChangeLogLabels.undoAutoSiteLink,
      () => assigner.undo(linked),
    );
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
