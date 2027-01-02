import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_computer/presentation/providers/discovery_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/download_step_widget.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/dc_adapter_steps.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/dc_no_direct_download_view.dart';
import 'package:submersion/features/universal_import/data/services/garmin_device_detector.dart';
import 'package:submersion/features/universal_import/data/services/garmin_mtp_source.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_import_adapter_deps.dart';
import '../../../universal_import/data/services/fake_garmin_mtp_source.dart';

// Issue #1858: a saved computer with no stored connection (a Garmin watch,
// a cloud or file-imported computer) has nothing to build a download device
// from. The step used to hand DownloadStepWidget a null device, which never
// starts and never errors, so "Preparing..." spun forever.

class _RecordingHostApi extends pigeon.DiveComputerHostApi {
  final List<String> calls = [];

  @override
  Future<void> startDiscovery(pigeon.TransportType transport) async {
    calls.add('startDiscovery');
  }

  @override
  Future<void> stopDiscovery() async {
    calls.add('stopDiscovery');
  }

  @override
  Future<void> startDownload(
    pigeon.DiscoveredDevice device,
    String? fingerprint,
    bool syncClock,
    int? cutoffSeconds,
  ) async {
    calls.add('startDownload');
  }

  @override
  Future<List<pigeon.DeviceDescriptor>> getDeviceDescriptors() async => [];

  @override
  Future<String> getLibdivecomputerVersion() async => '0.0.0';
}

class _IdleDiscoveryNotifier extends DiscoveryNotifier {
  _IdleDiscoveryNotifier({required super.service})
    : super(requiresRuntimePermissions: false);
}

DiveComputer _computer({
  required String manufacturer,
  required String model,
  String? connectionType,
  String? bluetoothAddress,
}) {
  final now = DateTime(2026, 10, 2);
  return DiveComputer(
    id: 'dc-1',
    diverId: 'diver-1',
    name: '$manufacturer $model',
    manufacturer: manufacturer,
    model: model,
    connectionType: connectionType,
    bluetoothAddress: bluetoothAddress,
    createdAt: now,
    updatedAt: now,
  );
}

/// A computer added over a USB cable on a desktop.
///
/// On that desktop it carries the port it was reached on. Sync strips the
/// port (it is host-local, `SyncDataSerializer` drops `bluetoothAddress`), so
/// the copy that arrives on another device has `connectionType: 'usb'` and no
/// stored address: pass no [port] for that shape.
DiveComputer _usbComputer({String? port}) => _computer(
  manufacturer: 'Suunto',
  model: 'Vyper',
  connectionType: 'usb',
  bluetoothAddress: port,
);

const _usbExplanation =
    'Suunto Vyper connects with a USB cable, which Submersion cannot use on '
    'iPhone or iPad. Download its dives with Submersion on a Mac, Windows or '
    'Linux computer, or import them from a file.';

class _Harness {
  /// [garminMtpSource] stands for the Windows Garmin reader (issue #4223),
  /// with [garminWatches] as what it detects. Null by default, so the
  /// tests do not depend on the platform they run on.
  _Harness({this.garminMtpSource, this.garminWatches = const []})
    : hostApi = _RecordingHostApi() {
    service = pigeon.DiveComputerService(hostApi: hostApi);
  }

  final GarminMtpSource? garminMtpSource;
  final List<GarminDevice> garminWatches;

  final _RecordingHostApi hostApi;
  final FakeImportAdapterDeps deps = FakeImportAdapterDeps();
  late final pigeon.DiveComputerService service;

