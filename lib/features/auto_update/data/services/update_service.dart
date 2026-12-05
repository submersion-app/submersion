import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

abstract class UpdateService {
  /// Background update check. May return [UpToDate] even when an update exists
  /// if the platform handles its own update UI (e.g. Sparkle on macOS).
  Future<UpdateStatus> checkForUpdate();

  /// User-initiated (foreground) update check. Shows platform-native UI when
  /// available. Default implementation delegates to [checkForUpdate].
  Future<UpdateStatus> checkForUpdateInteractively() => checkForUpdate();

  /// What the platform updater reports, for engines whose check calls return
  /// before the check is done (Sparkle, WinSparkle). Their outcome, and that of
  /// checks they schedule themselves, arrives here; the check calls then only
  /// report a failure to start, as an [UpdateError].
  ///
  /// Null when the check calls return the outcome themselves.
  Stream<UpdateStatus>? get statusChanges => null;

  /// Releases what the service holds. Called when the provider rebuilds it.
  void dispose() {}
}
