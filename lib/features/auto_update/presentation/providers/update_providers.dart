import 'dart:async';
import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/app_version.dart';
import 'package:submersion/features/auto_update/data/repositories/update_preferences.dart';
import 'package:submersion/features/auto_update/data/services/github_update_service.dart';
import 'package:submersion/features/auto_update/data/services/linux_install_method_reader.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_update_service.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/linux_install_method.dart';
import 'package:submersion/features/auto_update/domain/linux_upgrade_command.dart';
import 'package:submersion/features/auto_update/domain/entities/release_channel.dart';
import 'package:submersion/features/auto_update/domain/entities/update_channel.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// GitHub repository coordinates for update checks.
const _githubOwner = 'submersion-app';
const _githubRepo = 'submersion';

/// Repository holding per-merge beta releases (superset appcast + artifacts).
const _betaRepo = 'beta-builds';

/// Appcast feed URL for Sparkle/WinSparkle (macOS + Windows) per channel.
/// The beta feed is a superset (beta items first, stable items appended), so
/// a device switched back to stable still walks forward onto the next stable.
String appcastUrlFor(ReleaseChannel channel) => switch (channel) {
  ReleaseChannel.stable =>
    'https://github.com/$_githubOwner/$_githubRepo/releases/latest/download/appcast.xml',
  ReleaseChannel.beta =>
    'https://github.com/$_githubOwner/$_betaRepo/releases/latest/download/appcast-beta.xml',
};

/// GitHub repo polled by the non-Sparkle updater (Linux/Android) per channel.
String githubRepoFor(ReleaseChannel channel) => switch (channel) {
  ReleaseChannel.stable => _githubRepo,
  ReleaseChannel.beta => _betaRepo,
};

/// Platform-specific asset suffix for GitHub Releases downloads.
String get _platformSuffix {
  if (HostPlatform.isMacOS) return 'macOS.dmg';
  if (HostPlatform.isWindows) return 'Windows-Setup.exe';
  if (HostPlatform.isLinux) return 'Linux.tar.gz';
  if (HostPlatform.isAndroid) return 'Android.apk';
  return '';
}

/// Whether the current platform uses the Sparkle/WinSparkle engine.
bool get _useSparkleEngine => HostPlatform.isMacOS || HostPlatform.isWindows;

/// How this Linux copy was installed.
///
/// A provider rather than an inline Platform check, matching
/// isLinuxPlatformProvider in sync_providers.dart, so widget tests can simulate
/// each install method on any CI host. Non-Linux platforms report tarball: they
/// have their own update engines and never consult this.
final linuxInstallMethodProvider = Provider<LinuxInstallMethod>((ref) {
  if (!HostPlatform.isLinux) return LinuxInstallMethod.tarball;
  return LinuxInstallMethodReader(
    executablePath: HostPlatform.resolvedExecutable,
  ).read();
});

/// The package-manager command that upgrades this install, or null when no
/// package manager owns it (a tarball install, or any non-Linux platform).
final linuxUpgradeCommandProvider = Provider<String?>((ref) {
  return resolveUpgradeCommand(
    ref.watch(linuxInstallMethodProvider),
    exists: (path) => File(path).existsSync(),
  );
});

/// Update preferences provider.
final updatePreferencesProvider = Provider<UpdatePreferences>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return UpdatePreferences(prefs);
});

/// The user-selected release channel, re-evaluated when preferences reload.
final releaseChannelProvider = Provider<ReleaseChannel>((ref) {
  return ref.watch(updatePreferencesProvider).releaseChannel;
});

/// The platform-appropriate update service.
final updateServiceProvider = FutureProvider<UpdateService?>((ref) async {
  if (!UpdateChannelConfig.isAutoUpdateEnabled) return null;

  final channel = ref.watch(releaseChannelProvider);
  final packageInfo = await PackageInfo.fromPlatform();
  // Release tags are 4-segment (vX.Y.Z.N) while packageInfo.version is the
  // 3-segment marketing version; without the build number appended, a
  // current install always compares as older than its own release tag.
  final currentVersion = formatAppVersion(packageInfo);

  if (_useSparkleEngine) {
    final service = SparkleUpdateService(feedUrl: appcastUrlFor(channel));
    ref.onDispose(service.dispose);
    return service;
  }

  return GithubUpdateService(
    owner: _githubOwner,
    repo: githubRepoFor(channel),
    currentVersion: currentVersion,
    platformSuffix: _platformSuffix,
  );
});

