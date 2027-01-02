import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart'
    hide DiveMatchResult;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/services/unreadable_series_exception.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

@GenerateNiceMocks([
  MockSpec<DiveImportService>(),
  MockSpec<DiveComputerRepository>(),
  MockSpec<DiveRepository>(),
  MockSpec<DiveConsolidationService>(),
])
import 'dive_computer_adapter_test.mocks.dart';

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

DiveComputer makeComputer({
  String id = 'computer-1',
  String name = 'My Perdix',
  String? diverId,
  String? manufacturer = 'Shearwater',
  String? model = 'Perdix',
  String? serialNumber = 'SN-12345',
}) {
  final now = DateTime(2026, 3, 20);
  return DiveComputer(
    id: id,
    name: name,
    diverId: diverId,
    manufacturer: manufacturer,
    model: model,
    serialNumber: serialNumber,
    createdAt: now,
    updatedAt: now,
  );
}

DownloadedDive makeDownloadedDive({
  DateTime? startTime,
  bool startTimeReported = true,
  int durationSeconds = 47 * 60,
  double maxDepth = 32.4,
  double? avgDepth = 18.0,
  double? minTemperature = 22.1,
  String? fingerprint,
  List<ProfileSample> profile = const [],
  List<DownloadedTank> tanks = const [],
}) {
  return DownloadedDive(
    startTime: startTime ?? DateTime(2026, 3, 15, 10, 32),
    startTimeReported: startTimeReported,
    durationSeconds: durationSeconds,
    maxDepth: maxDepth,
    avgDepth: avgDepth,
    minTemperature: minTemperature,
    fingerprint: fingerprint,
    profile: profile,
    tanks: tanks,
  );
}

