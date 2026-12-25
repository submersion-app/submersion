import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_site_linker_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/deferred_settings_notifier.dart';
import '../../../../helpers/test_database.dart';
import 'auto_connect_test_support.dart';

/// Counts what the linker asks of the phone, which never answers.
class _CountingGeolocator extends GeolocatorPlatform
    with MockPlatformInterfaceMixin {
  int serviceChecks = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return false;
  }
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
}
