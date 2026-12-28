import 'dart:async';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/presentation/providers/download_phone_points_provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_of_diver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Whether this device has a position receiver worth asking during a
/// download: Android and iOS. A desktop position comes from Wi-Fi at best
/// (issue #5967). A provider so tests can stand in for a phone.
final phoneLocationAvailableProvider = Provider<bool>(
  (ref) => !HostPlatform.isWeb && HostPlatform.isMobile,
);

/// Set once the diver declined the location permission a download asked for,
/// on this device (a permission belongs to the device, not to a profile).
const kDownloadLocationDeclinedKey = 'download_location_declined';

/// Set once the diver declined Google's dialog that asks for its Location
/// Accuracy, on this device: the phone's own receiver is read from then on.
const kDownloadLocationAccuracyDeclinedKey =
    'download_location_accuracy_declined';

/// A [DownloadSiteLinker] for one dive computer download wizard, over the
/// app's providers (issue #5967).
///
/// It asks the phone for its position once the download starts, not as the
/// wizard opens: the scan step asks for Bluetooth then, and Android drops a
/// permission request made while another one is waiting for its answer. By
/// the time a download connects, every scan has had its answer.
///
/// [read] is for a wizard whose import goes on once it is closed: it reads
/// from a container that outlives [ref], which the link needs only then.
/// Without [withPhone] the phone is never asked, for a watch read by cable.
DownloadSiteLinker downloadSiteLinkerFor(
  Ref ref, {
  ProviderReader? read,
  bool withPhone = true,
}) {
  final readNow = read ?? ref.read;
  // Read now: a link or an undo still running when the diver leaves the
  // wizard records its positions afterwards, when [ref] can no longer be
  // used. The points belong to the app, so they outlive the wizard.
  final phonePoints = readNow(downloadPhonePointsProvider.notifier);
  final linker = DownloadSiteLinker(
    settings: () => _linkSettings(readNow(settingsProvider)),
    settingsFor: (diverId) async {
      final settings = await settingsOfDiver(
        readNow,
        diverId,
        fallbackNote: 'leaving its dives for the site review',
      );
      return settings == null ? null : _linkSettings(settings);
    },
    settingsLoaded: () => readNow(settingsProvider.notifier).settingsLoaded,
    assignerFor: (radiusMeters, fix) => DownloadSiteAssigner.fromRepositories(
      diveRepository: readNow(diveRepositoryProvider),
      siteRepository: readNow(siteRepositoryProvider),
      radiusMeters: radiusMeters,
      phoneFix: fix,
    ),
    recordPhonePoints: (points) =>
        phonePoints.update((current) => {...current, ...points}),
    phoneAvailable: withPhone && readNow(phoneLocationAvailableProvider),
    captureFactory: () {
      final prefs = readNow(sharedPreferencesProvider);
      return DownloadPhoneFixCapture(
        openStream: () => geolocatorPhoneFixes(
          mayAsk: !(prefs.getBool(kDownloadLocationDeclinedKey) ?? false),
          onDeclined: () => prefs.setBool(kDownloadLocationDeclinedKey, true),
          isRecording: () => readNow(gpsTrackRecorderProvider).isRecording,
          receiverOnly:
              prefs.getBool(kDownloadLocationAccuracyDeclinedKey) ?? false,
          onAccuracyDeclined: () =>
              prefs.setBool(kDownloadLocationAccuracyDeclinedKey, true),
        ),
      );
    },
  );
  if (linker.phoneAvailable) {
    ref.listen(downloadNotifierProvider.select((s) => s.isDownloading), (
      _,
      downloading,
    ) {
      if (downloading) {
        unawaited(linker.start());
      } else {
        linker.downloadEnded();
      }
    });
  }
  return linker;
}

DownloadSiteLinkSettings _linkSettings(AppSettings settings) => (
  enabled: settings.autoAssignSiteOnDownload,
  usePhone: settings.usePhoneLocationForSite,
  radiusMeters: settings.siteMatchSensitivity.thresholds.innerRadiusMeters,
);
