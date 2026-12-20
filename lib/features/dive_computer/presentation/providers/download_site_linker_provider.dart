import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/presentation/providers/download_phone_points_provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// A [DownloadSiteLinker] for one dive computer download wizard, over the
/// app's providers (issue #5967). The phone position is read on Android and
/// iOS only: a desktop position comes from Wi-Fi at best.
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
  phoneAvailable: !HostPlatform.isWeb && HostPlatform.isMobile,
);