  /// [forceFullDownload] is what "Re-import all dives" opens the step with.
  Widget build(DiveComputer computer, {bool forceFullDownload = false}) {
    final adapter = DiveComputerAdapter(
      importService: deps.importService,
      computerRepository: deps.computerRepo,
      diveRepository: deps.diveRepo,
      consolidationService: deps.consolidationService,
      diverId: 'diver-1',
      knownComputer: computer,
      forceFullDownload: forceFullDownload,
    );
    // The step sits on top of a parent page, as the real download route
    // does, so Done has somewhere to pop back to.
    final router = GoRouter(
      initialLocation: '/computer/download',
      routes: [
        GoRoute(
          path: '/computer',
          builder: (context, state) =>
              const Scaffold(body: Text('computer detail route')),
          routes: [
            GoRoute(
              path: 'download',
              builder: (context, state) => Scaffold(
                body: DcAdapterDownloadStep(
                  adapter: adapter,
                  knownComputer: computer,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/dive-computers/discover',
          builder: (context, state) =>
              Scaffold(body: Text('discover route ?${state.uri.query}')),
        ),
        GoRoute(
          path: '/transfer/import-wizard',
          builder: (context, state) => Scaffold(
            body: Text(
              state.uri.query.isEmpty
                  ? 'import wizard route'
                  : 'import wizard route ?${state.uri.query}',
            ),
          ),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        diveComputerServiceProvider.overrideWithValue(service),
        discoveryNotifierProvider.overrideWith(
          (ref) => _IdleDiscoveryNotifier(service: service),
        ),
        diveComputerRepositoryProvider.overrideWithValue(deps.computerRepo),
        deviceDescriptorsProvider.overrideWith((ref) async => []),
        firstSyncCutoffDefaultProvider.overrideWith((ref, _) async => null),
        garminMtpSourceProvider.overrideWithValue(garminMtpSource),
        garminDevicesProvider.overrideWith((ref) async => garminWatches),
      ],
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

void main() {
  testWidgets(
    'a saved USB Garmin with no stored connection explains FIT import '
    'instead of spinning on Preparing',
    (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.build(
          _computer(
            manufacturer: 'Garmin',
            model: 'Descent G2',
            connectionType: 'usb',
          ),
        ),
      );
      await _settle(tester);

      expect(find.byType(DownloadStepWidget), findsNothing);
      expect(find.text('Preparing...'), findsNothing);
      expect(find.byType(DcNoDirectDownloadView), findsOneWidget);
      expect(
        find.textContaining('GARMIN/Activity'),
        findsOneWidget,
        reason: 'a Garmin computer gets the FIT-file guidance',
      );
      expect(harness.hostApi.calls, isNot(contains('startDownload')));
    },
  );

  testWidgets(
    'a cloud computer with no stored connection can be connected, in place '
    'of the dead end (issue #6331)',
    (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.build(
          _computer(
            manufacturer: 'Suunto',
            model: 'EON Core',
            connectionType: 'cloud',
          ),
        ),
      );
      await _settle(tester);

      expect(find.byType(DownloadStepWidget), findsNothing);
      expect(find.byType(DcNoDirectDownloadView), findsOneWidget);
      expect(find.textContaining('GARMIN/Activity'), findsNothing);
      expect(find.text('Suunto EON Core is not connected yet'), findsOneWidget);
      expect(harness.hostApi.calls, isNot(contains('startDownload')));

      await tester.tap(find.text('Connect computer'));
      await tester.pumpAndSettle();
      expect(find.text('discover route ?computer=dc-1'), findsOneWidget);
      expect(find.byType(DcNoDirectDownloadView), findsNothing);
    },
  );

  testWidgets(
    'a cloud computer that still carries an address is not dialed over '
    'BLE (#3106)',
    (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.build(
          _computer(
            manufacturer: 'Suunto',
            model: 'EON Core',
            connectionType: 'cloud',
            bluetoothAddress: 'STALE-ADDRESS',
          ),
        ),
      );
      await _settle(tester);

      expect(find.byType(DownloadStepWidget), findsNothing);
      expect(find.byType(DcNoDirectDownloadView), findsOneWidget);
      expect(harness.hostApi.calls, isNot(contains('startDownload')));
    },
  );

  testWidgets('Import from File opens the file import wizard', (tester) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.build(
        _computer(
          manufacturer: 'Garmin',
          model: 'Descent G2',
          connectionType: 'usb',
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('Import from File'));
    await tester.pumpAndSettle();

    expect(find.text('import wizard route'), findsOneWidget);
  });

  // Issue #4223: where Submersion reads Garmin watches itself (Windows), a
  // saved Garmin can be downloaded, so the screen must not say it can't.
  group('a saved Garmin where watches are read directly', () {
    final garmin = _computer(
      manufacturer: 'Garmin',
      model: 'Descent G2',
      connectionType: 'usb',
    );

    testWidgets('with the watch connected, offers the download', (
      tester,
    ) async {
      final harness = _Harness(
        garminMtpSource: FakeGarminMtpSource(),
        garminWatches: const [
          GarminMtpWatch(deviceId: 'watch-1', displayName: 'Descent G2'),
        ],
      );
      await tester.pumpWidget(harness.build(garmin));
      await _settle(tester);

      expect(find.text('Download dives from Garmin Descent G2'), findsOne);
      expect(find.text("Can't download this computer directly"), findsNothing);

      await tester.tap(find.text('Download from Watch'));
      await tester.pumpAndSettle();

      expect(
        find.text('import wizard route ?source=garmin-device&computer=dc-1'),
        findsOneWidget,
      );
    });

    testWidgets('also for one a file saved without a manufacturer', (
      tester,
    ) async {
      final harness = _Harness(
        garminWatches: const [
          GarminMtpWatch(deviceId: 'watch-1', displayName: 'Descent G2'),
        ],
      );
      await tester.pumpWidget(
        harness.build(_computer(manufacturer: '', model: 'Garmin Descent G2')),
      );
      await _settle(tester);
      expect(find.text('Download from Watch'), findsOneWidget);
    });

    testWidgets('unplugged, asks for the watch', (tester) async {
      final harness = _Harness(garminMtpSource: FakeGarminMtpSource());
      await tester.pumpWidget(harness.build(garmin));
      await _settle(tester);

      expect(
        find.text('Connect Garmin Descent G2 to download its dives'),
        findsOne,
      );
      expect(find.textContaining('GARMIN/Activity'), findsNothing);
      expect(find.text('Download from Watch'), findsNothing);
    });
  });

  // A watch mounted as a drive follows the download marker on every desktop,
  // which puts "Re-import all dives" on its page there too. Without the MTP
  // reader (macOS, Linux) that button used to end at "Can't download this
  // computer directly".
  group('a saved Garmin mounted as a drive, with no MTP reader', () {
    final garmin = _computer(
      manufacturer: 'Garmin',
      model: 'Descent Mk2',
      connectionType: 'usb',
    );
    final root = p.join('Volumes', 'GARMIN');
    final mounted = [
      GarminVolume(
        volumeName: 'GARMIN',
        volumeRootPath: root,
        activityDirPath: p.join(root, 'GARMIN', 'Activity'),
        fitFileCount: 3,
      ),
    ];

    testWidgets('offers the download from the watch', (tester) async {
      final harness = _Harness(garminWatches: mounted);
      await tester.pumpWidget(harness.build(garmin));
      await _settle(tester);

      expect(find.text('Download dives from Garmin Descent Mk2'), findsOne);
      expect(find.text("Can't download this computer directly"), findsNothing);

      await tester.tap(find.text('Download from Watch'));
      await tester.pumpAndSettle();

      expect(
        find.text('import wizard route ?source=garmin-device&computer=dc-1'),
        findsOneWidget,
      );
    });

    testWidgets('Re-import all dives reads every activity', (tester) async {
      final harness = _Harness(garminWatches: mounted);
      await tester.pumpWidget(harness.build(garmin, forceFullDownload: true));
      await _settle(tester);

      await tester.tap(find.text('Download from Watch'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'import wizard route ?source=garmin-device&computer=dc-1&all=1',
        ),
        findsOneWidget,
      );
    });

    testWidgets('unplugged, still points at the manual copy', (tester) async {
      // A watch that only speaks MTP never mounts here, so "connect it to
      // download" would promise something that cannot happen.
      final harness = _Harness();
      await tester.pumpWidget(harness.build(garmin));
      await _settle(tester);

      expect(
        find.text("Can't download this computer directly"),
        findsOneWidget,
      );
      expect(find.textContaining('GARMIN/Activity'), findsOneWidget);
      expect(find.text('Download from Watch'), findsNothing);
    });
  });

  // Issue #2837: iOS has no USB host. A USB computer saved on a desktop
  // syncs to iOS, and downloading it there either fell through to the
  // generic "no saved connection" text (sync strips the port) or, with a
  // port, reached the native layer and failed with "No USB serial ports
  // found".
  group('a saved USB computer', () {
    testWidgets('synced to iOS explains that USB needs a desktop', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build(_usbComputer()));
      await _settle(tester);

      expect(find.byType(DownloadStepWidget), findsNothing);
      expect(find.byType(DcNoDirectDownloadView), findsOneWidget);
      expect(find.text(_usbExplanation), findsOneWidget);
      expect(harness.hostApi.calls, isNot(contains('startDownload')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
      'synced to iOS: Import from File opens the file import wizard',
      (tester) async {
        final harness = _Harness();
        await tester.pumpWidget(harness.build(_usbComputer()));
        await _settle(tester);

        await tester.tap(find.text('Import from File'));
        await tester.pumpAndSettle();

        expect(find.text('import wizard route'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('synced to iOS: Done leaves for the page it came from', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build(_usbComputer()));
      await _settle(tester);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.byType(DcNoDirectDownloadView), findsNothing);
      expect(find.text('computer detail route'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('with a stored port on iOS explains instead of downloading', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.build(_usbComputer(port: '/dev/cu.usbserial-A10')),
      );
      await _settle(tester);

      expect(find.byType(DownloadStepWidget), findsNothing);
      expect(find.text(_usbExplanation), findsOneWidget);
      expect(harness.hostApi.calls, isNot(contains('startDownload')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('on a platform with a USB host still downloads', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(
        harness.build(_usbComputer(port: '/dev/cu.usbserial-A10')),
      );
      await _settle(tester);

      expect(find.byType(DcNoDirectDownloadView), findsNothing);
      expect(find.byType(DownloadStepWidget), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets(
      'without a stored connection on iOS keeps the Garmin FIT guidance',
      (tester) async {
        final harness = _Harness();
        await tester.pumpWidget(
          harness.build(
            _computer(
              manufacturer: 'Garmin',
              model: 'Descent G2',
              connectionType: 'usb',
            ),
          ),
        );
        await _settle(tester);

        expect(find.textContaining('GARMIN/Activity'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });

  testWidgets('Done leaves the download for the page it came from', (
    tester,
  ) async {
    final harness = _Harness();
    await tester.pumpWidget(
      harness.build(
        _computer(
          manufacturer: 'Garmin',
          model: 'Descent G2',
          connectionType: 'usb',
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.byType(DcNoDirectDownloadView), findsNothing);
    expect(find.text('computer detail route'), findsOneWidget);
  });
}
