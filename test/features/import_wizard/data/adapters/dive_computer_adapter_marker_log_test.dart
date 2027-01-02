import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';

import 'dive_computer_adapter_reimport_test.mocks.dart';

// Issue #5820: a diver's next download stopped at a marker three dives older
// than the newest one imported, and nothing in the log said what the import
// had saved. The import now logs the marker it saves, or why it kept the old
// one.
void main() {
  late MockDiveImportService importService;
  late MockDiveComputerRepository computers;

  final computer = DiveComputer.create(
    id: 'b48670d3',
    name: 'OSTC Sport',
    diverId: 'diver-1',
  );

  DownloadedDive dive(DateTime start, String fingerprint) => DownloadedDive(
    startTime: start,
    durationSeconds: 3000,
    maxDepth: 20.0,
    profile: const [],
    fingerprint: fingerprint,
  );

  final dives = [
    dive(DateTime(2026, 12, 16, 17, 49), '1a0c101131'),
    dive(DateTime(2026, 12, 2, 10, 40), '1a0c020a28'),
  ];

  const bundle = ImportBundle(
    source: ImportSourceInfo(
      type: ImportSourceType.diveComputer,
      displayName: 'OSTC Sport',
    ),
    groups: {
      ImportEntityType.dives: EntityGroup(
        items: [
          EntityItem(title: 'Dec 16, 2026', subtitle: ''),
          EntityItem(title: 'Dec 2, 2026', subtitle: ''),
        ],
        duplicateIndices: {0, 1},
      ),
    },
  );

  setUp(() {
    importService = MockDiveImportService();
    when(
      importService.unmatchedTransmitterSerials,
    ).thenReturn(const <String>[]);
    when(importService.countFittingNoConfiguration(any)).thenReturn(0);
    computers = MockDiveComputerRepository();
    when(computers.updateLastDownload(any)).thenAnswer((_) async {});
    when(computers.updateLastFingerprint(any, any)).thenAnswer((_) async {});
  });

  DiveComputerAdapter adapter() => DiveComputerAdapter(
    importService: importService,
    computerRepository: computers,
    diveRepository: MockDiveRepository(),
    consolidationService: MockDiveConsolidationService(),
    diverId: 'diver-1',
  );

  List<String> captureFingerprintLines() {
    final lines = <String>[];
    final sub = LoggerService.logStream
        .where((e) => e.message.startsWith('Fingerprint:'))
        .listen((e) => lines.add(e.message));
    addTearDown(sub.cancel);
    return lines;
  }

  Future<void> importSkippingAll(DiveComputerAdapter a) async {
    await a.performImport(
      bundle,
      {
        ImportEntityType.dives: {0, 1},
      },
      {
        ImportEntityType.dives: {
          0: DuplicateAction.skip,
          1: DuplicateAction.skip,
        },
      },
    );
    await Future<void>.delayed(Duration.zero);
  }

  test('logs the marker a completed download saves', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer)
      ..setDownloadedDives(dives);

    await importSkippingAll(a);

    verify(computers.updateLastFingerprint('b48670d3', '1a0c101131'));
    expect(lines, [
      'Fingerprint: saved 1a0c101131 on computer b48670d3, the newest of '
          '2 dives',
    ]);
  });

  test('logs that an interrupted newest-first download keeps the old '
      'marker', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer)
      ..setDownloadedDives(dives, interrupted: true);

    await importSkippingAll(a);

    verifyNever(computers.updateLastFingerprint(any, any));
    expect(lines, [
      'Fingerprint: no new marker saved on computer b48670d3 (it holds '
          'none); the download was interrupted before older dives arrived',
    ]);
  });

  test('logs that an import cancelled before any dive keeps the old '
      'marker', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer)
      ..setDownloadedDives(dives);
    final cancelled = ImportCancellationToken()..cancel();

    await a.performImport(
      bundle,
      {
        ImportEntityType.dives: {0, 1},
      },
      const {},
      cancelToken: cancelled,
    );
    await Future<void>.delayed(Duration.zero);

    verifyNever(computers.updateLastFingerprint(any, any));
    expect(lines, [
      'Fingerprint: no new marker saved on computer b48670d3 (it holds '
          'none); no dives were processed to take one from',
    ]);
  });

  test('names the marker the computer already holds', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer.copyWith(lastDiveFingerprint: '1a0c010e27'))
      ..setDownloadedDives(dives, interrupted: true);

    await importSkippingAll(a);

    expect(lines, [
      'Fingerprint: no new marker saved on computer b48670d3 (it holds '
          '1a0c010e27); the download was interrupted before older dives '
          'arrived',
    ]);
  });

  // Issue #6420: a re-import can be limited to a date.
  group('a re-import from a date', () {
    test('moves the marker when it reached the saved one', () async {
      final a = adapter()
        ..setComputer(computer.copyWith(lastDiveFingerprint: '1a0c020a28'))
        ..setSinceCutoff(DateTime.utc(2026, 11, 1))
        ..setDownloadedDives(dives);

      await importSkippingAll(a);

      verify(computers.updateLastFingerprint('b48670d3', '1a0c101131'));
    });

    test('keeps the marker when older dives were left out', () async {
      final lines = captureFingerprintLines();
      final a = adapter()
        ..setComputer(computer.copyWith(lastDiveFingerprint: '1a0c010e27'))
        ..setSinceCutoff(DateTime.utc(2026, 12, 1))
        ..setDownloadedDives(dives);

      await importSkippingAll(a);

      verifyNever(computers.updateLastFingerprint(any, any));
      expect(lines, [
        'Fingerprint: no new marker saved on computer b48670d3 (it holds '
            '1a0c010e27); the dives after the chosen date do not include the '
            'saved marker',
      ]);
    });

    test('never moves the marker back when cancelled part way', () async {
      final a = adapter()
        ..setComputer(computer.copyWith(lastDiveFingerprint: '1a0c101131'))
        ..setSinceCutoff(DateTime.utc(2026, 11, 1))
        ..setDownloadedDives(dives);
      final token = ImportCancellationToken();
      when(
        importService.importSingleDiveAsNew(
          any,
          computerId: anyNamed('computerId'),
          diverId: anyNamed('diverId'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          retainSourceDiveNumber: anyNamed('retainSourceDiveNumber'),
        ),
      ).thenAnswer((_) async {
        // The older of the two goes first; stop before the newer one.
        token.cancel();
        return 'dive-1';
      });

      await a.performImport(
        bundle,
        {
          ImportEntityType.dives: {0, 1},
        },
        {
          ImportEntityType.dives: {
            0: DuplicateAction.importAsNew,
            1: DuplicateAction.importAsNew,
          },
        },
        cancelToken: token,
      );

      verifyNever(computers.updateLastFingerprint(any, any));
    });

    test('with no saved marker, saves the newest', () async {
      final a = adapter()
        ..setComputer(computer)
        ..setSinceCutoff(DateTime.utc(2026, 12, 1))
        ..setDownloadedDives(dives);

      await importSkippingAll(a);

      verify(computers.updateLastFingerprint('b48670d3', '1a0c101131'));
    });
  });

  test('names an empty saved marker', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer.copyWith(lastDiveFingerprint: ''))
      ..setDownloadedDives(dives, interrupted: true);

    await importSkippingAll(a);

    expect(lines, [
      'Fingerprint: no new marker saved on computer b48670d3 (it holds '
          'an empty marker); the download was interrupted before older dives '
          'arrived',
    ]);
  });

  test('logs that no downloaded dive carried a fingerprint', () async {
    final lines = captureFingerprintLines();
    final a = adapter()
      ..setComputer(computer)
      ..setDownloadedDives([
        DownloadedDive(
          startTime: DateTime(2026, 12, 16, 17, 49),
          durationSeconds: 3000,
          maxDepth: 20.0,
          profile: const [],
        ),
      ]);

    await a.performImport(
      bundle,
      {
        ImportEntityType.dives: {0},
      },
      {
        ImportEntityType.dives: {0: DuplicateAction.skip},
      },
    );
    await Future<void>.delayed(Duration.zero);

    verifyNever(computers.updateLastFingerprint(any, any));
    expect(lines, [
      'Fingerprint: no new marker saved on computer b48670d3 (it holds '
          'none); no downloaded dive had a fingerprint',
    ]);
  });
}
