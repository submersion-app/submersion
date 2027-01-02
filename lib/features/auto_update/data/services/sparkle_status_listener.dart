import 'package:auto_updater/auto_updater.dart';

import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

/// Where [SparkleStatusListener]s are registered: the auto_updater plugin in
/// the app, a fake in tests, which cannot reach the plugin's event channel.
abstract interface class UpdaterEventSource {
  void addListener(UpdaterListener listener);
  void removeListener(UpdaterListener listener);
}

/// The auto_updater plugin's own listener registry.
class AutoUpdaterEventSource implements UpdaterEventSource {
  const AutoUpdaterEventSource();

  @override
  void addListener(UpdaterListener listener) =>
      autoUpdater.addListener(listener);

  @override
  void removeListener(UpdaterListener listener) =>
      autoUpdater.removeListener(listener);
}

/// Turns what Sparkle (macOS) and WinSparkle (Windows) report through the
/// auto_updater plugin into [UpdateStatus].
///
/// Their check calls return before the check is done, so these events are the
/// only word of its outcome, including for checks they schedule themselves.
/// Sparkle's events carry the appcast item; WinSparkle's carry nothing, so its
/// statuses have no version.
class SparkleStatusListener with UpdaterListener {
  SparkleStatusListener(this._onStatus, {void Function(UpdaterError?)? onError})
    : _onError = onError;

  final void Function(UpdateStatus status) _onStatus;
  final void Function(UpdaterError?)? _onError;

  /// Sparkle sends this once the feed has loaded, just before found or not
  /// found, so it adds nothing a status could show.
  @override
  void onUpdaterCheckingForUpdate(Appcast? appcast) {}

  @override
  void onUpdaterUpdateAvailable(AppcastItem? appcastItem) =>
      _onStatus(UpdateAvailable(version: _version(appcastItem)));

  @override
  void onUpdaterUpdateNotAvailable(UpdaterError? error) =>
      _onStatus(const UpToDate());

  @override
  void onUpdaterUpdateDownloaded(AppcastItem? appcastItem) =>
      _onStatus(ReadyToInstall(version: _version(appcastItem)));

  /// Sparkle: the update will install when the app quits. WinSparkle: its
  /// installer is about to run.
  @override
  void onUpdaterBeforeQuitForUpdate(AppcastItem? appcastItem) =>
      _onStatus(ReadyToInstall(version: _version(appcastItem)));

  @override
  void onUpdaterError(UpdaterError? error) {
    _onError?.call(error);
    _onStatus(UpdateError(message: error?.message ?? ''));
  }

  static String? _version(AppcastItem? item) {
    for (final candidate in [item?.displayVersionString, item?.versionString]) {
      final trimmed = candidate?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }
}
