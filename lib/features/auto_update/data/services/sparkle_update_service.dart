import 'dart:async';

import 'package:auto_updater/auto_updater.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_status_listener.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

class SparkleUpdateService extends UpdateService {
  final String feedUrl;
  final UpdaterEventSource _events;
  bool _initialized = false;

  SparkleUpdateService({
    required this.feedUrl,
    UpdaterEventSource events = const AutoUpdaterEventSource(),
  }) : _events = events;

  late final SparkleStatusListener _listener = SparkleStatusListener(
    _statuses.add,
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

    // Only initialize on macOS or Windows
    if (!HostPlatform.isMacOS && !HostPlatform.isWindows) return;

    await autoUpdater.setFeedURL(feedUrl);
    // Check every 4 hours (in seconds)
    await autoUpdater.setScheduledCheckInterval(4 * 60 * 60);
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
    } catch (e) {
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
    } catch (e) {
      return UpdateError(message: e.toString());
    }
  }
}
