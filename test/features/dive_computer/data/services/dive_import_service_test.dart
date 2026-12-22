import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart'
    as codec;
import 'package:submersion/features/dive_log/domain/codecs/profile_series_summary.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

@GenerateMocks([DiveComputerRepository, DiveRepository])
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'dive_import_service_test.mocks.dart';

void main() {
  late MockDiveComputerRepository mockComputerRepo;
  late MockDiveRepository mockDiveRepo;
  late DiveImportService service;

  final computer = DiveComputer(
    id: 'comp-1',
    name: 'Test Computer',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  setUp(() {
    mockComputerRepo = MockDiveComputerRepository();
    mockDiveRepo = MockDiveRepository();

    service = DiveImportService(
      repository: mockComputerRepo,
      diveRepository: mockDiveRepo,
    );

    // Default: no known source keys (importDives prefetches this once per
    // batch for the fingerprint pass).
    when(
      mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
    ).thenAnswer((_) async => {});

    // Default: no duplicates found
    when(
      mockComputerRepo.findMatchingDiveWithScore(
        profileStartTime: anyNamed('profileStartTime'),
        toleranceMinutes: anyNamed('toleranceMinutes'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer((_) async => null);

    // Default: importProfile returns a dive id
    when(
      mockComputerRepo.importProfile(
        computerId: anyNamed('computerId'),
        profileStartTime: anyNamed('profileStartTime'),
        points: anyNamed('points'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        avgDepth: anyNamed('avgDepth'),
        isPrimary: anyNamed('isPrimary'),
        diverId: anyNamed('diverId'),
        tanks: anyNamed('tanks'),
        decoAlgorithm: anyNamed('decoAlgorithm'),
        gfLow: anyNamed('gfLow'),
        gfHigh: anyNamed('gfHigh'),
        decoConservatism: anyNamed('decoConservatism'),
        computerTissue: anyNamed('computerTissue'),
        events: anyNamed('events'),
        gasSwitches: anyNamed('gasSwitches'),
        diveNumber: anyNamed('diveNumber'),
        forceNew: anyNamed('forceNew'),
        rawData: anyNamed('rawData'),
        rawFingerprint: anyNamed('rawFingerprint'),
        descriptorVendor: anyNamed('descriptorVendor'),
        descriptorProduct: anyNamed('descriptorProduct'),
        descriptorModel: anyNamed('descriptorModel'),
        libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        addMissingTanks: anyNamed('addMissingTanks'),
        targetDiveId: anyNamed('targetDiveId'),
      ),
    ).thenAnswer((_) async => 'dive-id');
  });

  group('computer tissue', () {
    const snapshot = ComputerTissueSnapshot(
      start: ComputerTissueState(n2Bar: [0.79, 0.79]),
      end: ComputerTissueState(n2Bar: [0.9, 1.1]),
    );
    final dive = DownloadedDive(
      fingerprint: 'fp-tissue',
      startTime: DateTime(2026, 4, 1, 9, 0),
      durationSeconds: 1800,
      maxDepth: 18.0,
      profile: const [],
      computerTissue: snapshot,
    );

    ComputerTissueSnapshot? capturedTissue() =>
        verify(
              mockComputerRepo.importProfile(
                computerId: anyNamed('computerId'),
                profileStartTime: anyNamed('profileStartTime'),
                points: anyNamed('points'),
                durationSeconds: anyNamed('durationSeconds'),
                maxDepth: anyNamed('maxDepth'),
                avgDepth: anyNamed('avgDepth'),
                isPrimary: anyNamed('isPrimary'),
                diverId: anyNamed('diverId'),
                tanks: anyNamed('tanks'),
                decoAlgorithm: anyNamed('decoAlgorithm'),
                gfLow: anyNamed('gfLow'),
                gfHigh: anyNamed('gfHigh'),
                decoConservatism: anyNamed('decoConservatism'),
                computerTissue: captureAnyNamed('computerTissue'),
                events: anyNamed('events'),
                gasSwitches: anyNamed('gasSwitches'),
                diveNumber: anyNamed('diveNumber'),
                forceNew: anyNamed('forceNew'),
                rawData: anyNamed('rawData'),
                rawFingerprint: anyNamed('rawFingerprint'),
                descriptorVendor: anyNamed('descriptorVendor'),
                descriptorProduct: anyNamed('descriptorProduct'),
                descriptorModel: anyNamed('descriptorModel'),
                libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
                addMissingTanks: anyNamed('addMissingTanks'),
                targetDiveId: anyNamed('targetDiveId'),
              ),
            ).captured.single
            as ComputerTissueSnapshot?;

    test('a new dive hands the snapshot to the repository', () async {
      when(
        mockDiveRepo.getDiveNumberForDate(
          any,
          diverId: anyNamed('diverId'),
          startFrom: anyNamed('startFrom'),
        ),
      ).thenAnswer((_) async => 1);

      await service.importSingleDiveAsNew(dive, computerId: computer.id);

      expect(capturedTissue(), snapshot);
    });

    test('replacing an existing source hands the snapshot over too', () async {
      when(
        mockComputerRepo.clearSourceAndProfiles(
          diveId: anyNamed('diveId'),
          computerId: anyNamed('computerId'),
        ),
      ).thenAnswer((_) async => true);
      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'existing-dive-1',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'existing-dive-1',
          confidence: DuplicateConfidence.exact,
          score: 0.95,
        ),
      );

      await service.resolveConflict(
        conflict,
        ConflictResolution.replaceSource,
        computer.id,
      );

      expect(capturedTissue(), snapshot);
    });
  });

  group('DiveImportService dive numbering', () {
    test('assigns sequential dive numbers in chronological order', () async {
      final dive1 = DownloadedDive(
        fingerprint: 'fp1',
        startTime: DateTime(2026, 1, 1, 9, 0),
        durationSeconds: 3600,
        maxDepth: 20.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );
      final dive2 = DownloadedDive(
        fingerprint: 'fp2',
        startTime: DateTime(2026, 1, 2, 9, 0),
        durationSeconds: 3600,
        maxDepth: 25.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );
      final dive3 = DownloadedDive(
        fingerprint: 'fp3',
        startTime: DateTime(2026, 1, 3, 9, 0),
        durationSeconds: 3600,
        maxDepth: 30.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );

      // Simulate: 0 dives before dive1, 1 before dive2, 2 before dive3
      when(
        mockDiveRepo.getDiveNumberForDate(
          DateTime(2026, 1, 1, 9, 0),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => 1);
      when(
        mockDiveRepo.getDiveNumberForDate(
          DateTime(2026, 1, 2, 9, 0),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => 2);
      when(
        mockDiveRepo.getDiveNumberForDate(
          DateTime(2026, 1, 3, 9, 0),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => 3);

      await service.importDives(
        dives: [dive1, dive2, dive3],
        computer: computer,
      );

      // Verify each dive got the correct number
      verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: DateTime(2026, 1, 1, 9, 0),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: 1,
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);

      verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: DateTime(2026, 1, 2, 9, 0),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: 2,
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);

      verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: DateTime(2026, 1, 3, 9, 0),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: 3,
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);
    });

    test(
      'sorts newest-first device data to oldest-first before import',
      () async {
        // Device sends newest-first (common for dive computers)
        final newerDive = DownloadedDive(
          fingerprint: 'fp-newer',
          startTime: DateTime(2026, 3, 2, 14, 0),
          durationSeconds: 2400,
          maxDepth: 25.0,
          profile: const [],
          tanks: const [],
          events: const [],
        );
        final olderDive = DownloadedDive(
          fingerprint: 'fp-older',
          startTime: DateTime(2026, 3, 1, 10, 0),
          durationSeconds: 3600,
          maxDepth: 20.0,
          profile: const [],
          tanks: const [],
          events: const [],
        );

        when(
          mockDiveRepo.getDiveNumberForDate(
            DateTime(2026, 3, 1, 10, 0),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer((_) async => 1);
        when(
          mockDiveRepo.getDiveNumberForDate(
            DateTime(2026, 3, 2, 14, 0),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer((_) async => 2);

        // Pass dives newest-first (as dive computers deliver them)
        await service.importDives(
          dives: [newerDive, olderDive],
          computer: computer,
        );

        // Older dive should be imported first (dive number 1)
        verify(
          mockComputerRepo.importProfile(
            computerId: anyNamed('computerId'),
            profileStartTime: DateTime(2026, 3, 1, 10, 0),
            points: anyNamed('points'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            avgDepth: anyNamed('avgDepth'),
            isPrimary: anyNamed('isPrimary'),
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: 1,
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).called(1);

        // Newer dive should be imported second (dive number 2)
        verify(
          mockComputerRepo.importProfile(
            computerId: anyNamed('computerId'),
            profileStartTime: DateTime(2026, 3, 2, 14, 0),
            points: anyNamed('points'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            avgDepth: anyNamed('avgDepth'),
            isPrimary: anyNamed('isPrimary'),
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: 2,
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).called(1);
      },
    );

    test(
      'assigns correct number when importing between existing dives',
      () async {
        final dive = DownloadedDive(
          fingerprint: 'fp-mid',
          startTime: DateTime(2026, 6, 15, 10, 0),
          durationSeconds: 3600,
          maxDepth: 30.0,
          profile: const [],
          tanks: const [],
          events: const [],
        );

        // 5 dives already exist before this date, so this becomes dive #6
        when(
          mockDiveRepo.getDiveNumberForDate(
            DateTime(2026, 6, 15, 10, 0),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer((_) async => 6);

        await service.importDives(dives: [dive], computer: computer);

        verify(
          mockComputerRepo.importProfile(
            computerId: anyNamed('computerId'),
            profileStartTime: anyNamed('profileStartTime'),
            points: anyNamed('points'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            avgDepth: anyNamed('avgDepth'),
            isPrimary: anyNamed('isPrimary'),
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: 6,
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).called(1);
      },
    );

    test(
      'low-confidence duplicate in all mode passes forceNew to importProfile',
      () async {
        final dive = DownloadedDive(
          fingerprint: 'fp-lowconf',
          startTime: DateTime(2026, 3, 10, 9, 0),
          durationSeconds: 2400,
          maxDepth: 15.0,
          profile: const [],
          tanks: const [],
          events: const [],
        );

        // Return a low-confidence match (score 0.6 → possible, not likely)
        when(
          mockComputerRepo.findMatchingDiveWithScore(
            profileStartTime: anyNamed('profileStartTime'),
            toleranceMinutes: anyNamed('toleranceMinutes'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer(
          (_) async => const DiveMatchResult(
            diveId: 'existing-1',
            score: 0.6,
            timeDifferenceMs: 60000,
          ),
        );

        when(
          mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
        ).thenAnswer((_) async => 1);

        await service.importDives(
          dives: [dive],
          computer: computer,
          mode: ImportMode.all,
          defaultResolution: ConflictResolution.importAsNew,
          diverId: 'diver-1',
        );

        // Verify importProfile was called with forceNew: true
        verify(
          mockComputerRepo.importProfile(
            computerId: anyNamed('computerId'),
            profileStartTime: anyNamed('profileStartTime'),
            points: anyNamed('points'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            avgDepth: anyNamed('avgDepth'),
            isPrimary: anyNamed('isPrimary'),
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: anyNamed('diveNumber'),
            forceNew: true,
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          ),
        ).called(1);
      },
    );

    test('importSingleDiveAsNew passes forceNew to importProfile', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-single',
        startTime: DateTime(2026, 3, 10, 10, 0),
        durationSeconds: 1800,
        maxDepth: 12.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );

      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 5);

      await service.importSingleDiveAsNew(
        dive,
        computerId: computer.id,
        diverId: 'diver-1',
      );

      verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: true,
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);
    });

    group('retaining source dive numbers (issue #1832)', () {
      DownloadedDive numberedDive({int? diveNumber}) => DownloadedDive(
        diveNumber: diveNumber,
        fingerprint: 'fp-numbered',
        startTime: DateTime(2026, 3, 10, 10, 0),
        durationSeconds: 1800,
        maxDepth: 12.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );

      int? importedDiveNumber() =>
          verify(
                mockComputerRepo.importProfile(
                  computerId: anyNamed('computerId'),
                  profileStartTime: anyNamed('profileStartTime'),
                  points: anyNamed('points'),
                  durationSeconds: anyNamed('durationSeconds'),
                  maxDepth: anyNamed('maxDepth'),
                  avgDepth: anyNamed('avgDepth'),
                  isPrimary: anyNamed('isPrimary'),
                  diverId: anyNamed('diverId'),
                  tanks: anyNamed('tanks'),
                  decoAlgorithm: anyNamed('decoAlgorithm'),
                  gfLow: anyNamed('gfLow'),
                  gfHigh: anyNamed('gfHigh'),
                  decoConservatism: anyNamed('decoConservatism'),
                  events: anyNamed('events'),
                  gasSwitches: anyNamed('gasSwitches'),
                  diveNumber: captureAnyNamed('diveNumber'),
                  forceNew: anyNamed('forceNew'),
                  rawData: anyNamed('rawData'),
                  rawFingerprint: anyNamed('rawFingerprint'),
                  descriptorVendor: anyNamed('descriptorVendor'),
                  descriptorProduct: anyNamed('descriptorProduct'),
                  descriptorModel: anyNamed('descriptorModel'),
                  libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
                ),
              ).captured.single
              as int?;

      setUp(() {
        when(
          mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
        ).thenAnswer((_) async => 5);
      });

      test('uses the dive number the source reported', () async {
        await service.importSingleDiveAsNew(
          numberedDive(diveNumber: 412),
          computerId: computer.id,
          diverId: 'diver-1',
          retainSourceDiveNumber: true,
        );

        expect(importedDiveNumber(), 412);
        verifyNever(
          mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
        );
      });

      test('numbers the dive chronologically when the source has no '
          'number', () async {
        await service.importSingleDiveAsNew(
          numberedDive(),
          computerId: computer.id,
          diverId: 'diver-1',
          retainSourceDiveNumber: true,
        );

        expect(importedDiveNumber(), 5);
      });

      test('ignores the source number unless asked to retain it', () async {
        await service.importSingleDiveAsNew(
          numberedDive(diveNumber: 412),
          computerId: computer.id,
          diverId: 'diver-1',
        );

        expect(importedDiveNumber(), 5);
      });
    });

    test('resolveConflict with importAsNew assigns dive number', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-conflict',
        startTime: DateTime(2026, 5, 10, 9, 0),
        durationSeconds: 2700,
        maxDepth: 18.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );

      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'existing-dive-id',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'existing-dive-id',
          confidence: DuplicateConfidence.likely,
          score: 0.85,
        ),
      );

      // 3 existing dives before this date
      when(
        mockDiveRepo.getDiveNumberForDate(
          DateTime(2026, 5, 10, 9, 0),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => 4);

      await service.resolveConflict(
        conflict,
        ConflictResolution.importAsNew,
        computer.id,
        diverId: 'diver-1',
      );

      verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: 4,
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).called(1);
    });

    test(
      'resolveConflict with replaceSource calls clearSourceAndProfiles then importProfile',
      () async {
        final dive = DownloadedDive(
          fingerprint: 'fp-replace',
          startTime: DateTime(2026, 4, 5, 8, 30),
          durationSeconds: 3000,
          maxDepth: 22.0,
          avgDepth: 14.5,
          profile: const [],
          tanks: const [],
          events: const [],
          rawData: Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF]),
          rawFingerprint: Uint8List.fromList([0x01, 0x02, 0x03]),
        );

        final conflict = ImportConflict(
          downloaded: dive,
          existingDiveId: 'existing-dive-42',
          duplicateResult: const DuplicateResult(
            matchingDiveId: 'existing-dive-42',
            confidence: DuplicateConfidence.exact,
            score: 0.95,
          ),
        );

        // Stub clearSourceAndProfiles
        when(
          mockComputerRepo.clearSourceAndProfiles(
            diveId: anyNamed('diveId'),
            computerId: anyNamed('computerId'),
          ),
        ).thenAnswer((_) async => true);

        final result = await service.resolveConflict(
          conflict,
          ConflictResolution.replaceSource,
          computer.id,
          descriptorVendor: 'Shearwater',
          descriptorProduct: 'Perdix',
          descriptorModel: 42,
          libdivecomputerVersion: '0.8.0',
        );

        // Returns the existing dive ID
        expect(result, equals('existing-dive-42'));

        // Verify clearSourceAndProfiles was called with correct IDs
        verify(
          mockComputerRepo.clearSourceAndProfiles(
            diveId: 'existing-dive-42',
            computerId: computer.id,
          ),
        ).called(1);

        // Verify importProfile was called with isPrimary: true (the cleared
        // reading was primary), descriptor fields, rawData, rawFingerprint,
        // and avgDepth
        verify(
          mockComputerRepo.importProfile(
            computerId: computer.id,
            profileStartTime: DateTime(2026, 4, 5, 8, 30),
            points: anyNamed('points'),
            durationSeconds: 3000,
            maxDepth: 22.0,
            avgDepth: 14.5,
            isPrimary: true,
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: anyNamed('diveNumber'),
            forceNew: anyNamed('forceNew'),
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: 'Shearwater',
            descriptorProduct: 'Perdix',
            descriptorModel: 42,
            libdivecomputerVersion: '0.8.0',
            addMissingTanks: true,
            // Named, so a dive moved since it was matched is still found.
            targetDiveId: 'existing-dive-42',
          ),
        ).called(1);
      },
    );

    test('resolveConflict with replaceSource forwards the dive gas switches to '
        'importProfile', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-replace-gas',
        startTime: DateTime(2026, 4, 6, 9, 0),
        durationSeconds: 3000,
        maxDepth: 25.0,
        profile: const [],
        tanks: const [],
        events: const [],
        gasSwitches: const [
          GasSwitchEvent(timeSeconds: 600, depth: 12.0, toTankIndex: 1),
        ],
        rawData: Uint8List.fromList([0xDE, 0xAD]),
      );

      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'existing-dive-77',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'existing-dive-77',
          confidence: DuplicateConfidence.exact,
          score: 0.95,
        ),
      );

      when(
        mockComputerRepo.clearSourceAndProfiles(
          diveId: anyNamed('diveId'),
          computerId: anyNamed('computerId'),
        ),
      ).thenAnswer((_) async => true);

      await service.resolveConflict(
        conflict,
        ConflictResolution.replaceSource,
        computer.id,
      );

      final captured =
          verify(
                mockComputerRepo.importProfile(
                  computerId: anyNamed('computerId'),
                  profileStartTime: anyNamed('profileStartTime'),
                  points: anyNamed('points'),
                  durationSeconds: anyNamed('durationSeconds'),
                  maxDepth: anyNamed('maxDepth'),
                  avgDepth: anyNamed('avgDepth'),
                  isPrimary: anyNamed('isPrimary'),
                  diverId: anyNamed('diverId'),
                  tanks: anyNamed('tanks'),
                  decoAlgorithm: anyNamed('decoAlgorithm'),
                  gfLow: anyNamed('gfLow'),
                  gfHigh: anyNamed('gfHigh'),
                  decoConservatism: anyNamed('decoConservatism'),
                  events: anyNamed('events'),
                  gasSwitches: captureAnyNamed('gasSwitches'),
                  diveNumber: anyNamed('diveNumber'),
                  forceNew: anyNamed('forceNew'),
                  rawData: anyNamed('rawData'),
                  rawFingerprint: anyNamed('rawFingerprint'),
                  descriptorVendor: anyNamed('descriptorVendor'),
                  descriptorProduct: anyNamed('descriptorProduct'),
                  descriptorModel: anyNamed('descriptorModel'),
                  libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
                  addMissingTanks: anyNamed('addMissingTanks'),
                  targetDiveId: anyNamed('targetDiveId'),
                ),
              ).captured.single
              as List<GasSwitchData>;

      expect(captured, hasLength(1));
      expect(captured.single.timestamp, 600);
      expect(captured.single.depth, 12.0);
      expect(captured.single.toTankIndex, 1);
    });

    test('resolveConflict with replaceSource re-imports a secondary reading '
        'as a secondary (#2582)', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-replace-secondary',
        startTime: DateTime(2026, 4, 7, 9, 0),
        durationSeconds: 3000,
        maxDepth: 25.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );
      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'existing-dive-78',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'existing-dive-78',
          confidence: DuplicateConfidence.exact,
          score: 0.95,
        ),
      );
      when(
        mockComputerRepo.clearSourceAndProfiles(
          diveId: anyNamed('diveId'),
          computerId: anyNamed('computerId'),
        ),
      ).thenAnswer((_) async => false);

      await service.resolveConflict(
        conflict,
        ConflictResolution.replaceSource,
        computer.id,
      );

      final captured = verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: captureAnyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          addMissingTanks: anyNamed('addMissingTanks'),
          targetDiveId: anyNamed('targetDiveId'),
        ),
      ).captured;

      expect(captured, [false]);
    });

    test('resolveConflict with consolidate returns null', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-consolidate',
        startTime: DateTime(2026, 4, 10, 11, 0),
        durationSeconds: 2400,
        maxDepth: 18.0,
        profile: const [],
        tanks: const [],
        events: const [],
      );

      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'existing-dive-99',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'existing-dive-99',
          confidence: DuplicateConfidence.likely,
          score: 0.80,
        ),
      );

      final result = await service.resolveConflict(
        conflict,
        ConflictResolution.consolidate,
        computer.id,
      );

      expect(result, isNull);
      expect(conflict.resolution, ConflictResolution.consolidate);

      // Neither clearSourceAndProfiles nor importProfile should be called
      verifyNever(
        mockComputerRepo.clearSourceAndProfiles(
          diveId: anyNamed('diveId'),
          computerId: anyNamed('computerId'),
        ),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // detectDuplicate (Task 8 finding 1)
  // ---------------------------------------------------------------------------

  group('detectDuplicate', () {
    test('sets matchedExistingSource=true and score 1.0 on a fingerprint hit '
        'against an existing dive\'s source keys', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-source-hit',
        startTime: DateTime(2026, 5, 1, 9, 0),
        durationSeconds: 3000,
        maxDepth: 20.0,
        profile: const [],
        tanks: const [],
        events: const [],
        rawFingerprint: Uint8List.fromList([0xAA, 0xBB, 0xCC]),
      );

      when(
        mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
      ).thenAnswer(
        (_) async => {
          'existing-dive-source-hit': {'AABBCC'},
        },
      );

      final result = await service.detectDuplicate(dive, diverId: 'diver-1');

      expect(result.isDuplicate, isTrue);
      expect(result.matchingDiveId, 'existing-dive-source-hit');
      expect(result.score, 1.0);
      expect(result.confidence, DuplicateConfidence.exact);
      expect(result.matchedExistingSource, isTrue);

      // The fingerprint pass short-circuits fuzzy matching entirely.
      verifyNever(
        mockComputerRepo.findMatchingDiveWithScore(
          profileStartTime: anyNamed('profileStartTime'),
          toleranceMinutes: anyNamed('toleranceMinutes'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          diverId: anyNamed('diverId'),
        ),
      );
    });

    test('a prefetched sourceKeysCache is used instead of querying the '
        'repository per dive', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-cached-hit',
        startTime: DateTime(2026, 5, 1, 10, 0),
        durationSeconds: 3000,
        maxDepth: 20.0,
        profile: const [],
        tanks: const [],
        events: const [],
        rawFingerprint: Uint8List.fromList([0xAA, 0xBB, 0xCC]),
      );

      final result = await service.detectDuplicate(
        dive,
        diverId: 'diver-1',
        sourceKeysCache: {
          'existing-dive-cached': {'AABBCC'},
        },
      );

      expect(result.isDuplicate, isTrue);
      expect(result.matchingDiveId, 'existing-dive-cached');
      expect(result.matchedExistingSource, isTrue);
      // The cache fully replaces the per-dive repository query.
      verifyNever(
        mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
      );
    });

    test('leaves matchedExistingSource=false for a fuzzy time/depth/duration '
        'match with no source-key hit', () async {
      final dive = DownloadedDive(
        fingerprint: 'fp-fuzzy',
        startTime: DateTime(2026, 5, 2, 9, 0),
        durationSeconds: 3000,
        maxDepth: 20.0,
        profile: const [],
        tanks: const [],
        events: const [],
        rawFingerprint: Uint8List.fromList([0x11, 0x22, 0x33]),
      );

      // No source-key hit for this fingerprint.
      when(
        mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => {});

      when(
        mockComputerRepo.findMatchingDiveWithScore(
          profileStartTime: anyNamed('profileStartTime'),
          toleranceMinutes: anyNamed('toleranceMinutes'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer(
        (_) async => const DiveMatchResult(
          diveId: 'existing-dive-fuzzy',
          score: 0.8,
          timeDifferenceMs: 60000,
        ),
      );

      final result = await service.detectDuplicate(dive, diverId: 'diver-1');

      expect(result.isDuplicate, isTrue);
      expect(result.matchingDiveId, 'existing-dive-fuzzy');
      expect(result.matchedExistingSource, isFalse);
    });

    test(
      'leaves matchedExistingSource=false when no match is found at all',
      () async {
        final dive = DownloadedDive(
          fingerprint: 'fp-none',
          startTime: DateTime(2026, 5, 3, 9, 0),
          durationSeconds: 3000,
          maxDepth: 20.0,
          profile: const [],
          tanks: const [],
          events: const [],
        );

        final result = await service.detectDuplicate(dive, diverId: 'diver-1');

        expect(result.isDuplicate, isFalse);
        expect(result.matchedExistingSource, isFalse);
      },
    );
  });

  // ---------------------------------------------------------------------------
  // detectDuplicate: same-computer contained segment (Dunkerque scenario --
  // one physical dive the computer split on a brief surface pause, whose
  // first half is already merged into a longer dive).
  // ---------------------------------------------------------------------------

  group('detectDuplicate contained segment', () {
    // 30-minute existing dive on comp-1, sampled every 30s from a flat 10m.
    List<codec.ProfileSample> existingSamples() => [
      for (var t = 0; t <= 1800; t += 30)
        codec.ProfileSample(timestamp: t, depth: 10.0),
    ];

    ProfileSeries existingSeries({
      String id = 'series-1',
      List<codec.ProfileSample>? samples,
    }) {
      final s = samples ?? existingSamples();
      return ProfileSeries(
        id: id,
        diveId: 'existing-merged-dive',
        isPrimary: true,
        summary: ProfileSeriesSummary.of(s),
        samples: s,
        codecVersion: 1,
        createdAt: 0,
        updatedAt: 0,
      );
    }

    ({String diveId, String seriesId, DateTime effectiveStart}) candidate({
      String diveId = 'existing-merged-dive',
      String seriesId = 'series-1',
      DateTime? effectiveStart,
    }) => (
      diveId: diveId,
      seriesId: seriesId,
      effectiveStart: effectiveStart ?? DateTime(2026, 6, 1, 19, 52),
    );

    DownloadedDive segmentDive({
      required DateTime startTime,
      required List<ProfileSample> profile,
    }) => DownloadedDive(
      startTime: startTime,
      durationSeconds: (profile.isEmpty ? 0 : profile.last.timeSeconds),
      maxDepth: 10.0,
      profile: profile,
      tanks: const [],
      events: const [],
    );

    setUp(() {
      // No fingerprint / whole-dive fuzzy match on any of these tests --
      // the contained-segment pass only runs once those have both missed.
      when(
        mockDiveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => {});
      when(
        mockComputerRepo.findMatchingDiveWithScore(
          profileStartTime: anyNamed('profileStartTime'),
          toleranceMinutes: anyNamed('toleranceMinutes'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => null);
    });

    test('matches a native second segment whose curve retraces part of an '
        'already-merged dive on the same computer', () async {
      // The watch's own second log entry starts 20 minutes into the
      // already-merged dive's timeline and runs another 10 minutes.
      final dive = segmentDive(
        startTime: DateTime(2026, 6, 1, 20, 12),
        profile: [
          for (var t = 0; t <= 600; t += 30)
            ProfileSample(timeSeconds: t, depth: 10.0),
        ],
      );

      when(
        mockComputerRepo.findComputerDivesContainingTime(
          computerId: anyNamed('computerId'),
          time: anyNamed('time'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => [candidate()]);
      when(
        mockComputerRepo.getProfileSeriesById('series-1'),
      ).thenAnswer((_) async => existingSeries());

      final result = await service.detectDuplicate(
        dive,
        diverId: 'diver-1',
        computerId: 'comp-1',
      );

      expect(result.isDuplicate, isTrue);
      expect(result.matchingDiveId, 'existing-merged-dive');
      expect(result.confidence, DuplicateConfidence.exact);
      expect(result.matchedExistingSource, isTrue);
      // The merged, all-sources profile is never touched: only the specific
      // series the containment query matched, which can differ from it in a
      // multi-source or edited dive (Copilot review on #1852).
      verifyNever(mockDiveRepo.getDiveForAnalysis(any));
    });

    test('compares against the matched series alone, not a dive merged from '
        'multiple computers', () async {
      // The existing dive has TWO series: comp-1's real recording (flat
      // 10m, what the incoming segment should match) and comp-2's, at a
      // very different depth. A merged, all-sources profile would blend
      // the two and could push the mean error over the match threshold,
      // or coincidentally still pass -- either way, on the wrong data.
      final dive = segmentDive(
        startTime: DateTime(2026, 6, 1, 20, 12),
        profile: [
          for (var t = 0; t <= 600; t += 30)
            ProfileSample(timeSeconds: t, depth: 10.0),
        ],
      );

      when(
        mockComputerRepo.findComputerDivesContainingTime(
          computerId: anyNamed('computerId'),
          time: anyNamed('time'),
          diverId: anyNamed('diverId'),
        ),
      ).thenAnswer((_) async => [candidate(seriesId: 'series-comp1')]);
      when(
        mockComputerRepo.getProfileSeriesById('series-comp1'),
      ).thenAnswer((_) async => existingSeries(id: 'series-comp1'));
      // A comp-2 series must never even be looked up for this candidate.
      when(mockComputerRepo.getProfileSeriesById('series-comp2')).thenAnswer(
        (_) async => existingSeries(
          id: 'series-comp2',
          samples: [
            for (var t = 0; t <= 1800; t += 30)
              codec.ProfileSample(timestamp: t, depth: 40.0),
          ],
        ),
      );

      final result = await service.detectDuplicate(
        dive,
        diverId: 'diver-1',
        computerId: 'comp-1',
      );

      expect(result.isDuplicate, isTrue);
      expect(result.matchingDiveId, 'existing-merged-dive');
      verifyNever(mockComputerRepo.getProfileSeriesById('series-comp2'));
    });

    test(
      'does not match a same-computer candidate whose curve disagrees',
      () async {
        final dive = segmentDive(
          startTime: DateTime(2026, 6, 1, 20, 12),
          profile: [
            for (var t = 0; t <= 600; t += 30)
              ProfileSample(timeSeconds: t, depth: 25.0), // wrong depth
          ],
        );

        when(
          mockComputerRepo.findComputerDivesContainingTime(
            computerId: anyNamed('computerId'),
            time: anyNamed('time'),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer((_) async => [candidate()]);
        when(
          mockComputerRepo.getProfileSeriesById('series-1'),
        ).thenAnswer((_) async => existingSeries());

        final result = await service.detectDuplicate(
          dive,
          diverId: 'diver-1',
          computerId: 'comp-1',
        );

        expect(result.isDuplicate, isFalse);
      },
    );

    test('is never consulted when no computerId is given', () async {
      final dive = segmentDive(
        startTime: DateTime(2026, 6, 1, 20, 12),
        profile: [
          for (var t = 0; t <= 600; t += 30)
            ProfileSample(timeSeconds: t, depth: 10.0),
        ],
      );

      final result = await service.detectDuplicate(dive, diverId: 'diver-1');

      expect(result.isDuplicate, isFalse);
      verifyNever(
        mockComputerRepo.findComputerDivesContainingTime(
          computerId: anyNamed('computerId'),
          time: anyNamed('time'),
          diverId: anyNamed('diverId'),
        ),
      );
    });

    test(
      'is never consulted when the whole-dive fuzzy pass already matched',
      () async {
        final dive = segmentDive(
          startTime: DateTime(2026, 6, 1, 20, 12),
          profile: [
            for (var t = 0; t <= 600; t += 30)
              ProfileSample(timeSeconds: t, depth: 10.0),
          ],
        );

        when(
          mockComputerRepo.findMatchingDiveWithScore(
            profileStartTime: anyNamed('profileStartTime'),
            toleranceMinutes: anyNamed('toleranceMinutes'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            diverId: anyNamed('diverId'),
          ),
        ).thenAnswer(
          (_) async => const DiveMatchResult(
            diveId: 'some-other-dive',
            score: 0.9,
            timeDifferenceMs: 1000,
          ),
        );

        final result = await service.detectDuplicate(
          dive,
          diverId: 'diver-1',
          computerId: 'comp-1',
        );

        expect(result.matchingDiveId, 'some-other-dive');
        verifyNever(
          mockComputerRepo.findComputerDivesContainingTime(
            computerId: anyNamed('computerId'),
            time: anyNamed('time'),
            diverId: anyNamed('diverId'),
          ),
        );
      },
    );
  });

  group('default tank preset for downloads (issue #386)', () {
    final al80 = TankPresetEntity.fromBuiltIn(TankPresets.al80);

    DownloadedDive diveWithPressureOnlyTank() => DownloadedDive(
      fingerprint: 'fp-al',
      startTime: DateTime(2026, 2, 1, 9, 0),
      durationSeconds: 2700,
      maxDepth: 18.0,
      profile: const [],
      tanks: const [
        DownloadedTank(
          index: 0,
          o2Percent: 21.0,
          startPressure: 200.0,
          endPressure: 60.0,
        ),
      ],
      events: const [],
    );

    DownloadedDive diveWithSerialTank(String serial) => DownloadedDive(
      fingerprint: 'fp-$serial',
      startTime: DateTime(2026, 2, 1, 9, 0),
      durationSeconds: 2700,
      maxDepth: 18.0,
      profile: const [],
      tanks: [
        DownloadedTank(
          index: 0,
          o2Percent: 21.0,
          startPressure: 200.0,
          endPressure: 60.0,
          transmitterSerial: serial,
        ),
      ],
      events: const [],
    );

    List<TankData> importedTanks() {
      final captured = verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: captureAnyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).captured;
      return captured.single as List<TankData>;
    }

    setUp(() {
      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 1);
    });

    group('transmitter registry', () {
      Transmitter entry() => Transmitter(
        id: 'e1',
        transmitterSerial: '180777',
        label: 'O2',
        role: TankRole.oxygenSupply,
        volumeL: 2.0,
        workingPressureBar: 232,
        material: TankMaterial.steel,
        equipmentId: 'g1',
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
      );

      test(
        'a matched serial sets role, gear and size before the preset',
        () async {
          service = DiveImportService(
            repository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            defaultTankPresetForImports: (_) async => al80,
            transmitterMatcherForImports: (_) async =>
                TransmitterMatcher.fromEntries([entry()]),
          );

          await service.importDives(
            dives: [diveWithSerialTank('180777')],
            computer: computer,
          );

          final tank = importedTanks().single;
          expect(tank.role, 'oxygenSupply');
          expect(tank.equipmentId, 'g1');
          expect(tank.tankName, isNull);
          expect(
            tank.volumeLiters,
            2.0,
            reason: 'registry, not the AL80 preset',
          );
          expect(tank.presetName, isNull);
        },
      );

      test(
        'an unmatched serial still gets the default preset and is reported',
        () async {
          service = DiveImportService(
            repository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            defaultTankPresetForImports: (_) async => al80,
            transmitterMatcherForImports: (_) async =>
                TransmitterMatcher.fromEntries([entry()]),
          );

          final result = await service.importDives(
            dives: [diveWithSerialTank('999')],
            computer: computer,
          );

          expect(importedTanks().single.volumeLiters, al80.volumeLiters);
          expect(result.unmatchedTransmitterSerials, ['999']);
        },
      );

      test('a loader that throws degrades to no mapping', () async {
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          transmitterMatcherForImports: (_) async => throw StateError('db'),
        );

        final result = await service.importDives(
          dives: [diveWithSerialTank('180777')],
          computer: computer,
        );

        expect(result.imported, 1);
        expect(importedTanks().single.role, isNot('oxygenSupply'));
      });

      test('both loaders receive the diver the dive is imported for', () async {
        final tankDivers = <String?>[];
        final matcherDivers = <String?>[];
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          defaultTankPresetForImports: (diverId) async {
            tankDivers.add(diverId);
            return null;
          },
          transmitterMatcherForImports: (diverId) async {
            matcherDivers.add(diverId);
            return const TransmitterMatcher.empty();
          },
        );

        await service.importSingleDiveAsNew(
          diveWithSerialTank('180777'),
          computerId: computer.id,
          diverId: 'mitchell',
        );

        expect(tankDivers, ['mitchell']);
        expect(matcherDivers, ['mitchell']);
      });

      test('a reset clears serials from an earlier run', () async {
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          transmitterMatcherForImports: (_) async =>
              TransmitterMatcher.fromEntries([entry()]),
        );
        await service.importSingleDiveAsNew(
          diveWithSerialTank('555'),
          computerId: computer.id,
        );
        expect(service.unmatchedTransmitterSerials, ['555']);

        service.resetUnmatchedTransmitterSerials();

        expect(service.unmatchedTransmitterSerials, isEmpty);
      });

      // Issue #5323: a dive whose placed transmitters fit no configuration,
      // or several, is set up by nothing, so the download says so.
      test('a dive no configuration fits is counted until a reset', () async {
        final t0 = DateTime.utc(2026, 12, 1);
        CylinderConfig config(String id, TankRole role) => CylinderConfig(
          id: id,
          name: id,
          items: [
            CylinderConfigItem(
              id: '$id-1',
              configId: id,
              tankRole: role,
              transmitterEquipmentId: 'gps',
              createdAt: t0,
              updatedAt: t0,
            ),
          ],
          createdAt: t0,
          updatedAt: t0,
        );
        final key = Transmitter(
          id: 'k1',
          transmitterSerial: '555',
          transmitterEquipmentId: 'gps',
          label: 'GPS',
          createdAt: t0,
          updatedAt: t0,
        );
        Future<int> countAfterImport(List<CylinderConfig> configs) async {
          service = DiveImportService(
            repository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            transmitterMatcherForImports: (_) async =>
                TransmitterMatcher.fromEntries([key], configurations: configs),
          );
          final dive = diveWithSerialTank('555');
          await service.importSingleDiveAsNew(dive, computerId: computer.id);
          return service.countFittingNoConfiguration([dive]);
        }

        // Singles and doubles on the one transmitter tie.
        expect(
          await countAfterImport([
            config('singles', TankRole.backGas),
            config('doubles', TankRole.twinSet),
          ]),
          1,
        );
        service.resetUnmatchedTransmitterSerials();
        expect(
          service.countFittingNoConfiguration([diveWithSerialTank('555')]),
          0,
        );
        expect(
          await countAfterImport([config('doubles', TankRole.twinSet)]),
          0,
        );
      });

      test('a dive written elsewhere, as a planned dive\'s fill, is counted '
          'when no configuration fits', () async {
        final t0 = DateTime.utc(2026, 12, 1);
        CylinderConfig config(String id, TankRole role) => CylinderConfig(
          id: id,
          name: id,
          items: [
            CylinderConfigItem(
              id: '$id-1',
              configId: id,
              tankRole: role,
              transmitterEquipmentId: 'gps',
              createdAt: t0,
              updatedAt: t0,
            ),
          ],
          createdAt: t0,
          updatedAt: t0,
        );
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          transmitterMatcherForImports: (_) async =>
              TransmitterMatcher.fromEntries(
                [
                  Transmitter(
                    id: 'k1',
                    transmitterSerial: '555',
                    transmitterEquipmentId: 'gps',
                    label: 'GPS',
                    createdAt: t0,
                    updatedAt: t0,
                  ),
                ],
                configurations: [
                  config('singles', TankRole.backGas),
                  config('doubles', TankRole.twinSet),
                ],
              ),
        );
        final dive = diveWithSerialTank('555');

        await service.noteConfigurationFit(dive, computerId: computer.id);

        expect(service.countFittingNoConfiguration([dive]), 1);
      });

      test('importDives reports only its own batch', () async {
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          transmitterMatcherForImports: (_) async =>
              TransmitterMatcher.fromEntries([entry()]),
        );
        await service.importSingleDiveAsNew(
          diveWithSerialTank('555'),
          computerId: computer.id,
        );

        final result = await service.importDives(
          dives: [diveWithSerialTank('180777')],
          computer: computer,
        );

        expect(result.unmatchedTransmitterSerials, isEmpty);
      });

      test(
        'applies on the import-as-new path and remembers the serial',
        () async {
          service = DiveImportService(
            repository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            transmitterMatcherForImports: (_) async =>
                TransmitterMatcher.fromEntries([entry()]),
          );

          await service.importSingleDiveAsNew(
            diveWithSerialTank('180777'),
            computerId: computer.id,
          );
          await service.importSingleDiveAsNew(
            diveWithSerialTank('555'),
            computerId: computer.id,
          );

          expect(service.unmatchedTransmitterSerials, ['555']);
        },
      );

      // #3307: once the registry says the "OC" transmitter is the bailout,
      // it takes the gas list's bailout cylinder instead of keeping 100% O2
      // beside a duplicate.
      test(
        'a registry bailout claims the computer\'s bailout cylinder',
        () async {
          service = DiveImportService(
            repository: mockComputerRepo,
            diveRepository: mockDiveRepo,
            transmitterMatcherForImports: (_) async =>
                TransmitterMatcher.fromEntries([
                  Transmitter(
                    id: 'e2',
                    transmitterSerial: '180777',
                    label: 'OC',
                    role: TankRole.bailout,
                    createdAt: DateTime.utc(2026, 9, 1),
                    updatedAt: DateTime.utc(2026, 9, 1),
                  ),
                ]),
          );

          await service.importDives(
            dives: [
              DownloadedDive(
                fingerprint: 'fp-ccr',
                startTime: DateTime(2026, 2, 1, 9, 0),
                durationSeconds: 3000,
                maxDepth: 40.0,
                diveMode: DiveMode.ccr,
                profile: const [],
                tanks: const [
                  DownloadedTank(
                    index: 0,
                    o2Percent: 100.0,
                    role: 'oxygenSupply',
                    roleSource: TankRoleSource.transmitterName,
                    transmitterSerial: '180777',
                    mixRecorded: false,
                  ),
                  DownloadedTank(
                    index: 3,
                    o2Percent: 18.0,
                    hePercent: 45.0,
                    role: 'bailout',
                  ),
                ],
                gasSwitches: const [
                  GasSwitchEvent(
                    timeSeconds: 2400,
                    depth: 40.0,
                    toTankIndex: 3,
                  ),
                ],
                events: const [],
              ),
            ],
            computer: computer,
          );

          final captured = verify(
            mockComputerRepo.importProfile(
              computerId: anyNamed('computerId'),
              profileStartTime: anyNamed('profileStartTime'),
              points: anyNamed('points'),
              durationSeconds: anyNamed('durationSeconds'),
              maxDepth: anyNamed('maxDepth'),
              avgDepth: anyNamed('avgDepth'),
              isPrimary: anyNamed('isPrimary'),
              diverId: anyNamed('diverId'),
              tanks: captureAnyNamed('tanks'),
              decoAlgorithm: anyNamed('decoAlgorithm'),
              diveMode: anyNamed('diveMode'),
              gfLow: anyNamed('gfLow'),
              gfHigh: anyNamed('gfHigh'),
              decoConservatism: anyNamed('decoConservatism'),
              events: anyNamed('events'),
              gasSwitches: captureAnyNamed('gasSwitches'),
              diveNumber: anyNamed('diveNumber'),
              forceNew: anyNamed('forceNew'),
              rawData: anyNamed('rawData'),
              rawFingerprint: anyNamed('rawFingerprint'),
              descriptorVendor: anyNamed('descriptorVendor'),
              descriptorProduct: anyNamed('descriptorProduct'),
              descriptorModel: anyNamed('descriptorModel'),
              libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
            ),
          ).captured;
          final tanks = captured[0] as List<TankData>;
          final switches = captured[1] as List<GasSwitchData>;
          expect(tanks.map((t) => t.index), [0]);
          expect(tanks.single.role, 'bailout');
          expect(tanks.single.o2Percent, 18.0);
          expect(tanks.single.hePercent, 45.0);
          expect(switches.map((s) => s.toTankIndex), [0]);
        },
      );
    });

    test(
      'fills the cylinder size from the preset when one is supplied',
      () async {
        service = DiveImportService(
          repository: mockComputerRepo,
          diveRepository: mockDiveRepo,
          defaultTankPresetForImports: (_) async => al80,
        );

        await service.importDives(
          dives: [diveWithPressureOnlyTank()],
          computer: computer,
        );

        final tanks = importedTanks();
        expect(tanks.single.volumeLiters, al80.volumeLiters);
        expect(tanks.single.presetName, 'al80');
        // The transmitter's pressures are untouched.
        expect(tanks.single.startPressure, 200.0);
        expect(tanks.single.endPressure, 60.0);
      },
    );

    test('leaves the tank alone when the loader yields no preset', () async {
      // The toggle is off, or the configured preset no longer exists.
      service = DiveImportService(
        repository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        defaultTankPresetForImports: (_) async => null,
      );

      await service.importDives(
        dives: [diveWithPressureOnlyTank()],
        computer: computer,
      );

      expect(importedTanks().single.volumeLiters, isNull);
    });

    test('leaves the tank alone without a loader', () async {
      await service.importDives(
        dives: [diveWithPressureOnlyTank()],
        computer: computer,
      );

      expect(importedTanks().single.volumeLiters, isNull);
    });

    test('applies to the explicit import-as-new path too', () async {
      service = DiveImportService(
        repository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        defaultTankPresetForImports: (_) async => al80,
      );

      await service.importSingleDiveAsNew(
        diveWithPressureOnlyTank(),
        computerId: computer.id,
      );

      expect(importedTanks().single.volumeLiters, al80.volumeLiters);
    });

    test('resolves the preset once per batch', () async {
      var loads = 0;
      service = DiveImportService(
        repository: mockComputerRepo,
        diveRepository: mockDiveRepo,
        defaultTankPresetForImports: (_) async {
          loads++;
          return al80;
        },
      );

      await service.importDives(
        dives: [
          diveWithPressureOnlyTank(),
          DownloadedDive(
            fingerprint: 'fp-second',
            startTime: DateTime(2026, 2, 2, 9, 0),
            durationSeconds: 2700,
            maxDepth: 18.0,
            profile: const [],
            tanks: const [DownloadedTank(index: 0, o2Percent: 21.0)],
            events: const [],
          ),
        ],
        computer: computer,
      );

      expect(loads, 1);
    });
  });
  group('water temperature (PR #342)', () {
    setUp(() {
      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 1);
    });

    test(
      'forwards the dive minimum so header-only computers keep it',
      () async {
        // The Cressi Leonardo reports its water temperature in the dive header
        // and never in the sample stream, so a value the repository cannot
        // derive from the profile has to be handed to it.
        await service.importDives(
          dives: [
            DownloadedDive(
              fingerprint: 'fp-leonardo',
              startTime: DateTime(2026, 3, 3, 9, 0),
              durationSeconds: 2400,
              maxDepth: 18.0,
              minTemperature: 18.0,
              profile: const [],
              tanks: const [],
              events: const [],
            ),
          ],
          computer: computer,
        );

        final captured = verify(
          mockComputerRepo.importProfile(
            computerId: anyNamed('computerId'),
            profileStartTime: anyNamed('profileStartTime'),
            points: anyNamed('points'),
            durationSeconds: anyNamed('durationSeconds'),
            maxDepth: anyNamed('maxDepth'),
            avgDepth: anyNamed('avgDepth'),
            isPrimary: anyNamed('isPrimary'),
            diverId: anyNamed('diverId'),
            tanks: anyNamed('tanks'),
            decoAlgorithm: anyNamed('decoAlgorithm'),
            gfLow: anyNamed('gfLow'),
            gfHigh: anyNamed('gfHigh'),
            decoConservatism: anyNamed('decoConservatism'),
            events: anyNamed('events'),
            gasSwitches: anyNamed('gasSwitches'),
            diveNumber: anyNamed('diveNumber'),
            forceNew: anyNamed('forceNew'),
            rawData: anyNamed('rawData'),
            rawFingerprint: anyNamed('rawFingerprint'),
            descriptorVendor: anyNamed('descriptorVendor'),
            descriptorProduct: anyNamed('descriptorProduct'),
            descriptorModel: anyNamed('descriptorModel'),
            libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
            minTemperature: captureAnyNamed('minTemperature'),
          ),
        ).captured;

        expect(captured.single, 18.0);
      },
    );
  });

  group('reported dive summary (issue #1798)', () {
    setUp(() {
      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 1);
      // The shared stub pins the summary arguments to null, so a call that
      // carries them needs its own.
      when(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          bottomTimeSeconds: anyNamed('bottomTimeSeconds'),
          surfaceIntervalSeconds: anyNamed('surfaceIntervalSeconds'),
          waterType: anyNamed('waterType'),
          cnsStart: anyNamed('cnsStart'),
          cnsEnd: anyNamed('cnsEnd'),
          otu: anyNamed('otu'),
        ),
      ).thenAnswer((_) async => 'dive-id');
    });

    test('forwards the source summary fields to importProfile', () async {
      // Garmin Connect imports go through importSingleDiveAsNew. The FIT
      // summary it carries must reach the repository, or the dive falls back
      // to a profile-derived bottom time and loses the rest.
      await service.importSingleDiveAsNew(
        DownloadedDive(
          fingerprint: 'fp-garmin',
          startTime: DateTime(2026, 3, 3, 9, 0),
          durationSeconds: 3700,
          maxDepth: 20.0,
          profile: const [],
          bottomTimeSeconds: 3600,
          surfaceIntervalSeconds: 5400,
          waterType: WaterType.salt,
          cnsStart: 2.0,
          cnsEnd: 14.0,
          otu: 38.0,
        ),
        computerId: computer.id,
      );

      final captured = verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          bottomTimeSeconds: captureAnyNamed('bottomTimeSeconds'),
          surfaceIntervalSeconds: captureAnyNamed('surfaceIntervalSeconds'),
          waterType: captureAnyNamed('waterType'),
          cnsStart: captureAnyNamed('cnsStart'),
          cnsEnd: captureAnyNamed('cnsEnd'),
          otu: captureAnyNamed('otu'),
        ),
      ).captured;

      expect(captured, [3600, 5400, WaterType.salt, 2.0, 14.0, 38.0]);
    });
  });

  group('surface pressure from download (issue #4208)', () {
    final dive = DownloadedDive(
      fingerprint: 'fp-teric',
      startTime: DateTime(2026, 3, 3, 9, 0),
      durationSeconds: 2400,
      maxDepth: 18.0,
      surfacePressure: 0.996,
      profile: const [],
    );

    // Every route into importProfile: the replace-source re-import adds
    // missing tanks and the planned-dive fill names its target.
    Future<String> importProfileCall({double? surfacePressure}) =>
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          computerTissue: anyNamed('computerTissue'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
          surfacePressure: surfacePressure,
          targetDiveId: anyNamed('targetDiveId'),
          addMissingTanks: anyNamed('addMissingTanks'),
        );

    double? capturedSurfacePressure() =>
        verify(
              importProfileCall(
                surfacePressure: captureAnyNamed('surfacePressure'),
              ),
            ).captured.single
            as double?;

    setUp(() {
      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 1);
      when(
        importProfileCall(surfacePressure: anyNamed('surfacePressure')),
      ).thenAnswer((_) async => 'dive-id');
    });

    test('forwards the measured surface pressure to importProfile', () async {
      await service.importDives(dives: [dive], computer: computer);

      expect(capturedSurfacePressure(), 0.996);
    });

    test('a replace-source re-import forwards it too', () async {
      when(
        mockComputerRepo.clearSourceAndProfiles(
          diveId: anyNamed('diveId'),
          computerId: anyNamed('computerId'),
        ),
      ).thenAnswer((_) async => true);
      final conflict = ImportConflict(
        downloaded: dive,
        existingDiveId: 'dive-id',
        duplicateResult: const DuplicateResult(
          matchingDiveId: 'dive-id',
          confidence: DuplicateConfidence.exact,
          score: 0.95,
        ),
      );

      await service.resolveConflict(
        conflict,
        ConflictResolution.replaceSource,
        computer.id,
      );

      expect(capturedSurfacePressure(), 0.996);
    });

    test('attaching to a planned dive forwards it too', () async {
      await service.attachToPlannedDive(
        dive,
        'dive-id',
        computer.id,
        settled: (
          gfLow: null,
          gfHigh: null,
          decoAlgorithm: null,
          decoConservatism: null,
          computerTissue: null,
        ),
      );

      expect(capturedSurfacePressure(), 0.996);
    });
  });

  group('diluent gas from download (issue #1879)', () {
    setUp(() {
      when(
        mockDiveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => 1);
    });

    Future<List<Object?>> importedDiluent(DownloadedDive dive) async {
      await service.importDives(dives: [dive], computer: computer);

      return verify(
        mockComputerRepo.importProfile(
          computerId: anyNamed('computerId'),
          profileStartTime: anyNamed('profileStartTime'),
          points: anyNamed('points'),
          durationSeconds: anyNamed('durationSeconds'),
          maxDepth: anyNamed('maxDepth'),
          avgDepth: anyNamed('avgDepth'),
          isPrimary: anyNamed('isPrimary'),
          diverId: anyNamed('diverId'),
          tanks: anyNamed('tanks'),
          decoAlgorithm: anyNamed('decoAlgorithm'),
          gfLow: anyNamed('gfLow'),
          gfHigh: anyNamed('gfHigh'),
          decoConservatism: anyNamed('decoConservatism'),
          diveMode: anyNamed('diveMode'),
          diluentO2: captureAnyNamed('diluentO2'),
          diluentHe: captureAnyNamed('diluentHe'),
          events: anyNamed('events'),
          gasSwitches: anyNamed('gasSwitches'),
          diveNumber: anyNamed('diveNumber'),
          forceNew: anyNamed('forceNew'),
          rawData: anyNamed('rawData'),
          rawFingerprint: anyNamed('rawFingerprint'),
          descriptorVendor: anyNamed('descriptorVendor'),
          descriptorProduct: anyNamed('descriptorProduct'),
          descriptorModel: anyNamed('descriptorModel'),
          libdivecomputerVersion: anyNamed('libdivecomputerVersion'),
        ),
      ).captured;
    }

    test(
      'forwards the diluent gas already resolved onto the downloaded dive',
      () async {
        // The mix itself is resolved upstream by resolveDiluentGas from the
        // Diluent-tagged cylinder (parsed_tank_resolver_test.dart); this only
        // checks that DiveImportService passes it through to the repository.
        final captured = await importedDiluent(
          DownloadedDive(
            fingerprint: 'fp-ccr',
            startTime: DateTime(2026, 4, 1, 9, 0),
            durationSeconds: 3600,
            maxDepth: 40.0,
            diveMode: DiveMode.ccr,
            profile: const [],
            tanks: const [
              DownloadedTank(index: 0, o2Percent: 100.0, role: 'oxygenSupply'),
              DownloadedTank(
                index: 1,
                o2Percent: 18.0,
                hePercent: 45.0,
                role: 'diluent',
              ),
            ],
            events: const [],
            diluentO2: 18.0,
            diluentHe: 45.0,
          ),
        );

        expect(captured, [18.0, 45.0]);
      },
    );

    test('passes no diluent for an OC download that resolved none', () async {
      final captured = await importedDiluent(
        DownloadedDive(
          fingerprint: 'fp-oc',
          startTime: DateTime(2026, 4, 1, 9, 0),
          durationSeconds: 2700,
          maxDepth: 18.0,
          profile: const [],
          tanks: const [DownloadedTank(index: 0, o2Percent: 21.0)],
          events: const [],
        ),
      );

      expect(captured, [null, null]);
    });
  });
}
