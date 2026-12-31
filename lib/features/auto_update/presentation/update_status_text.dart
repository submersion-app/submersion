import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How an update status reads, in the Settings updates card and the update
/// banner alike.
///
/// WinSparkle reports updates without a version and errors without a message,
/// so both have wording of their own.
String updateStatusText(UpdateStatus status, AppLocalizations l10n) {
  return switch (status) {
    UpToDate() => l10n.settings_updates_upToDate,
    Checking() => l10n.settings_updates_checking,
    UpdateAvailable(:final version) =>
      version == null
          ? l10n.settings_updates_updateAvailable
          : l10n.settings_updates_versionAvailable(version),
    Downloading(:final progress) => l10n.settings_updates_downloading(
      (progress * 100).toInt().toString(),
    ),
    ReadyToInstall(:final version) =>
      version == null
          ? l10n.settings_updates_updateReadyToInstall
          : l10n.settings_updates_readyToInstall(version),
    UpdateError(:final message) =>
      message.isEmpty
          ? l10n.settings_updates_checkFailed
          : l10n.settings_updates_error(message),
  };
}
