import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/presentation/providers/download_phone_points_provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Whether this device has a position receiver worth asking during a
/// download: Android and iOS. A desktop position comes from Wi-Fi at best
/// (issue #5967). A provider so tests can stand in for a phone.
final phoneLocationAvailableProvider = Provider<bool>(
  (ref) => !HostPlatform.isWeb && HostPlatform.isMobile,
);

/// Set once a download asked for the location permission, on this device
/// (a permission belongs to the device, not to a profile).
const kDownloadLocationPermissionAskedKey =
    'download_location_permission_asked';

/// A [DownloadSiteLinker] for one dive computer download wizard, over the
/// app's providers (issue #5967).
DownloadSiteLinker downloadSiteLinkerFor(Ref ref) => DownloadSiteLinker(
  settings: () {
    final settings = ref.read(settingsProvider);
    return (
      enabled: settings.autoAssignSiteOnDownload,
      usePhone: settings.usePhoneLocationForSite,
      radiusMeters: settings.siteMatchSensitivity.thresholds.innerRadiusMeters,
    );
  },
  assignerFor: (radiusMeters, fix) => DownloadSiteAssigner.fromRepositories(
    diveRepository: ref.read(diveRepositoryProvider),
    siteRepository: ref.read(siteRepositoryProvider),
    radiusMeters: radiusMeters,
    phoneFix: fix,
  ),
  recordPhonePoints: (points) => ref
      .read(downloadPhonePointsProvider.notifier)
      .update((current) => {...current, ...points}),
  phoneAvailable: ref.read(phoneLocationAvailableProvider),
  captureFactory: () {
    final prefs = ref.read(sharedPreferencesProvider);
    return DownloadPhoneFixCapture(
      openStream: () => geolocatorPhoneFixes(
        mayAsk: !(prefs.getBool(kDownloadLocationPermissionAskedKey) ?? false),
        onAsked: () => prefs.setBool(kDownloadLocationPermissionAskedKey, true),
      ),
    );
  },
);
