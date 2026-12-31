import 'package:auto_updater/auto_updater.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

class SparkleUpdateService extends UpdateService {
  static final _log = LoggerService.forClass(SparkleUpdateService);

  final String feedUrl;
  bool _initialized = false;
  bool _listenerRegistered = false;

  SparkleUpdateService({required this.feedUrl});

  Future<void> _ensureInitialized() async {
    if (_initialized) return;

    // Only initialize on macOS or Windows
    if (!HostPlatform.isMacOS && !HostPlatform.isWindows) return;

    await autoUpdater.setFeedURL(feedUrl);
    // Check every 4 hours (in seconds)
    await autoUpdater.setScheduledCheckInterval(4 * 60 * 60);
    if (!_listenerRegistered) {
      autoUpdater.addListener(_SparkleUpdateListener(_log));
      _listenerRegistered = true;
    }
    _initialized = true;
  }

  @override
  Future<UpdateStatus> checkForUpdate() async {
    if (!HostPlatform.isMacOS && !HostPlatform.isWindows) {
      return const UpToDate();
    }

    try {
      await _ensureInitialized();
      await autoUpdater.checkForUpdates(inBackground: true);
      // Sparkle handles the entire UI flow natively. We return UpToDate here
      // because Sparkle manages its own dialogs and download progress.
      // The native framework will show update UI if an update is available.
      return const UpToDate();
    } catch (e, stackTrace) {
      _log.error(
        'Update check failed while using Sparkle/WinSparkle',
        error: e,
        stackTrace: stackTrace,
      );
      return UpdateError(message: e.toString());
    }
  }

  @override
  Future<UpdateStatus> checkForUpdateInteractively() async {
    if (!HostPlatform.isMacOS && !HostPlatform.isWindows) {
      return const UpToDate();
    }

    try {
      await _ensureInitialized();
      // inBackground: false shows Sparkle's native "checking for updates"
      // dialog with spinner, then the update prompt or "up to date" message.
      await autoUpdater.checkForUpdates(inBackground: false);
      return const UpToDate();
    } catch (e, stackTrace) {
      _log.error(
        'Interactive update check failed while using Sparkle/WinSparkle',
        error: e,
        stackTrace: stackTrace,
      );
      return UpdateError(message: e.toString());
    }
  }
}

class _SparkleUpdateListener with UpdaterListener {
  final LoggerService _log;

  const _SparkleUpdateListener(this._log);

  @override
  void onUpdaterError(UpdaterError? error) {
    if (error == null) return;
    _log.error('Native update check failed', error: error);
  }

  @override
  void onUpdaterUpdateNotAvailable(UpdaterError? error) {
    // Sparkle reports a normal "no update" result through this callback too.
    // Only log it when it carries an actual error.
    if (error == null) return;
    _log.error('Native update check failed', error: error);
  }

  @override
  void onUpdaterBeforeQuitForUpdate(AppcastItem? appcastItem) {}

  @override
  void onUpdaterCheckingForUpdate(Appcast? appcast) {}

  @override
  void onUpdaterUpdateAvailable(AppcastItem? appcastItem) {}

  @override
  void onUpdaterUpdateDownloaded(AppcastItem? appcastItem) {}
}
