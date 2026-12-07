import 'package:flutter/services.dart';

import 'package:auto_updater/auto_updater.dart';

/// The calls SparkleUpdateService makes to the auto_updater plugin.
///
/// The app uses the plugin itself; tests use a fake, since they cannot reach
/// the plugin's channels.
abstract interface class SparkleUpdaterControls {
  /// Points the updater at [feedUrl] and sets its schedule.
  Future<void> configure(String feedUrl);

  /// Starts a check that shows nothing unless an update is found.
  Future<void> checkInBackground();

  /// Starts a check that shows the updater's window. Returns false when the
  /// updater holds it until a background check or download ends (#5472).
  Future<bool> checkForUser();
}

/// The auto_updater plugin's own calls.
class AutoUpdaterControls implements SparkleUpdaterControls {
  const AutoUpdaterControls();

  /// The plugin's method channel. Its Dart API drops what a call returns, and
  /// the vendored macOS plugin answers a user check with whether it held it.
  static const _channel = MethodChannel('dev.leanflutter.plugins/auto_updater');

  /// Sparkle's scheduled check interval: every 4 hours, in seconds.
  static const _checkInterval = 4 * 60 * 60;

  @override
  Future<void> configure(String feedUrl) async {
    await autoUpdater.setFeedURL(feedUrl);
    await autoUpdater.setScheduledCheckInterval(_checkInterval);
  }

  @override
  Future<void> checkInBackground() =>
      autoUpdater.checkForUpdates(inBackground: true);

  /// WinSparkle's plugin answers true whatever happens, so only macOS can
  /// report a held check.
  @override
  Future<bool> checkForUser() async {
    final checkedNow = await _channel.invokeMethod<bool>('checkForUpdates', {
      'inBackground': false,
    });
    return checkedNow ?? true;
  }
}
