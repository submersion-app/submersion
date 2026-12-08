import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

import 'dive_import_service_test.mocks.dart';

/// Issue #5484: a computer with no sidemount mode logs a sidemount pair as
/// Air on Transmitter 1 and a stand-in such as EAN22 on Transmitter 2. With
/// the computer's setting on, every download path writes the pair as Air
/// Sidemount Left and Air Sidemount Right.
void main() {
  late MockDiveComputerRepository repo;
  late MockDiveRepository diveRepo;
  final storedFixes = <(String, String, ({int realSlot, int leftSlot}))>[];

  DiveComputer computerWith({bool standIn = true}) => DiveComputer(
    id: 'g2hud',
    name: 'Galileo G2 HUD',
    sidemountStandIn: standIn,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  void stubComputer({bool standIn = true}) => when(
    repo.getComputerById('g2hud'),
  ).thenAnswer((_) async => computerWith(standIn: standIn));

  setUp(() {
    storedFixes.clear();
    repo = MockDiveComputerRepository();
    diveRepo = MockDiveRepository();
    when(
      diveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
    ).thenAnswer((_) async => {});
    when(
      diveRepo.getDiveNumberForDate(any, diverId: anyNamed('diverId')),
    ).thenAnswer((_) async => 1);
    when(
      repo.findMatchingDiveWithScore(
        profileStartTime: anyNamed('profileStartTime'),
        toleranceMinutes: anyNamed('toleranceMinutes'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer((_) async => null);
    when(
      repo.findComputerDivesContainingTime(
        computerId: anyNamed('computerId'),
        time: anyNamed('time'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer((_) async => []);
    when(
      repo.clearSourceAndProfiles(
        diveId: anyNamed('diveId'),
        computerId: anyNamed('computerId'),
      ),
    ).thenAnswer((_) async => true);
    when(
      repo.importProfile(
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
        diveMode: anyNamed('diveMode'),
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
    ).thenAnswer(
      (inv) async => inv.namedArguments[#targetDiveId] as String? ?? 'dive-id',
    );
  });

  List<TankData> writtenTanks() =>
      verify(
            repo.importProfile(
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
          ).captured.single
          as List<TankData>;

  /// The reporter's dive: Air on Transmitter 1, the EAN22 stand-in on
  /// Transmitter 2, both with pressures, sizes not reported.
  DownloadedDive hudDive({double? t2Start = 200, double? t2End = 100}) =>
      DownloadedDive(
        fingerprint: 'fp-hud',
        startTime: DateTime(2026, 11, 20, 9, 0),
        durationSeconds: 3720,
        maxDepth: 24.0,
        diveMode: DiveMode.oc,
        profile: const [],
        events: const [],
        tanks: [
          const DownloadedTank(
            index: 0,
            o2Percent: 21.0,
            startPressure: 200.0,
            endPressure: 95.0,
            role: 'backGas',
          ),
          DownloadedTank(
            index: 1,
            o2Percent: 22.0,
            startPressure: t2Start,
            endPressure: t2End,
            role: 'backGas',
          ),
        ],
      );

  DiveImportService service({TankPresetEntity? preset}) => DiveImportService(
    repository: repo,
    diveRepository: diveRepo,
    defaultTankPresetForImports: preset == null ? null : (_) async => preset,
    standInStoredFix: (computerId, diveId, setting) async {
      storedFixes.add((computerId, diveId, setting));
    },
  );

  void expectSidemountAir(List<TankData> tanks) {
    expect(tanks.map((t) => (t.index, t.o2Percent, t.role, t.roleSource)), [
      (0, 21.0, 'sidemountLeft', 'sidemountStandIn'),
      (1, 21.0, 'sidemountRight', 'sidemountStandIn'),
    ]);
  }

  test('setting on: a new dive is written as an Air sidemount pair', () async {
    stubComputer();
    await service().importDives(dives: [hudDive()], computer: computerWith());

    expectSidemountAir(writtenTanks());
  });

  test('setting off: a new dive keeps the computer\'s gases', () async {
    stubComputer(standIn: false);
    await service().importDives(
      dives: [hudDive()],
      computer: computerWith(standIn: false),
    );

    expect(writtenTanks().map((t) => (t.o2Percent, t.role)), [
      (21.0, 'backGas'),
      (22.0, 'backGas'),
    ]);
  });

  test('the setting is read at import time, not from the computer handed '
      'in', () async {
    stubComputer();
    await service().importDives(
      dives: [hudDive()],
      computer: computerWith(standIn: false),
    );

    expectSidemountAir(writtenTanks());
  });

  test('a second transmitter that never reported is left as parsed', () async {
    stubComputer();
    await service().importDives(
      dives: [hudDive(t2Start: null, t2End: null)],
      computer: computerWith(),
    );

    expect(writtenTanks().map((t) => (t.o2Percent, t.role)), [
      (21.0, 'backGas'),
      (22.0, 'backGas'),
    ]);
  });

  // Review M1: a computer that reports a transmitter only in the samples,
  // with no start or end pressure, still reported it.
  test('a second transmitter read only in the samples counts', () async {
    stubComputer();
    final dive = hudDive(t2Start: null, t2End: null);
    await service().importDives(
      dives: [
        DownloadedDive(
          fingerprint: dive.fingerprint,
          startTime: dive.startTime,
          durationSeconds: dive.durationSeconds,
          maxDepth: dive.maxDepth,
          diveMode: dive.diveMode,
          profile: const [
            ProfileSample(timeSeconds: 0, depth: 0, tankPressures: [200, 200]),
            ProfileSample(
              timeSeconds: 60,
              depth: 20,
              tankPressures: [195, 200],
            ),
          ],
          events: const [],
          tanks: dive.tanks,
        ),
      ],
      computer: computerWith(),
    );

    expect(writtenTanks().map((t) => (t.o2Percent, t.role)), [
      (21.0, 'sidemountLeft'),
      (21.0, 'sidemountRight'),
    ]);
  });

  // Review I1: a third gas configured on the computer but never read does
  // not stop the pair, whatever the unused-gas switch says.
  test('an unused third gas does not block the pair', () async {
    stubComputer();
    final dive = hudDive();
    await service().importDives(
      dives: [
        DownloadedDive(
          fingerprint: dive.fingerprint,
          startTime: dive.startTime,
          durationSeconds: dive.durationSeconds,
          maxDepth: dive.maxDepth,
          diveMode: dive.diveMode,
          profile: const [],
          events: const [],
          tanks: [
            ...dive.tanks,
            const DownloadedTank(index: 2, o2Percent: 50.0, role: 'deco'),
          ],
        ),
      ],
      computer: computerWith(),
    );

    expect(writtenTanks().map((t) => (t.o2Percent, t.role)), [
      (21.0, 'sidemountLeft'),
      (21.0, 'sidemountRight'),
      (50.0, 'deco'),
    ]);
  });

  test('the default cylinder still fills both sizes', () async {
    stubComputer();
    final al80 = TankPresetEntity.fromBuiltIn(TankPresets.al80);
    await service(
      preset: al80,
    ).importDives(dives: [hudDive()], computer: computerWith());

    final tanks = writtenTanks();
    expectSidemountAir(tanks);
    expect(tanks.map((t) => t.volumeLiters), [
      al80.volumeLiters,
      al80.volumeLiters,
    ]);
  });

  test('a computer that cannot be read imports as parsed', () async {
    when(repo.getComputerById('g2hud')).thenThrow(StateError('no db'));
    await service().importDives(dives: [hudDive()], computer: computerWith());

    expect(writtenTanks().map((t) => t.o2Percent), [21.0, 22.0]);
  });

  test('a download onto a dive already in the log is fixed too', () async {
    stubComputer();
    when(
      repo.findMatchingDiveWithScore(
        profileStartTime: anyNamed('profileStartTime'),
        toleranceMinutes: anyNamed('toleranceMinutes'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer(
      (_) async => const DiveMatchResult(
        diveId: 'existing-1',
        score: 0.95,
        timeDifferenceMs: 0,
      ),
    );
    await service().importDives(
      dives: [hudDive()],
      computer: computerWith(),
      mode: ImportMode.all,
      defaultResolution: ConflictResolution.replaceSource,
    );

    // A cylinder the download adds arrives fixed; the stored ones, which the
    // download keeps, are fixed once it has linked their switches.
    expectSidemountAir(writtenTanks());
    expect(storedFixes, [('g2hud', 'existing-1', (realSlot: 0, leftSlot: 0))]);
  });

  test('a stored fix that fails leaves the re-download done', () async {
    stubComputer();
    when(
      repo.findMatchingDiveWithScore(
        profileStartTime: anyNamed('profileStartTime'),
        toleranceMinutes: anyNamed('toleranceMinutes'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer(
      (_) async => const DiveMatchResult(
        diveId: 'existing-1',
        score: 0.95,
        timeDifferenceMs: 0,
      ),
    );
    final failing = DiveImportService(
      repository: repo,
      diveRepository: diveRepo,
      standInStoredFix: (_, _, _) async => throw StateError('locked'),
    );

    final result = await failing.importDives(
      dives: [hudDive()],
      computer: computerWith(),
      mode: ImportMode.all,
      defaultResolution: ConflictResolution.replaceSource,
    );

    expect(result.updated, 1);
  });

  test('a new dive needs no stored fix', () async {
    stubComputer();
    await service().importDives(dives: [hudDive()], computer: computerWith());

    expect(storedFixes, isEmpty);
  });

  test('setting off: a re-download fixes nothing stored', () async {
    stubComputer(standIn: false);
    when(
      repo.findMatchingDiveWithScore(
        profileStartTime: anyNamed('profileStartTime'),
        toleranceMinutes: anyNamed('toleranceMinutes'),
        durationSeconds: anyNamed('durationSeconds'),
        maxDepth: anyNamed('maxDepth'),
        diverId: anyNamed('diverId'),
      ),
    ).thenAnswer(
      (_) async => const DiveMatchResult(
        diveId: 'existing-1',
        score: 0.95,
        timeDifferenceMs: 0,
      ),
    );
    await service().importDives(
      dives: [hudDive()],
      computer: computerWith(standIn: false),
      mode: ImportMode.all,
      defaultResolution: ConflictResolution.replaceSource,
    );

    expect(storedFixes, isEmpty);
  });

  // Review C1: a planned dive's cylinders are merged from the plan by mix
  // and carry no transmitter slot, so the attach leaves the computer's
  // gases for a re-parse or the cylinders card to fix.
  test('a download attached to a planned dive keeps the computer\'s '
      'gases', () async {
    stubComputer();
    await service().attachToPlannedDive(
      hudDive(),
      'planned-1',
      'g2hud',
      settled: (
        gfLow: null,
        gfHigh: null,
        decoAlgorithm: null,
        decoConservatism: null,
        computerTissue: null,
      ),
    );

    expect(writtenTanks().map((t) => (t.o2Percent, t.role)), [
      (21.0, 'backGas'),
      (22.0, 'backGas'),
    ]);
  });
}
