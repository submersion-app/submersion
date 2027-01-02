import 'dart:async';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_status_listener.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_updater_controls.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

class SparkleUpdateService extends UpdateService {
  static final _log = LoggerService.forClass(SparkleUpdateService);

  final String feedUrl;
  final UpdaterEventSource _events;
  final SparkleUpdaterControls _controls;

  /// Whether this platform has Sparkle (macOS) or WinSparkle (Windows).
  final bool _supported;
  bool _initialized = false;

  SparkleUpdateService({
    required this.feedUrl,
    UpdaterEventSource events = const AutoUpdaterEventSource(),
    SparkleUpdaterControls controls = const AutoUpdaterControls(),
    bool? supported,
  }) : _events = events,
       _controls = controls,
       _supported =
           supported ?? (HostPlatform.isMacOS || HostPlatform.isWindows);

  late final SparkleStatusListener _listener = SparkleStatusListener(
    _statuses.add,
    onError: (error) {
      _log.error(
        'Native update check failed',
        error: error == null
            ? 'native updater reported an error without details'
            : LoggerService.sanitizeDiagnostic(error),
      );
    },
  );

  /// Registers with the plugin only while someone listens, so building the
  /// service never touches the plugin's event channel.
  late final StreamController<UpdateStatus> _statuses =
      StreamController<UpdateStatus>.broadcast(
        onListen: () => _events.addListener(_listener),
        onCancel: () => _events.removeListener(_listener),
      );

  @override
  Stream<UpdateStatus> get statusChanges => _statuses.stream;

  @override
  void dispose() {
    _events.removeListener(_listener);
    unawaited(_statuses.close());
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await _controls.configure(feedUrl);
    _initialized = true;
  }

  @override
  Future<UpdateStatus> checkForUpdate() async {
    if (!_supported) return const UpToDate();

    try {
      await _ensureInitialized();
      await _controls.checkInBackground();
      // Sparkle handles the entire UI flow natively. We return UpToDate here
      // because Sparkle manages its own dialogs and download progress.
      // The native framework will show update UI if an update is available.
      return const UpToDate();
    } catch (e, stackTrace) {
      _log.error(
        'Update check failed while using Sparkle/WinSparkle',
        error: LoggerService.sanitizeDiagnostic(e),
        stackTrace: stackTrace,
      );
      return UpdateError(message: e.toString());
    }
  }

  @override
  Future<UserUpdateCheck> checkForUpdateInteractively() async {
    if (!_supported) return const UserUpdateCheck(UpToDate());

    try {
      await _ensureInitialized();
      // Shows Sparkle's native "checking for updates" window with a spinner,
      // then the update prompt or the "up to date" message. While a silent
      // background download runs, the plugin holds the check until it ends.
      final checkedNow = await _controls.checkForUser();
      return UserUpdateCheck(
        const UpToDate(),
        heldForBackgroundSession: !checkedNow,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Interactive update check failed while using Sparkle/WinSparkle',
        error: LoggerService.sanitizeDiagnostic(e),
        stackTrace: stackTrace,
      );
      return UserUpdateCheck(UpdateError(message: e.toString()));
    }
  }
}
