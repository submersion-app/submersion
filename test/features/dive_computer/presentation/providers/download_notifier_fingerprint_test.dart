import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart'
    hide DiscoveredDevice;
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/domain/services/first_sync_cutoff.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

@GenerateMocks([DiveComputerRepository, DiveComputerService])
import 'download_notifier_fingerprint_test.mocks.dart';

void main() {
  late MockDiveComputerRepository mockRepository;
  late MockDiveComputerService mockService;
  late DownloadNotifier notifier;

  setUp(() {
    mockRepository = MockDiveComputerRepository();
    mockService = MockDiveComputerService();

    when(mockService.downloadEvents).thenAnswer((_) => const Stream.empty());

    notifier = DownloadNotifier(
      service: mockService,
      repository: mockRepository,
    );
  });

  tearDown(() {
    notifier.dispose();
  });

  group('fingerprint logic in startDownload', () {
    test('newDivesOnly defaults to true', () {
      expect(notifier.state.newDivesOnly, isTrue);
    });

    test('setNewDivesOnly updates state', () {
      notifier.setNewDivesOnly(false);
      expect(notifier.state.newDivesOnly, isFalse);

      notifier.setNewDivesOnly(true);
      expect(notifier.state.newDivesOnly, isTrue);
    });
  });

  group('sinceCutoff fingerprint synthesis', () {
    final shearwaterDevice = DiscoveredDevice(
      id: 'shearwater-1',
      name: 'Teric',
      connectionType: DeviceConnectionType.ble,
      address: '00:11:22:33:44:55',
      discoveredAt: DateTime(2026, 1, 1),
      recognizedModel: const DeviceModel(
        id: 'shearwater_teric',
        manufacturer: 'Shearwater',
        model: 'Teric',
        connectionTypes: [DeviceConnectionType.ble],
      ),
    );

    final suuntoDevice = DiscoveredDevice(
      id: 'suunto-1',
      name: 'D5',
      connectionType: DeviceConnectionType.ble,
      address: '00:11:22:33:44:66',
      discoveredAt: DateTime(2026, 1, 1),
      recognizedModel: const DeviceModel(
        id: 'suunto_d5',
        manufacturer: 'Suunto',
        model: 'D5',
        connectionTypes: [DeviceConnectionType.ble],
      ),
    );

    final computerWithoutFp = DiveComputer(
      id: 'computer-1',
      name: 'My Teric',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    final computerWithFp = DiveComputer(
      id: 'computer-2',
      name: 'My Teric',
      lastDiveFingerprint: 'stored-fingerprint',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    setUp(() {
      when(
        mockService.startDownload(
          any,
          fingerprint: anyNamed('fingerprint'),
          cutoff: anyNamed('cutoff'),
        ),
      ).thenAnswer((_) async {});
    });

    test('synthesizes fingerprint from cutoff for Shearwater with no stored '
        'fingerprint', () async {
      final cutoff = DateTime.utc(2026, 6, 12, 14, 30, 5);
      notifier.setSinceCutoff(cutoff);
      await notifier.startDownload(
        shearwaterDevice,
        computer: computerWithoutFp,
      );

      final captured =
          verify(
                mockService.startDownload(
                  any,
                  fingerprint: captureAnyNamed('fingerprint'),
                  cutoff: anyNamed('cutoff'),
                ),
              ).captured.single
              as String?;

      expect(captured, synthesizeShearwaterFingerprint(cutoff));
    });

    test('stored fingerprint wins over cutoff', () async {
      notifier.setSinceCutoff(DateTime.utc(2026, 6, 12));
      await notifier.startDownload(shearwaterDevice, computer: computerWithFp);

      final captured =
          verify(
                mockService.startDownload(
                  any,
                  fingerprint: captureAnyNamed('fingerprint'),
                  cutoff: anyNamed('cutoff'),
                ),
              ).captured.single
              as String?;

      expect(captured, 'stored-fingerprint');
    });

    test('no synthesis for non-Shearwater device', () async {
      notifier.setSinceCutoff(DateTime.utc(2026, 6, 12));
      await notifier.startDownload(suuntoDevice, computer: computerWithoutFp);

      final captured =
          verify(
                mockService.startDownload(
                  any,
                  fingerprint: captureAnyNamed('fingerprint'),
                  cutoff: anyNamed('cutoff'),
                ),
              ).captured.single
              as String?;

      expect(captured, isNull);
    });

    // Issue #6420: "Re-import all dives" can be limited to a date. The saved
    // marker stays out of it: it would skip the dives to import again.
    test('a re-import from a date sends the date, not the marker', () async {
      final cutoff = DateTime.utc(2026, 6, 12);
      notifier.setNewDivesOnly(false);
      notifier.setSinceCutoff(cutoff);
      await notifier.startDownload(shearwaterDevice, computer: computerWithFp);

      final captured =
          verify(
                mockService.startDownload(
                  any,
                  fingerprint: captureAnyNamed('fingerprint'),
                  cutoff: anyNamed('cutoff'),
                ),
              ).captured.single
              as String?;

      expect(captured, synthesizeShearwaterFingerprint(cutoff));
    });

    test('a re-import without a date sends no fingerprint', () async {
      notifier.setNewDivesOnly(false);
      await notifier.startDownload(shearwaterDevice, computer: computerWithFp);

      final captured =
          verify(
                mockService.startDownload(
                  any,
                  fingerprint: captureAnyNamed('fingerprint'),
                  cutoff: anyNamed('cutoff'),
                ),
              ).captured.single
              as String?;

      expect(captured, isNull);
    });

    // Issue #5820: only Shearwater stopped at the cutoff, through the
    // synthesized fingerprint, so an OSTC transferred its whole logbook.
    // The cutoff itself now reaches the native download, which ends a
    // newest-first transfer there.
    final ostcDevice = DiscoveredDevice(
      id: 'ostc-1',
      name: 'OSTC Sport',
      connectionType: DeviceConnectionType.ble,
      address: '00:11:22:33:44:77',
      discoveredAt: DateTime(2026, 1, 1),
      recognizedModel: const DeviceModel(
        id: 'hw_ostc_sport',
        manufacturer: 'Heinrichs Weikamp',
        model: 'OSTC Sport',
        connectionTypes: [DeviceConnectionType.ble],
      ),
    );

    Future<DateTime?> capturedCutoff() async {
      return verify(
            mockService.startDownload(
              any,
              fingerprint: anyNamed('fingerprint'),
              syncClock: anyNamed('syncClock'),
              cutoff: captureAnyNamed('cutoff'),
            ),
          ).captured.single
          as DateTime?;
    }

    test('sends the cutoff to the download of any computer', () async {
      final cutoff = DateTime.utc(2026, 6, 12);
      notifier.setSinceCutoff(cutoff);
      await notifier.startDownload(ostcDevice, computer: computerWithoutFp);

      expect(await capturedCutoff(), cutoff);
    });

    test(
      'sends the cutoff alongside a synthesized Shearwater fingerprint',
      () async {
        final cutoff = DateTime.utc(2026, 6, 12, 14, 30, 5);
        notifier.setSinceCutoff(cutoff);
        await notifier.startDownload(
          shearwaterDevice,
          computer: computerWithoutFp,
        );

        expect(await capturedCutoff(), cutoff);
      },
    );

    test('a stored fingerprint sends no cutoff', () async {
      notifier.setSinceCutoff(DateTime.utc(2026, 6, 12));
      await notifier.startDownload(ostcDevice, computer: computerWithFp);

      expect(await capturedCutoff(), isNull);
    });

    test('a re-import sends its cutoff despite a saved marker', () async {
      final cutoff = DateTime.utc(2026, 6, 12);
      notifier.setNewDivesOnly(false);
      notifier.setSinceCutoff(cutoff);
      await notifier.startDownload(ostcDevice, computer: computerWithFp);

      expect(await capturedCutoff(), cutoff);
    });

    test('a re-import without a date sends no cutoff', () async {
      notifier.setNewDivesOnly(false);
      await notifier.startDownload(ostcDevice, computer: computerWithFp);

      expect(await capturedCutoff(), isNull);
    });

    test('no cutoff when none was set', () async {
      await notifier.startDownload(ostcDevice, computer: computerWithoutFp);

      expect(await capturedCutoff(), isNull);
    });

    test('reset clears sinceCutoff', () {
      notifier.setSinceCutoff(DateTime.utc(2026, 6, 12));
      notifier.reset();
      expect(notifier.state.sinceCutoff, isNull);
    });

    test('sinceCutoff defaults to null', () {
      expect(notifier.state.sinceCutoff, isNull);
    });
  });

  group('error event sets errorCode', () {
    test('DownloadErrorEvent populates errorCode in state', () async {
      final controller = StreamController<DownloadEvent>.broadcast();
      when(mockService.downloadEvents).thenAnswer((_) => controller.stream);

      final testNotifier = DownloadNotifier(
        service: mockService,
        repository: mockRepository,
      );

      final device = DiscoveredDevice(
        id: 'test-1',
        name: 'Test Device',
        connectionType: DeviceConnectionType.usb,
        address: 'COM3',
        discoveredAt: DateTime(2026, 1, 1),
      );

      when(
        mockService.startDownload(any, fingerprint: anyNamed('fingerprint')),
      ).thenAnswer((_) async {});

      await testNotifier.startDownload(device);

      controller.add(
        DownloadErrorEvent(
          DiveComputerError(code: 'no_serial_ports', message: 'No ports'),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(testNotifier.state.errorCode, 'no_serial_ports');
      expect(testNotifier.state.errorMessage, 'No ports');
      expect(testNotifier.state.phase, DownloadPhase.error);

      testNotifier.dispose();
      await controller.close();
    });
  });

  // Issue #5820: a diver's log showed one full download and one that stopped
  // at a stale marker, but not which computer record each run used or what
  // marker it sent, so the two causes could not be told apart.
  group('the resume point is logged', () {
    final device = DiscoveredDevice(
      id: 'ostc-1',
      name: 'OSTCs 21211',
      connectionType: DeviceConnectionType.ble,
      address: 'DE90CD13',
      discoveredAt: DateTime(2026, 12, 17),
    );

    List<String> captureFingerprintLines() {
      final lines = <String>[];
      final sub = LoggerService.logStream
          .where(
            (e) =>
                e.level == LogLevel.info &&
                e.category == LogCategory.libdc &&
                e.message.startsWith('Fingerprint:'),
          )
          .listen((e) => lines.add(e.message));
      addTearDown(sub.cancel);
      return lines;
    }

    setUp(() {
      when(
        mockService.startDownload(
          any,
          fingerprint: anyNamed('fingerprint'),
          cutoff: anyNamed('cutoff'),
        ),
      ).thenAnswer((_) async {});
    });

    test('names the computer and the marker it sends', () async {
      final lines = captureFingerprintLines();
      await notifier.startDownload(
        device,
        computer: DiveComputer(
          id: 'b48670d3',
          name: 'OSTC Sport',
          lastDiveFingerprint: '1a0c010e27',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(lines, [
        'Fingerprint: computer b48670d3 has 1a0c010e27 saved; '
            'sending 1a0c010e27',
      ]);
    });

    test('says when no computer was matched before the download', () async {
      final lines = captureFingerprintLines();
      await notifier.startDownload(device);
      await Future<void>.delayed(Duration.zero);

      expect(lines, [
        'Fingerprint: no saved computer matched before the download; '
            'sending none',
      ]);
    });

    test('names the cutoff sent in place of a missing marker', () async {
      final lines = captureFingerprintLines();
      notifier.setSinceCutoff(DateTime.utc(2026, 12, 1));
      await notifier.startDownload(
        device,
        computer: DiveComputer(
          id: 'b48670d3',
          name: 'OSTC Sport',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(lines, [
        'Fingerprint: computer b48670d3 has none saved; sending none, '
            'cutoff 2026-12-01T00:00:00.000Z',
      ]);
    });

    test('an empty saved marker counts as none (#5820)', () async {
      final lines = captureFingerprintLines();
      notifier.setSinceCutoff(DateTime.utc(2026, 12, 1));
      await notifier.startDownload(
        device,
        computer: DiveComputer(
          id: 'solution',
          name: 'Suunto Solution',
          lastDiveFingerprint: '',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final captured = verify(
        mockService.startDownload(
          any,
          fingerprint: captureAnyNamed('fingerprint'),
          cutoff: captureAnyNamed('cutoff'),
        ),
      ).captured;
      expect(captured[0], isNull);
      expect(captured[1], DateTime.utc(2026, 12, 1));
      expect(lines, [
        'Fingerprint: computer solution has an empty marker saved; sending '
            'none, cutoff 2026-12-01T00:00:00.000Z',
      ]);
    });

    test('says when a full download was asked for', () async {
      final lines = captureFingerprintLines();
      notifier.setNewDivesOnly(false);
      await notifier.startDownload(
        device,
        computer: DiveComputer(
          id: 'b48670d3',
          name: 'OSTC Sport',
          lastDiveFingerprint: '1a0c010e27',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(lines, [
        'Fingerprint: computer b48670d3 has 1a0c010e27 saved; '
            'sending none, a full download was asked for',
      ]);
    });

    test('says when a re-import from a date was asked for', () async {
      final lines = captureFingerprintLines();
      notifier.setNewDivesOnly(false);
      notifier.setSinceCutoff(DateTime.utc(2026, 6, 12));
      await notifier.startDownload(
        device,
        computer: DiveComputer(
          id: 'b48670d3',
          name: 'OSTC Sport',
          lastDiveFingerprint: '1a0c010e27',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(lines, [
        'Fingerprint: computer b48670d3 has 1a0c010e27 saved; '
            'sending none, a re-import from a date was asked for, '
            'cutoff 2026-06-12T00:00:00.000Z',
      ]);
    });

    test('a cancel is logged', () async {
      when(mockService.cancelDownload()).thenAnswer((_) async {});
      final lines = <String>[];
      final sub = LoggerService.logStream
          .where((e) => e.category == LogCategory.libdc)
          .listen((e) => lines.add(e.message));
      addTearDown(sub.cancel);

      await notifier.startDownload(device);
      await notifier.cancelDownload();
      await Future<void>.delayed(Duration.zero);

      expect(lines, contains('Download cancelled by the diver'));
    });
  });

  group('download failures are logged', () {
    List<LogEntry> captureLibdcErrors() {
      final entries = <LogEntry>[];
      final sub = LoggerService.logStream
          .where(
            (e) => e.level == LogLevel.error && e.category == LogCategory.libdc,
          )
          .listen(entries.add);
      addTearDown(sub.cancel);
      return entries;
    }

    test('DownloadErrorEvent writes an ERROR log entry', () async {
      final controller = StreamController<DownloadEvent>.broadcast();
      addTearDown(controller.close);
      when(mockService.downloadEvents).thenAnswer((_) => controller.stream);
      when(
        mockService.startDownload(any, fingerprint: anyNamed('fingerprint')),
      ).thenAnswer((_) async {});

      final testNotifier = DownloadNotifier(
        service: mockService,
        repository: mockRepository,
      );
      addTearDown(testNotifier.dispose);

      final errorEntries = captureLibdcErrors();

      final device = DiscoveredDevice(
        id: 'test-err-1',
        name: 'Test Device',
        connectionType: DeviceConnectionType.ble,
        address: '00:11:22:33:44:55',
        discoveredAt: DateTime(2026, 1, 1),
      );

      await testNotifier.startDownload(device);

      controller.add(
        DownloadErrorEvent(
          DiveComputerError(
            code: 'comm_timeout',
            message: 'Communication timeout',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(errorEntries, hasLength(1));
      expect(errorEntries.first.message, contains('comm_timeout'));
      expect(errorEntries.first.message, contains('Communication timeout'));
    });

    test(
      'Exception thrown by startDownload writes an ERROR log entry',
      () async {
        when(
          mockService.downloadEvents,
        ).thenAnswer((_) => const Stream.empty());
        when(
          mockService.startDownload(any, fingerprint: anyNamed('fingerprint')),
        ).thenThrow(StateError('boom'));

        final testNotifier = DownloadNotifier(
          service: mockService,
          repository: mockRepository,
        );
        addTearDown(testNotifier.dispose);

        final errorEntries = captureLibdcErrors();

        final device = DiscoveredDevice(
          id: 'test-err-2',
          name: 'Test Device',
          connectionType: DeviceConnectionType.usb,
          address: 'COM3',
          discoveredAt: DateTime(2026, 1, 1),
        );

        await testNotifier.startDownload(device);
        await Future<void>.delayed(Duration.zero);

        expect(errorEntries, hasLength(1));
        expect(errorEntries.first.message, contains('boom'));
      },
    );

    test('startDownload catch block cancels the events subscription', () async {
      final controller = StreamController<DownloadEvent>.broadcast();
      addTearDown(controller.close);
      when(mockService.downloadEvents).thenAnswer((_) => controller.stream);
      when(
        mockService.startDownload(any, fingerprint: anyNamed('fingerprint')),
      ).thenThrow(StateError('boom'));

      final testNotifier = DownloadNotifier(
        service: mockService,
        repository: mockRepository,
      );
      addTearDown(testNotifier.dispose);

      final errorEntries = captureLibdcErrors();

      final device = DiscoveredDevice(
        id: 'test-err-3',
        name: 'Test Device',
        connectionType: DeviceConnectionType.usb,
        address: 'COM3',
        discoveredAt: DateTime(2026, 1, 1),
      );

      await testNotifier.startDownload(device);

      // If the catch block did not cancel the subscription, this stray
      // event would reach _onDownloadEvent and emit a second error log.
      controller.add(
        DownloadErrorEvent(
          DiveComputerError(code: 'stray', message: 'Stray event'),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(errorEntries, hasLength(1));
      expect(errorEntries.first.message, contains('boom'));
    });
  });
}