/// Current update status. Triggers a check when first read if due.
final updateStatusProvider =
    StateNotifierProvider<UpdateStatusNotifier, UpdateStatus>((ref) {
      return UpdateStatusNotifier(ref);
    });

class UpdateStatusNotifier extends StateNotifier<UpdateStatus> {
  final Ref _ref;
  StreamSubscription<UpdateStatus>? _platformStatus;

  UpdateStatusNotifier(this._ref) : super(const UpToDate()) {
    // Follow what the platform updater reports (Sparkle, WinSparkle),
    // including checks it schedules itself, and the replacement service
    // built when the release channel changes.
    _ref.listen<AsyncValue<UpdateService?>>(
      updateServiceProvider,
      (_, next) => _followPlatformStatus(next.value),
      fireImmediately: true,
    );
    // Delay initial check to not block app startup
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) _checkIfDue();
    });
  }

  void _followPlatformStatus(UpdateService? service) {
    unawaited(_platformStatus?.cancel());
    _platformStatus = service?.statusChanges?.listen(_onPlatformStatus);
  }

  void _onPlatformStatus(UpdateStatus status) {
    if (!mounted) return;
    state = status;
    // Found or not found is the end of a check; an error, a download or a
    // queued install is not.
    if (status is UpToDate || status is UpdateAvailable) {
      unawaited(
        _ref.read(updatePreferencesProvider).setLastCheckTime(DateTime.now()),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_platformStatus?.cancel());
    super.dispose();
  }

  Future<void> _checkIfDue() async {
    final prefs = _ref.read(updatePreferencesProvider);
    if (!prefs.autoUpdateEnabled) return;
    if (!prefs.isDueForCheck) return;
    await checkForUpdate();
  }

  Future<void> checkForUpdate() async {
    final service = await _service();
    if (service == null) return;
    await _runCheck(service, service.checkForUpdate);
  }

  /// The update service, or null when there is none or it could not be
  /// built. A failure shows as an error: checks start fire-and-forget from a
  /// click, where a thrown error would go unseen.
  Future<UpdateService?> _service() async {
    try {
      return await _ref.read(updateServiceProvider.future);
    } catch (e) {
      if (mounted) state = UpdateError(message: e.toString());
      return null;
    }
  }

  /// User-initiated update check. Uses the platform's interactive UI
  /// (e.g. Sparkle's native dialog on macOS) when available.
  ///
  /// Hands the request over at once, even while a background check runs.
  /// Only the platform updater knows when its window can show: on macOS the
  /// vendored auto_updater_macos holds the request until Sparkle's background
  /// session ends, which Dart cannot see (#5346).
  ///
  /// Returns true when the updater holds the request that way. Nothing shows
  /// until the background download ends, so the caller says so (#5472).
  Future<bool> checkForUpdateInteractively() async {
    final service = await _service();
    if (service == null) return false;
    var held = false;
    await _runCheck(service, () async {
      final check = await service.checkForUpdateInteractively();
      held = check.heldForBackgroundSession;
      return check.status;
    });
    return held;
  }

  Future<void> _runCheck(
    UpdateService service,
    Future<UpdateStatus> Function() check,
  ) async {
    if (service.statusChanges != null) {
      // The call returns before the check is done, possibly held behind a
      // session the updater is already running (#5346); the outcome arrives
      // as a platform status. Only a failure to start is the call's to show.
      final result = await check();
      if (mounted && result is UpdateError) state = result;
      return;
    }

    state = const Checking();

    final result = await check();

    // Record the check time
    final prefs = _ref.read(updatePreferencesProvider);
    await prefs.setLastCheckTime(DateTime.now());

    if (mounted) {
      state = result;
    }
  }
}

/// Convenience provider: true when an update is available or ready.
final hasUpdateProvider = Provider<bool>((ref) {
  final status = ref.watch(updateStatusProvider);
  return status is UpdateAvailable || status is ReadyToInstall;
});
