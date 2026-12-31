import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart'
    hide DiscoveredDevice;

import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/presentation/providers/discovery_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/download_step_widget.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/dc_adapter_steps.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_import_adapter_deps.dart';
import 'dc_adapter_download_step_cutoff_race_test.mocks.dart';

// Issue #5820: how the wizard's download step reads a computer's saved
// marker before the download starts.

final _device = DiscoveredDevice(
  id: 'ostc',
  name: 'OSTCs 21211',
  connectionType: DeviceConnectionType.ble,
  address: 'DE90CD13',
  recognizedModel: const DeviceModel(
    id: 'hw_ostc_sport',
    manufacturer: 'Heinrichs Weikamp',
    model: 'OSTC Sport',
    connectionTypes: [DeviceConnectionType.ble],
  ),
  discoveredAt: DateTime(2026, 12, 17),
);

/// A discovery state holding [_device] as the diver's pick, without any
/// platform scan.
class _PickedDiscovery extends DiscoveryNotifier {
  _PickedDiscovery(DiveComputerService service) : super(service: service) {
    state = DiscoveryState(selectedDevice: _device);
  }

  @override
  Future<void> startScan({Object? owner}) async {}
}

/// The pre-download lookup fails, as a database error would.
class _FailingLookupRepository extends DiveComputerRepository {
  @override
  Future<DiveComputer?> findByBluetoothAddress(
    String address, {
    String? diverId,
  }) async => throw StateError('database is locked');
}

void main() {
  late MockDiveComputerService service;

  setUp(() {
    service = MockDiveComputerService();
    when(service.downloadEvents).thenAnswer((_) => const Stream.empty());
    when(service.discoveryComplete).thenAnswer((_) => const Stream.empty());
    when(service.discoveredDevices).thenAnswer((_) => const Stream.empty());
    when(service.startDiscovery(any)).thenAnswer((_) async {});
    when(service.stopDiscovery()).thenAnswer((_) async {});
    when(
      service.startDownload(
        any,
        fingerprint: anyNamed('fingerprint'),
        cutoff: anyNamed('cutoff'),
      ),
    ).thenAnswer((_) async {});
  });

  Widget build(DiveComputerAdapter adapter, {DateTime? cutoffDefault}) =>
      ProviderScope(
        overrides: [
          diveComputerServiceProvider.overrideWithValue(service),
          deviceDescriptorsProvider.overrideWith((ref) async => []),
          discoveryNotifierProvider.overrideWith(
            (ref) => _PickedDiscovery(service),
          ),
          firstSyncCutoffDefaultProvider.overrideWith(
            (ref, diverId) async => cutoffDefault,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DcAdapterDownloadStep(adapter: adapter)),
        ),
      );

  DiveComputerAdapter adapterWith(
    DiveComputerRepository repository, {
    DiveComputer? computer,
  }) {
    final deps = FakeImportAdapterDeps();
    final adapter = DiveComputerAdapter(
      importService: deps.importService,
      computerRepository: repository,
      diveRepository: deps.diveRepo,
      consolidationService: deps.consolidationService,
      diverId: 'diver-1',
    );
    if (computer != null) adapter.setComputer(computer);
    return adapter;
  }

  testWidgets('an empty saved marker still offers the first-sync cutoff', (
    tester,
  ) async {
    final adapter = adapterWith(
      FakeImportAdapterDeps().computerRepo,
      computer: DiveComputer(
        id: 'solution',
        name: 'Suunto Solution',
        lastDiveFingerprint: '',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

    await tester.pumpWidget(
      build(adapter, cutoffDefault: DateTime.utc(2026, 12, 1)),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(DownloadStepWidget), findsOneWidget);
    expect(find.text('Download new dives'), findsOneWidget);
    verifyNever(
      service.startDownload(
        any,
        fingerprint: anyNamed('fingerprint'),
        cutoff: anyNamed('cutoff'),
      ),
    );
  });

  testWidgets('a failed computer lookup still reaches the download', (
    tester,
  ) async {
    final adapter = adapterWith(_FailingLookupRepository());

    await tester.pumpWidget(build(adapter));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(DownloadStepWidget), findsOneWidget);
    verify(
      service.startDownload(any, fingerprint: null, cutoff: anyNamed('cutoff')),
    ).called(1);
  });
}
