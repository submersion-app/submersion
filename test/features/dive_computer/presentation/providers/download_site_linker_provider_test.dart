import 'dart:async';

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
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/features/dive_sites/presentation/providers/download_phone_points_provider.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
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

  /// The diver's answer to the prompt, for this once: [checkPermission]
  /// reads as denied again at the next download.
  LocationPermission answer = LocationPermission.whileInUse;

  /// The running stream, when set; otherwise [position] once, then done.
  Stream<Position>? positions;

  /// Google's Location Accuracy is off and the diver declines its dialog,
  /// which only a request to the receiver itself does without.
  bool declinesAccuracyDialog = false;
  int accuracyDialogs = 0;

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
    return answer;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    final receiverOnly =
        locationSettings is AndroidSettings &&
        locationSettings.forceLocationManager;
    if (declinesAccuracyDialog && !receiverOnly) {
      accuracyDialogs++;
      return Stream.error(const LocationServiceDisabledException());
    }
    return positions ?? Stream.value(position!);
  }
}

Position _positionAt(double latitude, {required double accuracy}) => Position(
  latitude: latitude,
  longitude: 7.5,
  timestamp: DateTime.now(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

const _oneDive = UnifiedImportResult(
  importedCounts: {},
  consolidatedCount: 0,
  skippedCount: 0,
  importedDiveIds: ['d1'],
  newestDownloadedDiveId: 'd1',
);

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

  Future<void> createRecentDive() => DiveRepository().createDive(
    Dive(
      id: 'd1',
      dateTime: asWallClockUtc(
        DateTime.now(),
      ).subtract(const Duration(hours: 1)),
    ),
  );

  /// One download, from a wizard opened for it.
  Future<void> downloadOnce() async {
    container.invalidate(_linkerProvider);
    container.read(_linkerProvider);
    download.markDownloading();
    await pumpEventQueue();
    download.finish();
    await pumpEventQueue();
  }

  test('asks again once a permission given for one time has lapsed', () async {
    settings.finishLoad(const AppSettings());
    geolocator.position = _positionAt(46.5, accuracy: 8);

    await downloadOnce();
    expect(geolocator.permissionRequests, 1);
    await downloadOnce();
    expect(geolocator.permissionRequests, 2);
  });

  test('does not ask again a diver who said no', () async {
    settings.finishLoad(const AppSettings());
    geolocator
      ..position = _positionAt(46.5, accuracy: 8)
      ..answer = LocationPermission.denied;

    await downloadOnce();
    await downloadOnce();

    expect(geolocator.permissionRequests, 1);
    expect(
      container
          .read(sharedPreferencesProvider)
          .getBool(kDownloadLocationDeclinedKey),
      isTrue,
    );
  });

  test("shows Google's accuracy dialog only until it is declined", () async {
    settings.finishLoad(const AppSettings());
    geolocator
      ..position = _positionAt(46.5, accuracy: 8)
      ..declinesAccuracyDialog = true;

    await downloadOnce();
    await downloadOnce();

    expect(geolocator.accuracyDialogs, 1);
    expect(
      container
          .read(sharedPreferencesProvider)
          .getBool(kDownloadLocationAccuracyDeclinedKey),
      isTrue,
    );
  });

  group('dives sent to another profile', () {
    // About 250 m from the dive: in reach of Relaxed, not of Strict.
    const reef = DiveSite(
      id: 'reef',
      name: 'Reef',
      location: GeoPoint(46.50225, 7.5),
      isShared: true,
    );
    const toBo = UnifiedImportResult(
      importedCounts: {},
      consolidatedCount: 0,
      skippedCount: 0,
      importedDiveIds: [],
      diverOutcomes: [
        DiverImportOutcome(
          diverId: 'bo',
          name: 'Bo',
          isNew: false,
          isActive: false,
          diveIds: ['d1'],
        ),
      ],
    );

    Future<AutoSiteAssignment> linkFor({
      required AppSettings active,
      required AppSettings bo,
    }) async {
      await DiverRepository().createDiver(
        Diver(
          id: 'bo',
          name: 'Bo',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      await DiverSettingsRepository().createSettingsForDiver(
        'bo',
        settings: bo,
      );
      await SiteRepository().createSite(reef);
      await DiveRepository().createDive(
        Dive(
          id: 'd1',
          diverId: 'bo',
          dateTime: DateTime.utc(2026, 7, 1, 13),
          exitLocation: const GeoPoint(46.5, 7.5),
        ),
      );
      settings.finishLoad(active);
      return container.read(_linkerProvider).link(toBo);
    }

    test('are linked with its settings, not the active ones', () async {
      final result = await linkFor(
        active: const AppSettings(autoAssignSiteOnDownload: false),
        bo: const AppSettings(
          siteMatchSensitivity: SiteMatchSensitivity.relaxed,
        ),
      );
      expect(result.linked.single.siteId, 'reef');
    });

    test('are left alone when it turned the link off', () async {
      final result = await linkFor(
        active: const AppSettings(
          siteMatchSensitivity: SiteMatchSensitivity.relaxed,
        ),
        bo: const AppSettings(autoAssignSiteOnDownload: false),
      );
      expect(result.linked, isEmpty);
    });

    test('are matched within its distance', () async {
      final result = await linkFor(
        active: const AppSettings(
          siteMatchSensitivity: SiteMatchSensitivity.relaxed,
        ),
        bo: const AppSettings(
          siteMatchSensitivity: SiteMatchSensitivity.strict,
        ),
      );
      expect(result.linked, isEmpty);
    });
  });

  test('takes no better position once the download has ended', () async {
    final positions = StreamController<Position>.broadcast();
    addTearDown(positions.close);
    geolocator
      ..position = _positionAt(46.5, accuracy: 14)
      ..positions = positions.stream;
    await createRecentDive();
    settings.finishLoad(const AppSettings());
    final linker = container.read(_linkerProvider);
    download.markDownloading();
    await pumpEventQueue();
    positions.add(_positionAt(46.5, accuracy: 14));
    await pumpEventQueue();

    download.finish();
    await pumpEventQueue();
    positions.add(_positionAt(46.6, accuracy: 9));
    await pumpEventQueue();
    await linker.link(_oneDive);

    expect(
      container.read(downloadPhonePointsProvider)['d1'],
      const GeoPoint(46.5, 7.5),
    );
  });

  test('keeps the phone position when the wizard closes during an '
      'undo', () async {
    geolocator.position = _positionAt(46.5, accuracy: 8);
    await SiteRepository().createSite(
      const DiveSite(
        id: 'reef',
        name: 'Reef',
        location: GeoPoint(46.5001, 7.5),
      ),
    );
    await createRecentDive();
    settings.finishLoad(const AppSettings());
    // As the wizard does: its provider lives in a scope of its own, which
    // goes with it.
    final wizard = ProviderContainer(
      parent: container,
      overrides: [_linkerProvider.overrideWith(downloadSiteLinkerFor)],
    );
    final linker = wizard.read(_linkerProvider);
    download.markDownloading();
    await pumpEventQueue();
    final result = await linker.link(_oneDive);
    expect(result.linked.single.siteId, 'reef');

    wizard.dispose();
    await linker.undo(result.linked);

    expect((await DiveRepository().getDiveById('d1'))!.site, isNull);
    expect(
      container.read(downloadPhonePointsProvider)['d1'],
      const GeoPoint(46.5, 7.5),
    );
  });

  test('links dives still being imported when the wizard closes', () async {
    // A Garmin's dives go on being imported without it.
    await SiteRepository().createSite(
      const DiveSite(
        id: 'reef',
        name: 'Reef',
        location: GeoPoint(46.5001, 7.5),
      ),
    );
    await DiveRepository().createDive(
      Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1, 13),
        exitLocation: const GeoPoint(46.5, 7.5),
      ),
    );
    settings.finishLoad(const AppSettings());
    final wizard = ProviderContainer(
      parent: container,
      overrides: [
        _linkerProvider.overrideWith(
          (ref) => downloadSiteLinkerFor(
            ref,
            read: container.read,
            withPhone: false,
          ),
        ),
      ],
    );
    final linker = wizard.read(_linkerProvider);

    wizard.dispose();
    final result = await linker.link(_oneDive);

    expect(result.linked.single.siteId, 'reef');
  });

  test('leaves the phone alone for a watch read by cable', () async {
    geolocator.position = _positionAt(46.5, accuracy: 8);
    settings.finishLoad(const AppSettings());
    final linker = container.read(
      Provider((ref) => downloadSiteLinkerFor(ref, withPhone: false)),
    );

    download.markDownloading();
    await pumpEventQueue();

    expect(linker.phoneAvailable, isFalse);
    expect(geolocator.serviceChecks, 0);
  });

  test('keeps the phone position of a dive with no site around for the '
      'review', () async {
    geolocator.position = _positionAt(46.5, accuracy: 8);
    await createRecentDive();
    settings.finishLoad(const AppSettings());
    final linker = container.read(_linkerProvider);
    download.markDownloading();
    await pumpEventQueue();

    final result = await linker.link(_oneDive);

    expect(result.linked, isEmpty);
    expect(
      container.read(downloadPhonePointsProvider)['d1'],
      const GeoPoint(46.5, 7.5),
    );
  });
}
