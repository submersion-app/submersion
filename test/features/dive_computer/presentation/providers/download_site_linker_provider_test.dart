import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_site_linker_provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/download_phone_points_provider.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/deferred_settings_notifier.dart';
import '../../../../helpers/test_database.dart';
import 'auto_connect_test_support.dart';

/// Counts what the linker asks of the phone. Location is off, unless
/// [position] gives one to a diver who grants the permission when asked.
class _CountingGeolocator extends GeolocatorPlatform
    with MockPlatformInterfaceMixin {
  int serviceChecks = 0;
  int permissionRequests = 0;
  Position? position;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return position != null;
  }

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.denied;

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return LocationPermission.whileInUse;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      Stream.value(position!);
}

final _linkerProvider = Provider((ref) => downloadSiteLinkerFor(ref));

/// Issue #5967: when a download wizard asks the phone for its position.
void main() {
  final defaultGeolocator = GeolocatorPlatform.instance;
  late _CountingGeolocator geolocator;
  late FakeDownloadNotifier download;
  late DeferredSettingsNotifier settings;
  late ProviderContainer container;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    geolocator = _CountingGeolocator();
    GeolocatorPlatform.instance = geolocator;
    download = FakeDownloadNotifier();
    settings = DeferredSettingsNotifier();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        phoneLocationAvailableProvider.overrideWithValue(true),
        settingsProvider.overrideWith((ref) => settings),
        downloadNotifierProvider.overrideWith((ref) => download),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() async {
    GeolocatorPlatform.instance = defaultGeolocator;
    await tearDownTestDatabase();
  });

  test('leaves the phone alone until the download starts', () async {
    settings.finishLoad(const AppSettings());
    container.listen(_linkerProvider, (_, _) {});
    await pumpEventQueue();
    // The scan step is asking for Bluetooth now.
    expect(geolocator.serviceChecks, 0);

    download.markDownloading();
    await pumpEventQueue();

    expect(geolocator.serviceChecks, 1);
  });

  test('honours a switched off phone location whose settings load after '
      'the download starts', () async {
    container.listen(_linkerProvider, (_, _) {});
    download.markDownloading();
    await pumpEventQueue();
    expect(geolocator.serviceChecks, 0);

    settings.finishLoad(const AppSettings(usePhoneLocationForSite: false));
    await pumpEventQueue();

    expect(geolocator.serviceChecks, 0);
  });

  test('remembers it asked, and keeps the phone position of a dive with no '
      'site around for the review', () async {
    final now = DateTime.now();
    geolocator.position = Position(
      latitude: 46.5,
      longitude: 7.5,
      timestamp: now,
      accuracy: 8,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    await DiveRepository().createDive(
      Dive(
        id: 'd1',
        dateTime: asWallClockUtc(now).subtract(const Duration(hours: 1)),
      ),
    );
    settings.finishLoad(const AppSettings());
    final linker = container.read(_linkerProvider);
    download.markDownloading();
    await pumpEventQueue();

    expect(geolocator.permissionRequests, 1);
    expect(
      container
          .read(sharedPreferencesProvider)
          .getBool(kDownloadLocationPermissionAskedKey),
      isTrue,
    );

    final result = await linker.link(
      const UnifiedImportResult(
        importedCounts: {},
        consolidatedCount: 0,
        skippedCount: 0,
        importedDiveIds: ['d1'],
        newestDownloadedDiveId: 'd1',
      ),
    );

    expect(result.linked, isEmpty);
    expect(
      container.read(downloadPhonePointsProvider)['d1'],
      const GeoPoint(46.5, 7.5),
    );
  });
}