void main() {
  late MockDiveImportService mockImportService;
  late MockDiveComputerRepository mockComputerRepo;
  late MockDiveRepository mockDiveRepo;
  late MockDiveConsolidationService mockConsolidationService;
  late DiveComputer computer;
  late DiveComputerAdapter adapter;

  const diverId = 'diver-1';

  setUp(() {
    mockImportService = MockDiveImportService();
    // The registry notice reads this after every import; no unmatched
    // serials unless a test says otherwise.
    when(
      mockImportService.unmatchedTransmitterSerials,
    ).thenReturn(const <String>[]);
    mockComputerRepo = MockDiveComputerRepository();
    // The Review step reads the stored record again; none unless a test
    // says otherwise.
    when(mockComputerRepo.getComputerById(any)).thenAnswer((_) async => null);
    mockDiveRepo = MockDiveRepository();
    mockConsolidationService = MockDiveConsolidationService();
    computer = makeComputer();

    adapter = DiveComputerAdapter(
      importService: mockImportService,
      computerRepository: mockComputerRepo,
      diveRepository: mockDiveRepo,
      consolidationService: mockConsolidationService,
      diverId: diverId,
      knownComputer: computer,
    );

    // checkDuplicates prefetches the source-key map once per download.
    when(
      mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
    ).thenAnswer((_) async => {});
  });

  // -------------------------------------------------------------------------
  // newestDownloadedDiveId
  // -------------------------------------------------------------------------

  /// The phone's position during a download stands for its newest dive only
  /// (issue #5967), whatever became of that dive.
  group('newestDownloadedDiveId', () {
    final morning = makeDownloadedDive(startTime: DateTime(2026, 7, 1, 9));
    final afternoon = makeDownloadedDive(startTime: DateTime(2026, 7, 1, 14));

    late UnifiedImportResult lastResult;

    Future<String?> newestAfter(
      Set<int> selected, {
      Map<int, DuplicateAction> actions = const {},
      bool interrupted = false,
      bool deliversOldestFirst = false,
      List<DownloadedDive>? downloaded,
    }) async {
      when(
        mockImportService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          retainSourceDiveNumber: anyNamed('retainSourceDiveNumber'),
        ),
      ).thenAnswer(
        (call) async => identical(call.positionalArguments.first, morning)
            ? 'morning'
            : 'afternoon',
      );
      // Newest first, as many computers send them.
      adapter.setDownloadedDives(
        downloaded ?? [afternoon, morning],
        interrupted: interrupted,
        deliversOldestFirst: deliversOldestFirst,
      );
      final result = await adapter.performImport(
        await adapter.buildBundle(),
        {ImportEntityType.dives: selected},
        {ImportEntityType.dives: actions},
      );
      // What lets the wizard link the dives to a site at all.
      expect(result.fromDeviceDownload, isTrue);
      lastResult = result;
      return result.newestDownloadedDiveId;
    }

    test('names the newest dive when it was written as new', () async {
      expect(await newestAfter({0, 1}), 'afternoon');
    });

    test('is null when the newest dive was left unticked', () async {
      expect(await newestAfter({1}), isNull);
    });

    test('is null when the newest dive was skipped as a duplicate', () async {
      expect(
        await newestAfter({1}, actions: {0: DuplicateAction.skip}),
        isNull,
      );
    });

    test('is null when the computer may still hold newer dives', () async {
      // Sent oldest first, and cut off: what is missing is the newest.
      expect(
        await newestAfter({0, 1}, interrupted: true, deliversOldestFirst: true),
        isNull,
      );
    });

    test('names it when a cut off download sent the newest first', () async {
      expect(await newestAfter({0, 1}, interrupted: true), 'afternoon');
    });

    test('names it when an oldest-first download finished', () async {
      expect(await newestAfter({0, 1}, deliversOldestFirst: true), 'afternoon');
    });

    test('is null when a dive came without its time', () async {
      // It carries the moment of the download, later than any real dive.
      final undated = makeDownloadedDive(
        startTime: DateTime(2026, 7, 1, 16),
        startTimeReported: false,
      );
      expect(await newestAfter({0}, downloaded: [undated]), isNull);
      // Nor is the newest dated one known to be the newest of all.
      expect(await newestAfter({0, 1}, downloaded: [undated, morning]), isNull);
      // And it is named, so nothing is looked up by its date (issue #6272).
      expect(lastResult.undatedDiveIds, {'afternoon'});
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle
  // -------------------------------------------------------------------------

  group('buildBundle()', () {
    test('returns bundle with dives group from downloaded dives', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);

      final bundle = await adapter.buildBundle();

      expect(bundle.hasType(ImportEntityType.dives), isTrue);
      expect(bundle.groups[ImportEntityType.dives]!.items, hasLength(1));
    });

    test(
      'EntityItem titles are formatted as "MMM d, yyyy -- h:mm AM/PM"',
      () async {
        final dive = makeDownloadedDive(
          startTime: DateTime(2026, 3, 15, 10, 32),
        );
        adapter.setDownloadedDives([dive]);

        final bundle = await adapter.buildBundle();
        final item = bundle.groups[ImportEntityType.dives]!.items.first;

        expect(item.title, contains('Mar 15, 2026'));
        expect(item.title, contains('\u2014'));
        expect(item.title, contains('10:32'));
      },
    );

    test(
      'EntityItem subtitles contain depth, duration, and temperature',
      () async {
        final dive = makeDownloadedDive(
          maxDepth: 32.4,
          minTemperature: 22.1,
          durationSeconds: 47 * 60,
        );
        adapter.setDownloadedDives([dive]);

        final bundle = await adapter.buildBundle();
        final item = bundle.groups[ImportEntityType.dives]!.items.first;

        expect(item.subtitle, contains('32.4m'));
        expect(item.subtitle, contains('47 min'));
        expect(item.subtitle, contains('22.1'));
      },
    );

    test('EntityItem subtitle omits temperature when null', () async {
      final dive = makeDownloadedDive(minTemperature: null);
      adapter.setDownloadedDives([dive]);

      final bundle = await adapter.buildBundle();
      final item = bundle.groups[ImportEntityType.dives]!.items.first;

      expect(item.subtitle, isNot(contains('\u00b0C')));
    });

    test('EntityItem diveData is populated via IncomingDiveData', () async {
      final profile = [
        const ProfileSample(timeSeconds: 0, depth: 0.0),
        const ProfileSample(timeSeconds: 60, depth: 10.0),
      ];
      final dive = makeDownloadedDive(
        maxDepth: 32.4,
        avgDepth: 18.0,
        minTemperature: 22.1,
        durationSeconds: 47 * 60,
        profile: profile,
      );
      adapter.setDownloadedDives([dive]);

      final bundle = await adapter.buildBundle();
      final item = bundle.groups[ImportEntityType.dives]!.items.first;

      expect(item.diveData, isNotNull);
      expect(item.diveData!.maxDepth, equals(32.4));
      expect(item.diveData!.avgDepth, equals(18.0));
      expect(item.diveData!.waterTemp, equals(22.1));
      expect(item.diveData!.durationSeconds, equals(47 * 60));
      expect(item.diveData!.profile, hasLength(2));
    });

    test('diveData includes computer info', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);

      final bundle = await adapter.buildBundle();
      final item = bundle.groups[ImportEntityType.dives]!.items.first;

      expect(item.diveData!.computerName, equals('My Perdix'));
      expect(item.diveData!.computerModel, equals('Shearwater Perdix'));
      expect(item.diveData!.computerSerial, equals('SN-12345'));
    });

    test('returns empty dives group when no downloaded dives', () async {
      adapter.setDownloadedDives([]);

      final bundle = await adapter.buildBundle();

      expect(bundle.groups[ImportEntityType.dives]!.items, isEmpty);
    });

    test('source info reflects diveComputer type and display name', () async {
      adapter.setDownloadedDives([]);

      final bundle = await adapter.buildBundle();

      expect(bundle.source.type, equals(ImportSourceType.diveComputer));
      expect(bundle.source.displayName, equals('My Perdix'));
    });

    group('source details (#161)', () {
      test('known computer: name, model and stored identity', () async {
        adapter.setDownloadedDives([]);

        final details = (await adapter.buildBundle()).source.details;

        expect(details.title, 'My Perdix');
        expect(details.model, 'Shearwater Perdix');
        expect(details.serialNumber, 'SN-12345');
        expect(details.connection, isNull);
      });

      test('this download\'s serial, firmware and connection win', () async {
        await adapter.ensureComputer(
          device: DiscoveredDevice(
            id: 'device-1',
            name: 'Perdix',
            connectionType: DeviceConnectionType.ble,
            address: 'AA:BB:CC:DD:EE:FF',
            discoveredAt: DateTime(2026, 3, 20),
          ),
          serialNumber: 'SN-99',
          firmwareVersion: '92',
        );
        adapter.setDownloadedDives([]);

        final details = (await adapter.buildBundle()).source.details;

        expect(details.serialNumber, 'SN-99');
        expect(details.firmwareVersion, '92');
        expect(details.connection, DeviceConnectionType.ble);
      });

      test('a stored record without a model falls back to the '
          'recognized device', () async {
        final bareAdapter = DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
          knownComputer: makeComputer(manufacturer: null, model: null),
        );
        await bareAdapter.ensureComputer(
          device: DiscoveredDevice(
            id: 'device-1',
            name: 'Perdix',
            connectionType: DeviceConnectionType.ble,
            address: 'AA:BB:CC:DD:EE:FF',
            recognizedModel: const DeviceModel(
              id: 'shearwater_perdix',
              manufacturer: 'Shearwater',
              model: 'Perdix',
              connectionTypes: [DeviceConnectionType.ble],
            ),
            discoveredAt: DateTime(2026, 3, 20),
          ),
        );
        bareAdapter.setDownloadedDives([]);

        final details = (await bareAdapter.buildBundle()).source.details;

        expect(details.model, 'Shearwater Perdix');
      });

      group('a model the device reported about itself (#422)', () {
        DiveComputerAdapter cartesioAdapter() => DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
          knownComputer: makeComputer(
            name: 'Cressi Cartesio',
            manufacturer: 'Cressi',
            model: 'Cartesio',
            serialNumber: 'SN-1',
          ),
        );

        Future<ImportSourceDetails> detailsAfter({
          required DiveComputerAdapter adapter,
          String? serial,
        }) async {
          await adapter.ensureComputer(
            device: DiscoveredDevice(
              id: 'device-1',
              name: 'Cartesio',
              connectionType: DeviceConnectionType.ble,
              address: 'AA:BB:CC:DD:EE:FF',
              discoveredAt: DateTime(2026, 3, 20),
            ),
            serialNumber: serial,
            reportedProduct: 'Donatello',
            reportedModel: 7,
          );
          adapter.setDownloadedDives([]);
          return (await adapter.buildBundle()).source.details;
        }

        test('relabels the stored computer as the download did', () async {
          final details = await detailsAfter(
            adapter: cartesioAdapter(),
            serial: 'SN-1',
          );

          expect(details.title, 'Cressi Donatello');
          expect(details.model, 'Cressi Donatello');
        });

        test('keeps the record when the serial says it is another', () async {
          final details = await detailsAfter(
            adapter: cartesioAdapter(),
            serial: 'SN-2',
          );

          expect(details.model, 'Cressi Cartesio');
        });

        // Issue #5877: the download step matches a Shearwater serial in
        // either of its forms, so the Review step must too.
        test('relabels a Shearwater whose stored serial is decimal', () async {
          final perdix = DiveComputerAdapter(
            importService: mockImportService,
            computerRepository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            consolidationService: mockConsolidationService,
            diverId: diverId,
            knownComputer: makeComputer(
              name: 'Shearwater Perdix',
              serialNumber: '12345678',
            ),
          );
          await perdix.ensureComputer(
            device: DiscoveredDevice(
              id: 'device-1',
              name: 'Perdix',
              connectionType: DeviceConnectionType.ble,
              address: 'AA:BB:CC:DD:EE:FF',
              recognizedModel: const DeviceModel(
                id: 'shearwater_perdix',
                manufacturer: 'Shearwater',
                model: 'Perdix',
                connectionTypes: [DeviceConnectionType.ble],
              ),
              discoveredAt: DateTime(2026, 3, 20),
            ),
            serialNumber: '00BC614E',
            reportedProduct: 'Perdix AI',
            reportedModel: 6,
          );
          perdix.setDownloadedDives([]);

          final details = (await perdix.buildBundle()).source.details;

          expect(details.model, 'Shearwater Perdix AI');
        });

        // The download step saves the computer once it completes, keeping a
        // name the diver gave while it ran; the adapter's copy predates both.
        test('shows the computer as it is stored now', () async {
          when(mockComputerRepo.getComputerById('computer-1')).thenAnswer(
            (_) async => makeComputer(
              name: "Dad's computer",
              manufacturer: 'Cressi',
              model: 'Donatello',
              serialNumber: 'SN-1',
            ),
          );

          final details = await detailsAfter(
            adapter: cartesioAdapter(),
            serial: 'SN-1',
          );

          expect(details.title, "Dad's computer");
          expect(details.model, 'Cressi Donatello');
        });
      });

      test('a blank stored manufacturer does not hide the recognized '
          'device', () async {
        final blankAdapter = DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
          knownComputer: makeComputer(manufacturer: '', model: null),
        );
        await blankAdapter.ensureComputer(
          device: DiscoveredDevice(
            id: 'device-1',
            name: 'Perdix',
            connectionType: DeviceConnectionType.ble,
            address: 'AA:BB:CC:DD:EE:FF',
            recognizedModel: const DeviceModel(
              id: 'shearwater_perdix',
              manufacturer: 'Shearwater',
              model: 'Perdix',
              connectionTypes: [DeviceConnectionType.ble],
            ),
            discoveredAt: DateTime(2026, 3, 20),
          ),
        );
        blankAdapter.setDownloadedDives([]);

        final details = (await blankAdapter.buildBundle()).source.details;

        expect(details.model, 'Shearwater Perdix');
      });

      test('the name typed on the confirm step is the title', () async {
        adapter
          ..setCustomDeviceName('Backup computer')
          ..setDownloadedDives([]);

        final details = (await adapter.buildBundle()).source.details;

        expect(details.title, 'Backup computer');
      });

      for (final (stored, expected) in [
        ('BLE', DeviceConnectionType.ble),
        ('bluetoothClassic', DeviceConnectionType.bluetoothClassic),
        ('Bluetooth', DeviceConnectionType.bluetoothClassic),
        ('wifi', null),
      ]) {
        test('a stored "$stored" connection reads as $expected', () async {
          final storedAdapter = DiveComputerAdapter(
            importService: mockImportService,
            computerRepository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            consolidationService: mockConsolidationService,
            diverId: diverId,
            knownComputer: makeComputer().copyWith(connectionType: stored),
          )..setDownloadedDives([]);

          final details = (await storedAdapter.buildBundle()).source.details;

          expect(details.connection, expected);
        });
      }

      test('a stored USB connection is reported when nothing newer', () async {
        final usbAdapter = DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
          knownComputer: makeComputer().copyWith(connectionType: 'usb'),
        )..setDownloadedDives([]);

        final details = (await usbAdapter.buildBundle()).source.details;

        expect(details.connection, DeviceConnectionType.usb);
      });
    });

    test('handles multiple dives', () async {
      final dive1 = makeDownloadedDive(startTime: DateTime(2026, 3, 15, 10, 0));
      final dive2 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 14, 30),
        maxDepth: 18.5,
      );
      adapter.setDownloadedDives([dive1, dive2]);

      final bundle = await adapter.buildBundle();

      expect(bundle.groups[ImportEntityType.dives]!.items, hasLength(2));
    });

    test('marks below-cutoff dives as autoSkip', () async {
      adapter.setSinceCutoff(DateTime.utc(2026, 6, 12, 14, 30, 5));
      adapter.setDownloadedDives([
        makeDownloadedDive(
          startTime: DateTime.utc(2026, 6, 12, 14, 30, 5),
        ), // == cutoff -> skip
        makeDownloadedDive(
          startTime: DateTime.utc(2026, 6, 1),
        ), // older -> skip
        makeDownloadedDive(
          startTime: DateTime.utc(2026, 6, 20),
        ), // newer -> keep
      ]);

      final bundle = await adapter.buildBundle();
      final group = bundle.groups[ImportEntityType.dives]!;

      expect(group.autoSkipIndices, equals({0, 1}));
    });

    test('has no autoSkip when cutoff is null', () async {
      adapter.setDownloadedDives([
        makeDownloadedDive(startTime: DateTime.utc(2026, 6, 1)),
        makeDownloadedDive(startTime: DateTime.utc(2026, 6, 20)),
      ]);

      final bundle = await adapter.buildBundle();
      final group = bundle.groups[ImportEntityType.dives]!;

      expect(group.autoSkipIndices, isNull);
    });

    test('has no autoSkip when no dive is at or before the cutoff', () async {
      adapter.setSinceCutoff(DateTime.utc(2026, 1, 1));
      adapter.setDownloadedDives([
        makeDownloadedDive(startTime: DateTime.utc(2026, 6, 1)),
        makeDownloadedDive(startTime: DateTime.utc(2026, 6, 20)),
      ]);

      final bundle = await adapter.buildBundle();
      final group = bundle.groups[ImportEntityType.dives]!;

      expect(group.autoSkipIndices, isNull);
    });

    test('resetState() clears a previously set cutoff', () async {
      adapter.setSinceCutoff(DateTime.utc(2026, 6, 12));
      adapter.resetState();
      adapter.setDownloadedDives([
        makeDownloadedDive(startTime: DateTime.utc(2026, 6, 1)),
      ]);

      final bundle = await adapter.buildBundle();
      final group = bundle.groups[ImportEntityType.dives]!;

      expect(group.autoSkipIndices, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // checkDuplicates
  // -------------------------------------------------------------------------

  group('checkDuplicates()', () {
    test('marks duplicates using DiveImportService.detectDuplicate', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          matchingDiveId: 'existing-dive-1',
          confidence: DuplicateConfidence.likely,
          score: 0.85,
          timeDifferenceSeconds: 30,
          depthDifferenceMeters: 0.2,
        ),
      );

      final result = await adapter.checkDuplicates(bundle);

      expect(
        result.groups[ImportEntityType.dives]!.duplicateIndices,
        contains(0),
      );
    });

    test('populates matchResults with correct fields', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          matchingDiveId: 'existing-dive-1',
          confidence: DuplicateConfidence.likely,
          score: 0.75,
          timeDifferenceSeconds: 60,
          depthDifferenceMeters: 0.5,
        ),
      );

      final result = await adapter.checkDuplicates(bundle);

      final matchResult =
          result.groups[ImportEntityType.dives]!.matchResults![0];
      expect(matchResult, isNotNull);
      expect(matchResult!.score, equals(0.75));
      expect(matchResult.diveId, equals('existing-dive-1'));
      expect(matchResult.timeDifferenceMs, equals(60000));
      expect(matchResult.depthDifferenceMeters, equals(0.5));
    });

    test('leaves bundle unchanged when no matches above threshold', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          confidence: DuplicateConfidence.none,
          score: 0.2,
        ),
      );

      final result = await adapter.checkDuplicates(bundle);

      expect(result.groups[ImportEntityType.dives]!.duplicateIndices, isEmpty);
      expect(result.groups[ImportEntityType.dives]!.matchResults, isEmpty);
    });

    test('uses 0.5 threshold for possible duplicates', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          matchingDiveId: 'existing-dive-1',
          confidence: DuplicateConfidence.possible,
          score: 0.5,
          timeDifferenceSeconds: 120,
        ),
      );

      final result = await adapter.checkDuplicates(bundle);

      expect(
        result.groups[ImportEntityType.dives]!.duplicateIndices,
        contains(0),
      );
    });

    test('ignores matches with isDuplicate true but score below 0.5', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          matchingDiveId: 'existing-dive-1',
          confidence: DuplicateConfidence.none,
          score: 0.3,
        ),
      );

      final result = await adapter.checkDuplicates(bundle);

      expect(result.groups[ImportEntityType.dives]!.duplicateIndices, isEmpty);
    });

    test('handles multiple dives with mixed match results', () async {
      final dive1 = makeDownloadedDive(startTime: DateTime(2026, 3, 15, 10, 0));
      final dive2 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 14, 30),
      );
      adapter.setDownloadedDives([dive1, dive2]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.detectDuplicate(
          dive1,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer(
        (_) async => const DuplicateResult(
          matchingDiveId: 'existing-1',
          confidence: DuplicateConfidence.exact,
          score: 0.95,
          timeDifferenceSeconds: 5,
        ),
      );
      when(
        mockImportService.detectDuplicate(
          dive2,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer((_) async => DuplicateResult.noMatch());

      final result = await adapter.checkDuplicates(bundle);

      expect(
        result.groups[ImportEntityType.dives]!.duplicateIndices,
        equals({0}),
      );
      expect(
        result.groups[ImportEntityType.dives]!.matchResults!.length,
        equals(1),
      );
    });

    test('preserves autoSkipIndices computed by buildBundle', () async {
      adapter.setSinceCutoff(DateTime.utc(2026, 3, 15, 9, 0));
      final dive = makeDownloadedDive(
        startTime: DateTime.utc(2026, 3, 15, 8, 0),
      );
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();
      expect(bundle.groups[ImportEntityType.dives]!.autoSkipIndices, {0});

      when(
        mockImportService.detectDuplicate(
          dive,
          diverId: diverId,
          computerId: anyNamed('computerId'),
          sourceKeysCache: anyNamed('sourceKeysCache'),
        ),
      ).thenAnswer((_) async => DuplicateResult.noMatch());

      final result = await adapter.checkDuplicates(bundle);

      expect(
        result.groups[ImportEntityType.dives]!.autoSkipIndices,
        equals({0}),
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport
  // -------------------------------------------------------------------------

  group('performImport()', () {
    test('imports non-duplicate dives via importSingleDiveAsNew', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-dive-1');

      final result = await adapter.performImport(bundle, {
        ImportEntityType.dives: {0},
      }, {});

      verify(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).called(1);
      expect(result.importedCounts[ImportEntityType.dives], equals(1));
    });

    group('retaining source dive numbers (issue #1832)', () {
      test('asks the import service to keep the computer number', () async {
        final dive = makeDownloadedDive();
        adapter.setDownloadedDives([dive]);
        final bundle = await adapter.buildBundle();
        when(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
            retainSourceDiveNumber: true,
          ),
        ).thenAnswer((_) async => 'new-dive-1');

        await adapter.performImport(
          bundle,
          {
            ImportEntityType.dives: {0},
          },
          {},
          retainSourceDiveNumbers: true,
        );

        verify(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
            retainSourceDiveNumber: true,
          ),
        ).called(1);
      });

      test('reports imported dives whose number is already in use', () async {
        final dive = makeDownloadedDive();
        adapter.setDownloadedDives([dive]);
        final bundle = await adapter.buildBundle();
        when(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
            retainSourceDiveNumber: true,
          ),
        ).thenAnswer((_) async => 'new-dive-1');
        when(
          mockDiveRepo.countDivesSharingDiveNumber(['new-dive-1']),
        ).thenAnswer((_) async => 1);

        final result = await adapter.performImport(
          bundle,
          {
            ImportEntityType.dives: {0},
          },
          {},
          retainSourceDiveNumbers: true,
        );

        final notice = result.notices.single;
        expect(notice.kind, ImportNoticeKind.diveNumberConflict);
        expect(notice.count, 1);
      });

      test('a dive kept standalone keeps its computer number', () async {
        final dive = makeDownloadedDive();
        adapter.setDownloadedDives([dive]);
        final raw = await adapter.buildBundle();
        final bundle = ImportBundle(
          source: raw.source,
          groups: {
            ImportEntityType.dives: EntityGroup(
              items: raw.groups[ImportEntityType.dives]!.items,
              duplicateIndices: const {0},
              matchResults: {
                0: const DiveMatchResult(
                  diveId: 'existing-dive',
                  score: 0.9,
                  timeDifferenceMs: 0,
                ),
              },
            ),
          },
        );
        when(
          mockDiveRepo.getComputerIdForDive('existing-dive'),
        ).thenAnswer((_) async => 'other-computer');
        when(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
            retainSourceDiveNumber: true,
          ),
        ).thenAnswer((_) async => 'new-dive-1');
        when(
          mockConsolidationService.apply(
            targetDiveId: anyNamed('targetDiveId'),
            secondaryDiveIds: anyNamed('secondaryDiveIds'),
          ),
        ).thenThrow(const UnreadableSeriesException(['series-1']));

        final result = await adapter.performImport(
          bundle,
          {
            ImportEntityType.dives: {0},
          },
          {
            ImportEntityType.dives: {0: DuplicateAction.consolidate},
          },
          retainSourceDiveNumbers: true,
        );

        expect(result.importedDiveIds, ['new-dive-1']);
        verify(
          mockDiveRepo.countDivesSharingDiveNumber(['new-dive-1']),
        ).called(1);
      });

      test('does not look for number conflicts when auto-numbering', () async {
        final dive = makeDownloadedDive();
        adapter.setDownloadedDives([dive]);
        final bundle = await adapter.buildBundle();
        when(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
          ),
        ).thenAnswer((_) async => 'new-dive-1');

        final result = await adapter.performImport(bundle, {
          ImportEntityType.dives: {0},
        }, {});

        verifyNever(mockDiveRepo.countDivesSharingDiveNumber(any));
        expect(result.notices, isEmpty);
      });
    });

    test('handles DuplicateAction.skip', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      final result = await adapter.performImport(
        bundle,
        {
          ImportEntityType.dives: {0},
        },
        {
          ImportEntityType.dives: {0: DuplicateAction.skip},
        },
      );

      verifyNever(
        mockImportService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
        ),
      );
      expect(result.skippedCount, equals(1));
      expect(result.importedCounts[ImportEntityType.dives], equals(0));
    });

    test(
      'unknown-transmitter notice counts only dives that were written',
      () async {
        // Both dives carry the unmatched serial, but dive 0 is skipped as a
        // duplicate and never reaches the database, so it must not inflate
        // "Affects N dives" (issue #1365).
        const tank = DownloadedTank(
          index: 0,
          o2Percent: 21,
          transmitterSerial: '999',
        );
        final skippedDive = makeDownloadedDive(
          fingerprint: 'fp-skip',
          tanks: const [tank],
        );
        final newDive = makeDownloadedDive(
          fingerprint: 'fp-new',
          startTime: DateTime(2026, 3, 16, 10, 32),
          tanks: const [tank],
        );
        adapter.setDownloadedDives([skippedDive, newDive]);
        final bundle = await adapter.buildBundle();
        when(mockImportService.unmatchedTransmitterSerials).thenReturn(['999']);
        when(
          mockImportService.importSingleDiveAsNew(
            newDive,
            computerId: computer.id,
            diverId: diverId,
          ),
        ).thenAnswer((_) async => 'new-dive-1');

        final result = await adapter.performImport(
          bundle,
          {
            ImportEntityType.dives: {1},
          },
          {
            ImportEntityType.dives: {0: DuplicateAction.skip},
          },
        );

        expect(result.skippedCount, 1);
        expect(result.importedCounts[ImportEntityType.dives], 1);
        expect(result.notices, hasLength(1));
        expect(result.notices.single.count, 1);
        // The accumulator was started fresh for this run.
        verify(mockImportService.resetUnmatchedTransmitterSerials()).called(1);
      },
    );

    test('a role read off an unassigned transmitter name adds its own '
        'notice (#2595)', () async {
      // Dive 0: the oxygen role came from the transmitter name "O2" and the
      // serial is unassigned. Dive 1: an unassigned serial, role not from a
      // name. Dive 2: a name-derived role on a serial the registry claimed,
      // so the registry's role replaced it.
      const nameDerived = DownloadedTank(
        index: 0,
        o2Percent: 100,
        role: 'oxygenSupply',
        roleSource: TankRoleSource.transmitterName,
        transmitterSerial: '999',
      );
      const plain = DownloadedTank(
        index: 0,
        o2Percent: 21,
        transmitterSerial: '888',
      );
      const claimed = DownloadedTank(
        index: 0,
        o2Percent: 100,
        role: 'oxygenSupply',
        roleSource: TankRoleSource.transmitterName,
        transmitterSerial: '777',
      );
      final dives = [
        makeDownloadedDive(fingerprint: 'fp-0', tanks: const [nameDerived]),
        makeDownloadedDive(
          fingerprint: 'fp-1',
          startTime: DateTime(2026, 3, 16, 10, 32),
          tanks: const [plain],
        ),
        makeDownloadedDive(
          fingerprint: 'fp-2',
          startTime: DateTime(2026, 3, 17, 10, 32),
          tanks: const [claimed],
        ),
      ];
      adapter.setDownloadedDives(dives);
      final bundle = await adapter.buildBundle();
      when(
        mockImportService.unmatchedTransmitterSerials,
      ).thenReturn(['888', '999']);
      for (final (i, dive) in dives.indexed) {
        when(
          mockImportService.importSingleDiveAsNew(
            dive,
            computerId: computer.id,
            diverId: diverId,
          ),
        ).thenAnswer((_) async => 'new-dive-$i');
      }

      final result = await adapter.performImport(bundle, {
        ImportEntityType.dives: {0, 1, 2},
      }, const {});

      final byKind = {for (final n in result.notices) n.kind: n.count};
      expect(byKind[ImportNoticeKind.unknownTransmitter], 2);
      expect(byKind[ImportNoticeKind.transmitterNameRoles], 1);
    });

    test('handles DuplicateAction.importAsNew', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-dive-1');

      // Index 0 is NOT in plain selections but has importAsNew action
      final result = await adapter.performImport(
        bundle,
        {ImportEntityType.dives: <int>{}},
        {
          ImportEntityType.dives: {0: DuplicateAction.importAsNew},
        },
      );

      verify(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).called(1);
      expect(result.importedCounts[ImportEntityType.dives], equals(1));
    });

    test('handles DuplicateAction.consolidate by importing as new then '
        'folding into the matched dive via DiveConsolidationService', () async {
      final dive = makeDownloadedDive(
        profile: [
          const ProfileSample(timeSeconds: 0, depth: 0.0),
          const ProfileSample(timeSeconds: 60, depth: 10.0),
        ],
      );
      adapter.setDownloadedDives([dive]);

      // Build a bundle with match results to provide the target dive ID.
      final rawBundle = await adapter.buildBundle();
      final bundleWithDupes = ImportBundle(
        source: rawBundle.source,
        groups: {
          ImportEntityType.dives: EntityGroup(
            items: rawBundle.groups[ImportEntityType.dives]!.items,
            duplicateIndices: {0},
            matchResults: {
              0: const DiveMatchResult(
                diveId: 'existing-dive-1',
                score: 0.9,
                timeDifferenceMs: 5000,
              ),
            },
          ),
        },
      );

      when(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-secondary-dive');

      when(
        mockConsolidationService.apply(
          targetDiveId: anyNamed('targetDiveId'),
          secondaryDiveIds: anyNamed('secondaryDiveIds'),
        ),
      ).thenAnswer(
        (_) async => const DiveConsolidationOutcome(
          targetDiveId: 'existing-dive-1',
          snapshot: DiveMergeSnapshot(
            mergedDiveId: 'existing-dive-1',
            diveRows: [],
            tankRows: [],
            weightRows: [],
            customFieldRows: [],
            equipmentRows: [],
            diveTypeRows: [],
            tagRows: [],
            buddyRows: [],
            sightingRows: [],
            eventRows: [],
            gasSwitchRows: [],
            dataSourceRows: [],
            tideRows: [],
            mediaDiveIds: {},
          ),
        ),
      );

      final result = await adapter.performImport(
        bundleWithDupes,
        {
          ImportEntityType.dives: {0},
        },
        {
          ImportEntityType.dives: {0: DuplicateAction.consolidate},
        },
      );

      verify(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).called(1);
      verify(
        mockConsolidationService.apply(
          targetDiveId: 'existing-dive-1',
          secondaryDiveIds: ['new-secondary-dive'],
        ),
      ).called(1);
      expect(result.consolidatedCount, equals(1));
      expect(result.importedCounts[ImportEntityType.dives], equals(0));
    });

    test('returns correct counts for mixed actions', () async {
      final dive1 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 10, 0),
        fingerprint: 'fp1',
      );
      final dive2 = makeDownloadedDive(startTime: DateTime(2026, 3, 15, 14, 0));
      final dive3 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 16, 0),
        fingerprint: 'fp3',
      );
      adapter.setDownloadedDives([dive1, dive2, dive3]);

      final rawBundle = await adapter.buildBundle();
      // Build bundle with match results for consolidation at index 1
      final bundleWithDupes = ImportBundle(
        source: rawBundle.source,
        groups: {
          ImportEntityType.dives: EntityGroup(
            items: rawBundle.groups[ImportEntityType.dives]!.items,
            duplicateIndices: {1},
            matchResults: {
              1: const DiveMatchResult(
                diveId: 'existing-dive-1',
                score: 0.85,
                timeDifferenceMs: 10000,
              ),
            },
          ),
        },
      );

      // dive1: plain import, dive2: consolidate, dive3: skip
      when(
        mockImportService.importDives(
          dives: anyNamed('dives'),
          computer: anyNamed('computer'),
          mode: anyNamed('mode'),
          defaultResolution: anyNamed('defaultResolution'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer(
        (_) async => ImportResult.success(
          imported: 1,
          skipped: 0,
          updated: 0,
          importedDiveIds: ['new-1'],
          importedDives: [dive1],
        ),
      );

      when(
        mockImportService.importSingleDiveAsNew(
          dive2,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-secondary-dive');

      when(
        mockConsolidationService.apply(
          targetDiveId: anyNamed('targetDiveId'),
          secondaryDiveIds: anyNamed('secondaryDiveIds'),
        ),
      ).thenAnswer(
        (_) async => const DiveConsolidationOutcome(
          targetDiveId: 'existing-dive-1',
          snapshot: DiveMergeSnapshot(
            mergedDiveId: 'existing-dive-1',
            diveRows: [],
            tankRows: [],
            weightRows: [],
            customFieldRows: [],
            equipmentRows: [],
            diveTypeRows: [],
            tagRows: [],
            buddyRows: [],
            sightingRows: [],
            eventRows: [],
            gasSwitchRows: [],
            dataSourceRows: [],
            tideRows: [],
            mediaDiveIds: {},
          ),
        ),
      );

      final result = await adapter.performImport(
        bundleWithDupes,
        {
          ImportEntityType.dives: {0, 1},
        },
        {
          ImportEntityType.dives: {
            1: DuplicateAction.consolidate,
            2: DuplicateAction.skip,
          },
        },
      );

      expect(result.importedCounts[ImportEntityType.dives], equals(1));
      expect(result.consolidatedCount, equals(1));
      expect(result.skippedCount, equals(1));
    });

    test('calls onProgress for each processed dive', () async {
      final dive1 = makeDownloadedDive(startTime: DateTime(2026, 3, 15, 10, 0));
      final dive2 = makeDownloadedDive(startTime: DateTime(2026, 3, 15, 14, 0));
      adapter.setDownloadedDives([dive1, dive2]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.importDives(
          dives: anyNamed('dives'),
          computer: anyNamed('computer'),
          mode: anyNamed('mode'),
          defaultResolution: anyNamed('defaultResolution'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer(
        (_) async => ImportResult.success(
          imported: 1,
          skipped: 0,
          updated: 0,
          importedDiveIds: ['id'],
          importedDives: [dive1],
        ),
      );

      final progressCalls = <(ImportPhase, int, int)>[];
      await adapter.performImport(
        bundle,
        {
          ImportEntityType.dives: {0, 1},
        },
        {},
        onProgress: (phase, current, total) {
          progressCalls.add((phase, current, total));
        },
      );

      expect(progressCalls, hasLength(2));
      expect(progressCalls[0], equals((ImportPhase.dives, 1, 2)));
      expect(progressCalls[1], equals((ImportPhase.dives, 2, 2)));
    });

    test('updates computer metadata after import', () async {
      final dive = makeDownloadedDive(fingerprint: 'fp-newest');
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      when(
        mockImportService.importDives(
          dives: anyNamed('dives'),
          computer: anyNamed('computer'),
          mode: anyNamed('mode'),
          defaultResolution: anyNamed('defaultResolution'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer(
        (_) async => ImportResult.success(
          imported: 1,
          skipped: 0,
          updated: 0,
          importedDiveIds: ['id'],
          importedDives: [dive],
        ),
      );

      await adapter.performImport(bundle, {
        ImportEntityType.dives: {0},
      }, {});

      verify(
        mockComputerRepo.incrementDiveCount('computer-1', by: 1),
      ).called(1);
      verify(mockComputerRepo.updateLastDownload('computer-1')).called(1);
      verify(
        mockComputerRepo.updateLastFingerprint('computer-1', 'fp-newest'),
      ).called(1);
    });

    test('saves the fingerprint when every dive was skipped', () async {
      // Issue #5820: a download whose dives were all already logged, or all
      // before the date cutoff, finishes with nothing written. The next
      // download must still stop at the newest of them.
      final older = makeDownloadedDive(
        startTime: DateTime(2026, 9, 19, 10),
        fingerprint: 'fp-older',
      );
      final newer = makeDownloadedDive(
        startTime: DateTime(2026, 9, 20, 10),
        fingerprint: 'fp-newer',
      );
      adapter.setDownloadedDives([newer, older]);
      final bundle = await adapter.buildBundle();

      final result = await adapter.performImport(bundle, {
        ImportEntityType.dives: <int>{},
      }, {});

      expect(result.errorMessage, isNull);
      verifyNever(mockComputerRepo.incrementDiveCount(any, by: anyNamed('by')));
      verify(mockComputerRepo.updateLastDownload('computer-1')).called(1);
      verify(
        mockComputerRepo.updateLastFingerprint('computer-1', 'fp-newer'),
      ).called(1);
    });

    group('after an interrupted download (issue #2902)', () {
      final older = makeDownloadedDive(
        startTime: DateTime(2026, 9, 19, 10),
        fingerprint: 'fp-older',
      );
      final newer = makeDownloadedDive(
        startTime: DateTime(2026, 9, 20, 10),
        fingerprint: 'fp-newer',
      );

      test('keeps the saved fingerprint for a newest-first backend', () async {
        // A Halcyon Symbios session that stopped after its newest dive.
        // Resuming from that dive would hide every older one it never sent.
        adapter.setDownloadedDives([newer], interrupted: true);
        final bundle = await adapter.buildBundle();

        await adapter.performImport(bundle, {
          ImportEntityType.dives: {0},
        }, {});

        verify(mockComputerRepo.updateLastDownload('computer-1')).called(1);
        verifyNever(mockComputerRepo.updateLastFingerprint(any, any));
      });

      test(
        'resumes from the newest dive for an oldest-first backend',
        () async {
          adapter.setDownloadedDives(
            [older, newer],
            interrupted: true,
            deliversOldestFirst: true,
          );
          final bundle = await adapter.buildBundle();

          await adapter.performImport(bundle, {
            ImportEntityType.dives: {0, 1},
          }, {});

          verify(
            mockComputerRepo.updateLastFingerprint('computer-1', 'fp-newer'),
          ).called(1);
        },
      );

      test('a later complete download resumes from its newest dive', () async {
        adapter.setDownloadedDives([newer], interrupted: true);
        adapter.setDownloadedDives([newer, older]);
        final bundle = await adapter.buildBundle();

        await adapter.performImport(bundle, {
          ImportEntityType.dives: {0, 1},
        }, {});

        verify(
          mockComputerRepo.updateLastFingerprint('computer-1', 'fp-newer'),
        ).called(1);
      });
    });

    test('returns error result when no computer is available', () async {
      final adapterNoComputer = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );
      adapterNoComputer.setDownloadedDives([makeDownloadedDive()]);
      final bundle = await adapterNoComputer.buildBundle();

      final result = await adapterNoComputer.performImport(bundle, {
        ImportEntityType.dives: {0},
      }, {});

      expect(result.errorMessage, isNotNull);
    });

    test('breaks loop mid-import when cancelToken is cancelled', () async {
      final dive1 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 10, 0),
        fingerprint: 'fp1',
      );
      final dive2 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 14, 0),
        fingerprint: 'fp2',
      );
      final dive3 = makeDownloadedDive(
        startTime: DateTime(2026, 3, 15, 18, 0),
        fingerprint: 'fp3',
      );
      adapter.setDownloadedDives([dive1, dive2, dive3]);
      final bundle = await adapter.buildBundle();

      final cancelToken = ImportCancellationToken();

      when(
        mockImportService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).thenAnswer((invocation) async {
        // Cancel the token after the FIRST dive is imported so the loop
        // breaks before processing dives 2 and 3.
        cancelToken.cancel();
        return 'imported-id';
      });

      final result = await adapter.performImport(
        bundle,
        {
          ImportEntityType.dives: {0, 1, 2},
        },
        {},
        cancelToken: cancelToken,
      );

      // Only the first dive was imported before cancellation kicked in.
      expect(result.importedCounts[ImportEntityType.dives], equals(1));
      verify(
        mockImportService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);
    });

    test(
      'cancelled import only advances fingerprint for processed dives',
      () async {
        // Three dives with incrementing startTimes. selectNewestFingerprint
        // picks by latest startTime, so if ALL dives were used the fingerprint
        // would be 'fp3'. With cancellation after dive1, it should be 'fp1'.
        final dive1 = makeDownloadedDive(
          startTime: DateTime(2026, 3, 15, 10, 0),
          fingerprint: 'fp1',
        );
        final dive2 = makeDownloadedDive(
          startTime: DateTime(2026, 3, 15, 14, 0),
          fingerprint: 'fp2',
        );
        final dive3 = makeDownloadedDive(
          startTime: DateTime(2026, 3, 15, 18, 0),
          fingerprint: 'fp3',
        );
        adapter.setDownloadedDives([dive1, dive2, dive3]);
        final bundle = await adapter.buildBundle();

        final cancelToken = ImportCancellationToken();

        when(
          mockImportService.importSingleDiveAsNew(
            any,
            computerId: anyNamed('computerId'),
            diverId: anyNamed('diverId'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).thenAnswer((_) async {
          cancelToken.cancel();
          return 'imported-id';
        });

        await adapter.performImport(
          bundle,
          {
            ImportEntityType.dives: {0, 1, 2},
          },
          {},
          cancelToken: cancelToken,
        );

        // Fingerprint advances only to the processed dive's fingerprint,
        // not to the newest downloaded dive's fingerprint. Next session can
        // still pick up dive2 and dive3.
        verify(
          mockComputerRepo.updateLastFingerprint('computer-1', 'fp1'),
        ).called(1);
        verifyNever(mockComputerRepo.updateLastFingerprint(any, 'fp3'));
      },
    );
  });

  // -------------------------------------------------------------------------
  // Adapter metadata
  // -------------------------------------------------------------------------

  group('adapter metadata', () {
    test('sourceType is diveComputer', () {
      expect(adapter.sourceType, equals(ImportSourceType.diveComputer));
    });

    test('displayName uses known computer displayName', () {
      expect(adapter.displayName, equals('My Perdix'));
    });

    test('custom displayName is used when provided', () {
      final named = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
        displayName: 'Custom Name',
      );
      expect(named.displayName, equals('Custom Name'));
    });

    test(
      'supportedDuplicateActions includes skip, importAsNew, and consolidate',
      () {
        expect(
          adapter.supportedDuplicateActions,
          containsAll([
            DuplicateAction.skip,
            DuplicateAction.importAsNew,
            DuplicateAction.consolidate,
          ]),
        );
      },
    );

    test('known computer adapter has one acquisition step', () {
      expect(adapter.acquisitionSteps, hasLength(1));
      expect(adapter.acquisitionSteps.first.label, equals('Download'));
      expect(adapter.acquisitionSteps.first.autoAdvance, isTrue);
      final de = lookupAppLocalizations(const Locale('de'));
      expect(
        adapter.acquisitionSteps.first.labelFor(de),
        de.importWizard_step_download,
      );
    });

    test('discovery adapter has three acquisition steps', () {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      expect(discoveryAdapter.acquisitionSteps, hasLength(3));
      expect(discoveryAdapter.acquisitionSteps[0].label, equals('Scan'));
      expect(discoveryAdapter.acquisitionSteps[0].autoAdvance, isTrue);
      expect(discoveryAdapter.acquisitionSteps[1].label, equals('Confirm'));
      expect(discoveryAdapter.acquisitionSteps[1].autoAdvance, isTrue);
      expect(discoveryAdapter.acquisitionSteps[1].hideBottomBar, isTrue);
      expect(discoveryAdapter.acquisitionSteps[2].label, equals('Download'));
      expect(discoveryAdapter.acquisitionSteps[2].autoAdvance, isTrue);
      final de = lookupAppLocalizations(const Locale('de'));
      expect(discoveryAdapter.acquisitionSteps.map((s) => s.labelFor(de)), [
        de.importWizard_step_scan,
        de.importWizard_step_confirm,
        de.importWizard_step_download,
      ]);
    });

    test('isKnownComputer returns true when knownComputer is provided', () {
      expect(adapter.isKnownComputer, isTrue);
    });

    test('isKnownComputer returns false when knownComputer is null', () {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );
      expect(discoveryAdapter.isKnownComputer, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // resolveKnownComputer
  // -------------------------------------------------------------------------

  group('resolveKnownComputer()', () {
    test('looks up computer by BLE address when computer is null', () async {
      // Use a discovery adapter (no knownComputer).
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      final existingComputer = makeComputer(
        id: 'found-computer',
        diverId: diverId,
      );
      when(
        mockComputerRepo.findByBluetoothAddress(
          'AA:BB:CC:DD:EE:FF',
          diverId: diverId,
        ),
      ).thenAnswer((_) async => existingComputer);

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.resolveKnownComputer(device);

      expect(discoveryAdapter.computer, equals(existingComputer));
      verify(
        mockComputerRepo.findByBluetoothAddress(
          'AA:BB:CC:DD:EE:FF',
          diverId: diverId,
        ),
      ).called(1);
    });

    test('looks up computer by bluetoothClassic address', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      when(
        mockComputerRepo.findByBluetoothAddress(
          '11:22:33:44:55:66',
          diverId: diverId,
        ),
      ).thenAnswer((_) async => null);

      final device = DiscoveredDevice(
        id: 'device-2',
        name: 'Perdix Classic',
        connectionType: DeviceConnectionType.bluetoothClassic,
        address: '11:22:33:44:55:66',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.resolveKnownComputer(device);

      verify(
        mockComputerRepo.findByBluetoothAddress(
          '11:22:33:44:55:66',
          diverId: diverId,
        ),
      ).called(1);
      // No computer found, so it stays null.
      expect(discoveryAdapter.computer, isNull);
    });

    test('is a no-op for USB devices', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      final device = DiscoveredDevice(
        id: 'device-3',
        name: 'USB Computer',
        connectionType: DeviceConnectionType.usb,
        address: '/dev/ttyUSB0',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.resolveKnownComputer(device);

      verifyNever(
        mockComputerRepo.findByBluetoothAddress(
          any,
          diverId: anyNamed('diverId'),
        ),
      );
      expect(discoveryAdapter.computer, isNull);
    });

    test('is a no-op when computer is already set', () async {
      // Known computer adapter already has a computer.
      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await adapter.resolveKnownComputer(device);

      verifyNever(
        mockComputerRepo.findByBluetoothAddress(
          any,
          diverId: anyNamed('diverId'),
        ),
      );
    });

    test(
      'leaves computer null when address belongs to different diver',
      () async {
        final discoveryAdapter = DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
        );

        // The address exists but belongs to another diver; diver-scoped lookup
        // returns null.
        when(
          mockComputerRepo.findByBluetoothAddress(
            'AA:BB:CC:DD:EE:FF',
            diverId: diverId,
          ),
        ).thenAnswer((_) async => null);

        final device = DiscoveredDevice(
          id: 'device-1',
          name: 'Perdix 2',
          connectionType: DeviceConnectionType.ble,
          address: 'AA:BB:CC:DD:EE:FF',
          discoveredAt: DateTime(2026, 3, 20),
        );

        await discoveryAdapter.resolveKnownComputer(device);

        expect(discoveryAdapter.computer, isNull);
      },
    );

    test('is a no-op when diverId is empty', () async {
      final emptyDiverAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: '',
      );

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await emptyDiverAdapter.resolveKnownComputer(device);

      verifyNever(
        mockComputerRepo.findByBluetoothAddress(
          any,
          diverId: anyNamed('diverId'),
        ),
      );
      expect(emptyDiverAdapter.computer, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // ensureComputer
  // -------------------------------------------------------------------------

  group('ensureComputer()', () {
    test('creates new computer record in discovery mode', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      final createdComputer = makeComputer(id: 'new-computer-id');
      when(
        mockComputerRepo.createComputer(any),
      ).thenAnswer((_) async => createdComputer);

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.ensureComputer(
        device: device,
        serialNumber: 'SN-99999',
        firmwareVersion: 'v4.0',
      );

      expect(discoveryAdapter.computer, equals(createdComputer));
      verify(mockComputerRepo.createComputer(any)).called(1);
    });

    test(
      'rebinds a discovered identifier to an existing hardware record',
      () async {
        final discoveryAdapter = DiveComputerAdapter(
          importService: mockImportService,
          computerRepository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          consolidationService: mockConsolidationService,
          diverId: diverId,
        );
        final existingComputer = makeComputer(
          id: 'existing-computer',
          serialNumber: 'SN-12345',
        );
        when(
          mockComputerRepo.findByHardwareIdentity(
            manufacturer: 'Shearwater',
            model: 'Perdix',
            serialNumber: 'SN-12345',
            diverId: diverId,
          ),
        ).thenAnswer((_) async => existingComputer);

        final device = DiscoveredDevice(
          id: 'device-1',
          name: 'Perdix 2',
          connectionType: DeviceConnectionType.ble,
          address: 'NEW-HOST-IDENTIFIER',
          recognizedModel: const DeviceModel(
            id: 'shearwater_perdix',
            manufacturer: 'Shearwater',
            model: 'Perdix',
            connectionTypes: [DeviceConnectionType.ble],
          ),
          discoveredAt: DateTime(2026, 3, 20),
        );

        await discoveryAdapter.ensureComputer(
          device: device,
          serialNumber: 'SN-12345',
          firmwareVersion: 'v4.0',
        );

        expect(discoveryAdapter.computer?.id, equals('existing-computer'));
        expect(
          discoveryAdapter.computer?.bluetoothAddress,
          equals('NEW-HOST-IDENTIFIER'),
        );
        verify(mockComputerRepo.updateComputer(captureAny)).called(1);
        verifyNever(mockComputerRepo.createComputer(any));
      },
    );

    test(
      'is a no-op when computer already set (known-computer mode)',
      () async {
        final device = DiscoveredDevice(
          id: 'device-1',
          name: 'Perdix 2',
          connectionType: DeviceConnectionType.ble,
          address: 'AA:BB:CC:DD:EE:FF',
          discoveredAt: DateTime(2026, 3, 20),
        );

        await adapter.ensureComputer(device: device);

        verifyNever(mockComputerRepo.createComputer(any));
      },
    );

    test('uses custom device name when set', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      discoveryAdapter.setCustomDeviceName('My Custom Name');

      when(mockComputerRepo.createComputer(any)).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] as DiveComputer,
      );

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.ensureComputer(device: device);

      final captured =
          verify(mockComputerRepo.createComputer(captureAny)).captured.single
              as DiveComputer;
      expect(captured.name, equals('My Custom Name'));
    });

    // Issue #422: Cressi's Bluetooth adapter advertises the Cartesio's model
    // code whatever computer is behind it; the download names the real one.
    group('with a model the device reported', () {
      DiscoveredDevice cressiScannedAsCartesio() => DiscoveredDevice(
        id: 'device-cressi',
        name: '1_12345',
        connectionType: DeviceConnectionType.ble,
        address: 'D1:2C:3B:4A:59:68',
        recognizedModel: const DeviceModel(
          id: 'cressi_cartesio',
          manufacturer: 'Cressi',
          model: 'Cartesio',
          connectionTypes: [DeviceConnectionType.ble],
          dcModel: 1,
        ),
        discoveredAt: DateTime(2026, 9, 26),
      );

      DiveComputerAdapter discoveryAdapter() => DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      test('creates a new computer under the reported model', () async {
        final dcAdapter = discoveryAdapter();
        when(mockComputerRepo.createComputer(any)).thenAnswer(
          (invocation) async =>
              invocation.positionalArguments[0] as DiveComputer,
        );

        await dcAdapter.ensureComputer(
          device: cressiScannedAsCartesio(),
          serialNumber: '74565',
          reportedProduct: 'Donatello',
          reportedModel: 4,
        );

        final created =
            verify(mockComputerRepo.createComputer(captureAny)).captured.single
                as DiveComputer;
        expect(created.manufacturer, 'Cressi');
        expect(created.model, 'Donatello');
        expect(created.name, 'Cressi Donatello');
      });

      test('keeps a custom device name for the new computer', () async {
        final dcAdapter = discoveryAdapter()..setCustomDeviceName('My Cressi');
        when(mockComputerRepo.createComputer(any)).thenAnswer(
          (invocation) async =>
              invocation.positionalArguments[0] as DiveComputer,
        );

        await dcAdapter.ensureComputer(
          device: cressiScannedAsCartesio(),
          serialNumber: '74565',
          reportedProduct: 'Donatello',
          reportedModel: 4,
        );

        final created =
            verify(mockComputerRepo.createComputer(captureAny)).captured.single
                as DiveComputer;
        expect(created.model, 'Donatello');
        expect(created.name, 'My Cressi');
      });

      test(
        'rebinds and relabels a record an older build saved as Cartesio',
        () async {
          final dcAdapter = discoveryAdapter();
          final old = makeComputer(
            id: 'old-cressi',
            name: 'Cressi Cartesio',
            manufacturer: 'Cressi',
            model: 'Cartesio',
            serialNumber: '74565',
          );
          when(
            mockComputerRepo.findByHardwareIdentity(
              manufacturer: 'Cressi',
              model: 'Cartesio',
              serialNumber: '74565',
              diverId: diverId,
            ),
          ).thenAnswer((_) async => old);

          await dcAdapter.ensureComputer(
            device: cressiScannedAsCartesio(),
            serialNumber: '74565',
            reportedProduct: 'Donatello',
            reportedModel: 4,
          );

          verifyNever(mockComputerRepo.createComputer(any));
          final updated =
              verify(
                    mockComputerRepo.updateComputer(captureAny),
                  ).captured.single
                  as DiveComputer;
          expect(updated.id, 'old-cressi');
          expect(updated.model, 'Donatello');
          expect(updated.name, 'Cressi Donatello');
          expect(updated.bluetoothAddress, 'D1:2C:3B:4A:59:68');
        },
      );

      test('finds a record already saved under the reported model', () async {
        final dcAdapter = discoveryAdapter();
        final existing = makeComputer(
          id: 'donatello',
          name: 'Cressi Donatello',
          manufacturer: 'Cressi',
          model: 'Donatello',
          serialNumber: '74565',
        );
        when(
          mockComputerRepo.findByHardwareIdentity(
            manufacturer: 'Cressi',
            model: 'Donatello',
            serialNumber: '74565',
            diverId: diverId,
          ),
        ).thenAnswer((_) async => existing);

        await dcAdapter.ensureComputer(
          device: cressiScannedAsCartesio(),
          serialNumber: '74565',
          reportedProduct: 'Donatello',
          reportedModel: 4,
        );

        verifyNever(mockComputerRepo.createComputer(any));
        expect(dcAdapter.computer?.id, 'donatello');
        expect(dcAdapter.computer?.model, 'Donatello');
      });

      test('without a reported model, behaviour is unchanged', () async {
        final dcAdapter = discoveryAdapter();
        when(mockComputerRepo.createComputer(any)).thenAnswer(
          (invocation) async =>
              invocation.positionalArguments[0] as DiveComputer,
        );

        await dcAdapter.ensureComputer(
          device: cressiScannedAsCartesio(),
          serialNumber: '74565',
        );

        final created =
            verify(mockComputerRepo.createComputer(captureAny)).captured.single
                as DiveComputer;
        expect(created.model, 'Cartesio');
        expect(created.name, 'Cressi Cartesio');
      });

      test('stamps imported dives with the reported descriptor', () async {
        // Known-computer mode: the descriptor is captured even though no
        // record is created.
        await adapter.ensureComputer(
          device: cressiScannedAsCartesio(),
          serialNumber: '74565',
          reportedProduct: 'Donatello',
          reportedModel: 4,
        );
        adapter.setDownloadedDives([makeDownloadedDive(fingerprint: 'fp1')]);
        final bundle = await adapter.buildBundle();
        when(
          mockImportService.importSingleDiveAsNew(
            any,
            computerId: anyNamed('computerId'),
            diverId: anyNamed('diverId'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).thenAnswer((_) async => 'imported-id');

        await adapter.performImport(bundle, {
          ImportEntityType.dives: {0},
        }, {});

        verify(
          mockImportService.importSingleDiveAsNew(
            any,
            computerId: anyNamed('computerId'),
            diverId: anyNamed('diverId'),
            descriptorVendor: 'Cressi',
            descriptorProduct: 'Donatello',
            descriptorModel: 4,
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).called(1);
      });
    });
  });

  // -------------------------------------------------------------------------
  // performImport after a failed computer save (issue #2439)
  // -------------------------------------------------------------------------

  // The download step no longer lets a failed computer save strand the
  // wizard, so the diver can reach Review without a computer record.
  // buildBundle retries the save with what the download reported; Import
  // never imports a bundle that was checked without the computer.
  group('performImport after a failed computer save (issue #2439)', () {
    late DiveComputerAdapter discoveryAdapter;
    late DiscoveredDevice device;

    setUp(() {
      discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );
      device = DiscoveredDevice(
        id: 'device-1',
        name: 'G2 HUD',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );
    });

    // Duplicate detection runs on the bundle before import and keys its
    // same-computer checks on the computer id, so the retry has to land
    // before the bundle is built, not only at import.
    test('resolves the computer before building the bundle', () async {
      final createdComputer = makeComputer(id: 'new-computer-id');
      var attempts = 0;
      when(mockComputerRepo.createComputer(any)).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw StateError('database is locked');
        return createdComputer;
      });

      await expectLater(
        discoveryAdapter.ensureComputer(device: device),
        throwsStateError,
      );

      discoveryAdapter.setDownloadedDives([makeDownloadedDive()]);
      final bundle = await discoveryAdapter.buildBundle();

      expect(bundle.source.currentComputerId, equals('new-computer-id'));
      expect(discoveryAdapter.computer, equals(createdComputer));
    });

    test('still builds the bundle when the retry fails', () async {
      when(
        mockComputerRepo.createComputer(any),
      ).thenThrow(StateError('database is locked'));

      await expectLater(
        discoveryAdapter.ensureComputer(device: device),
        throwsStateError,
      );

      discoveryAdapter.setDownloadedDives([makeDownloadedDive()]);
      final bundle = await discoveryAdapter.buildBundle();

      expect(bundle.source.currentComputerId, isNull);
      expect(bundle.groups[ImportEntityType.dives]?.items, hasLength(1));
    });

    test('retries the save and imports when it succeeds', () async {
      final createdComputer = makeComputer(id: 'new-computer-id');
      var attempts = 0;
      when(mockComputerRepo.createComputer(any)).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw StateError('database is locked');
        return createdComputer;
      });

      await expectLater(
        discoveryAdapter.ensureComputer(
          device: device,
          serialNumber: 'SN-99999',
          firmwareVersion: 'v4.0',
        ),
        throwsStateError,
      );
      expect(discoveryAdapter.computer, isNull);

      final dive = makeDownloadedDive();
      discoveryAdapter.setDownloadedDives([dive]);
      final bundle = await discoveryAdapter.buildBundle();
      when(
        mockImportService.importSingleDiveAsNew(
          dive,
          computerId: 'new-computer-id',
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-dive-1');

      final result = await discoveryAdapter.performImport(bundle, {
        ImportEntityType.dives: {0},
      }, {});

      expect(result.errorMessage, isNull);
      expect(result.importedCounts[ImportEntityType.dives], equals(1));
      final saved =
          verify(mockComputerRepo.createComputer(captureAny)).captured.last
              as DiveComputer;
      expect(saved.serialNumber, equals('SN-99999'));
      expect(saved.firmwareVersion, equals('v4.0'));
      expect(discoveryAdapter.computer, equals(createdComputer));
    });

    // Duplicate detection already ran on a bundle with no computer id, so a
    // save that only works at Import must not let that bundle through: the
    // same-computer matches it missed would import as new dives.
    test(
      'does not retry at import a save that failed for the bundle',
      () async {
        var attempts = 0;
        when(mockComputerRepo.createComputer(any)).thenAnswer((_) async {
          attempts++;
          if (attempts <= 2) throw StateError('database is locked');
          return makeComputer(id: 'late-computer-id');
        });

        await expectLater(
          discoveryAdapter.ensureComputer(device: device),
          throwsStateError,
        );
        discoveryAdapter.setDownloadedDives([makeDownloadedDive()]);
        final bundle = await discoveryAdapter.buildBundle();
        expect(bundle.source.currentComputerId, isNull);

        final result = await discoveryAdapter.performImport(bundle, {
          ImportEntityType.dives: {0},
        }, {});

        expect(result.errorMessage, contains('database is locked'));
        verify(mockComputerRepo.createComputer(any)).called(2);
        verifyNever(
          mockImportService.importSingleDiveAsNew(
            any,
            computerId: anyNamed('computerId'),
            diverId: anyNamed('diverId'),
          ),
        );
      },
    );

    // Issue #422 stamps a computer under the model it reports mid-download.
    // The retry has to replay that too, or a recovered save registers the
    // scan-time model instead.
    test('the retried save keeps the model the device reported', () async {
      var attempts = 0;
      when(mockComputerRepo.createComputer(any)).thenAnswer((invocation) async {
        attempts++;
        if (attempts == 1) throw StateError('database is locked');
        return invocation.positionalArguments[0] as DiveComputer;
      });
      final cressi = DiscoveredDevice(
        id: 'device-goa',
        name: 'Cressi',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:01',
        recognizedModel: const DeviceModel(
          id: 'cressi_cartesio',
          manufacturer: 'Cressi',
          model: 'Cartesio',
          dcModel: 1,
          connectionTypes: [DeviceConnectionType.ble],
        ),
        discoveredAt: DateTime(2026, 3, 20),
      );

      await expectLater(
        discoveryAdapter.ensureComputer(
          device: cressi,
          reportedProduct: 'Goa',
          reportedModel: 2,
        ),
        throwsStateError,
      );
      discoveryAdapter.setDownloadedDives([makeDownloadedDive()]);
      await discoveryAdapter.buildBundle();

      final saved =
          verify(mockComputerRepo.createComputer(captureAny)).captured.last
              as DiveComputer;
      expect(saved.model, equals('Goa'));
    });

    test('reports why when the retried save fails again', () async {
      when(
        mockComputerRepo.createComputer(any),
      ).thenThrow(StateError('database is locked'));

      await expectLater(
        discoveryAdapter.ensureComputer(device: device),
        throwsStateError,
      );

      final dive = makeDownloadedDive();
      discoveryAdapter.setDownloadedDives([dive]);
      final bundle = await discoveryAdapter.buildBundle();

      final result = await discoveryAdapter.performImport(bundle, {
        ImportEntityType.dives: {0},
      }, {});

      expect(result.errorMessage, contains('database is locked'));
      expect(result.importedCounts, isEmpty);
      // The download step and the bundle build each tried; Import did not.
      verify(mockComputerRepo.createComputer(any)).called(2);
      verifyNever(
        mockImportService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
        ),
      );
    });
  });

  // -------------------------------------------------------------------------
  // setCustomDeviceName
  // -------------------------------------------------------------------------

  group('setCustomDeviceName()', () {
    test('stores trimmed non-empty name', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      discoveryAdapter.setCustomDeviceName('  Custom  ');

      when(mockComputerRepo.createComputer(any)).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] as DiveComputer,
      );

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.ensureComputer(device: device);

      final captured =
          verify(mockComputerRepo.createComputer(captureAny)).captured.single
              as DiveComputer;
      expect(captured.name, equals('Custom'));
    });

    test('falls back to device displayName when name is blank', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      discoveryAdapter.setCustomDeviceName('   ');

      when(mockComputerRepo.createComputer(any)).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] as DiveComputer,
      );

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.ensureComputer(device: device);

      final captured =
          verify(mockComputerRepo.createComputer(captureAny)).captured.single
              as DiveComputer;
      expect(captured.name, equals('Perdix 2'));
    });

    test('falls back to device displayName when name is null', () async {
      final discoveryAdapter = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );

      discoveryAdapter.setCustomDeviceName(null);

      when(mockComputerRepo.createComputer(any)).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] as DiveComputer,
      );

      final device = DiscoveredDevice(
        id: 'device-1',
        name: 'Perdix 2',
        connectionType: DeviceConnectionType.ble,
        address: 'AA:BB:CC:DD:EE:FF',
        discoveredAt: DateTime(2026, 3, 20),
      );

      await discoveryAdapter.ensureComputer(device: device);

      final captured =
          verify(mockComputerRepo.createComputer(captureAny)).captured.single
              as DiveComputer;
      expect(captured.name, equals('Perdix 2'));
    });
  });

  // -------------------------------------------------------------------------
  // _updateComputerAfterImport (via performImport)
  // -------------------------------------------------------------------------

  group('_updateComputerAfterImport()', () {
    test('skips incrementDiveCount when zero dives imported', () async {
      final dive = makeDownloadedDive();
      adapter.setDownloadedDives([dive]);
      final bundle = await adapter.buildBundle();

      // Skip all dives (zero imported)
      await adapter.performImport(
        bundle,
        {
          ImportEntityType.dives: {0},
        },
        {
          ImportEntityType.dives: {0: DuplicateAction.skip},
        },
      );

      verifyNever(mockComputerRepo.incrementDiveCount(any, by: anyNamed('by')));
      // updateLastDownload is always called
      verify(mockComputerRepo.updateLastDownload('computer-1')).called(1);
    });

    test(
      'does not update fingerprint when no dives have fingerprints',
      () async {
        final dive = makeDownloadedDive(fingerprint: null);
        adapter.setDownloadedDives([dive]);
        final bundle = await adapter.buildBundle();

        when(
          mockImportService.importDives(
            dives: anyNamed('dives'),
            computer: anyNamed('computer'),
            mode: anyNamed('mode'),
            defaultResolution: anyNamed('defaultResolution'),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer(
          (_) async => ImportResult.success(
            imported: 1,
            skipped: 0,
            updated: 0,
            importedDiveIds: ['id'],
            importedDives: [dive],
          ),
        );

        await adapter.performImport(bundle, {
          ImportEntityType.dives: {0},
        }, {});

        verifyNever(mockComputerRepo.updateLastFingerprint(any, any));
      },
    );
  });

  // ---------------------------------------------------------------------------
  // defaultTagName
  // ---------------------------------------------------------------------------

  group('defaultTagName', () {
    test('uses computer name from knownComputer when no custom name set', () {
      // adapter is constructed with knownComputer = makeComputer(name: 'My Perdix')
      // _computer is null initially, _customDeviceName is null
      // defaultTagName: _customDeviceName ?? _computer?.name ?? _displayName
      // _displayName = knownComputer.displayName = 'My Perdix'
      final tagName = adapter.defaultTagName;

      expect(tagName, matches(RegExp(r'^My Perdix Import \d{4}-\d{2}-\d{2}$')));
    });

    test('uses custom device name when set', () {
      adapter.setCustomDeviceName('Reef Runner');
      final tagName = adapter.defaultTagName;

      expect(tagName, startsWith('Reef Runner Import '));
      expect(
        tagName,
        matches(RegExp(r'^Reef Runner Import \d{4}-\d{2}-\d{2}$')),
      );
    });

    test('falls back to display name when no computer or custom name', () {
      final noComputer = DiveComputerAdapter(
        importService: mockImportService,
        computerRepository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        consolidationService: mockConsolidationService,
        diverId: diverId,
      );
      final tagName = noComputer.defaultTagName;

      expect(
        tagName,
        matches(RegExp(r'^Dive Computer Import \d{4}-\d{2}-\d{2}$')),
      );
    });

    test('pads month and day with leading zeros', () {
      final tagName = adapter.defaultTagName;
      final datePart = tagName.split('Import ').last;
      final parts = datePart.split('-');

      expect(parts, hasLength(3));
      expect(parts[0].length, 4); // year
      expect(parts[1].length, 2); // zero-padded month
      expect(parts[2].length, 2); // zero-padded day
    });
  });
}
