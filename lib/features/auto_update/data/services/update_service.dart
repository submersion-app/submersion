import 'package:equatable/equatable.dart';

import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

/// What became of a user's check for updates.
class UserUpdateCheck extends Equatable {
  const UserUpdateCheck(this.status, {this.heldForBackgroundSession = false});

  /// What the check call reports, as [UpdateService.checkForUpdate] does.
  final UpdateStatus status;

  /// The platform updater is busy with a background check or download, and
  /// runs this check once that ends (Sparkle on macOS). It shows nothing
  /// until then, so the app says the update is still downloading (#5472).
  final bool heldForBackgroundSession;

  @override
  List<Object?> get props => [status, heldForBackgroundSession];
}

abstract class UpdateService {
  /// Background update check. May return [UpToDate] even when an update exists
  /// if the platform handles its own update UI (e.g. Sparkle on macOS).
  Future<UpdateStatus> checkForUpdate();

  /// User-initiated (foreground) update check. Shows platform-native UI when
  /// available. Default implementation delegates to [checkForUpdate].
  Future<UserUpdateCheck> checkForUpdateInteractively() async =>
      UserUpdateCheck(await checkForUpdate());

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
