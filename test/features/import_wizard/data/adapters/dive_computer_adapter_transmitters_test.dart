import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_gear_linker.dart';

import '../../../../helpers/test_database.dart';
import 'dive_computer_adapter_test.mocks.dart';

class _RecordingRegistrar extends TransmitterAutoRegistrar {
  _RecordingRegistrar() : super(nameFor: (s) => 'Transmitter $s');
  final calls = <(List<String>, String?)>[];

  @override
  Future<Set<String>> registerNewSerials(
    Iterable<String> serials, {
    required String? diverId,
  }) async {
    calls.add((serials.toList(), diverId));
    return serials.toSet();
  }
}

class _RecordingLinker extends TransmitterGearLinker {
  final calls = <(Set<String>, String?)>[];

  @override
  Future<void> linkSerials(
    Iterable<String> serials, {
    required String? diverId,
  }) async {
    calls.add((serials.toSet(), diverId));
  }
}

class _Registry extends TransmitterRepository {
  _Registry(this.needingSetup);
  final Set<String> needingSetup;
  final applied = <List<String>>[];

  /// Called as the setup pass starts, so a test can see what ran before it.
  void Function()? onApply;

  @override
  Future<Set<String>> serialsNeedingSetup(String? diverId) async =>
      needingSetup;

  @override
  Future<ApplyToExistingResult> applyToDives(Iterable<String> diveIds) async {
    onApply?.call();
    applied.add(diveIds.toList());
    return (tanksUpdated: 0, divesUpdated: 0, mixesKept: 0);
  }
}

/// A download creates the Transmitter item for each new serial, puts every
/// transmitter on its dives, and nudges about each one not set up (#3676).
void main() {
  const diverId = 'diver-1';
  late MockDiveImportService importService;
  late MockDiveComputerRepository computerRepo;
  late MockDiveRepository diveRepo;
  late _RecordingRegistrar registrar;
  late _RecordingLinker linker;
  late DiveComputerAdapter adapter;
  late _Registry registry;

  final computer = DiveComputer(
    id: 'comp-1',
    diverId: diverId,
    name: 'Teric',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  DownloadedDive dive(String fp, String serial, int day) => DownloadedDive(
    startTime: DateTime(2026, 3, day, 10),
    durationSeconds: 3000,
    maxDepth: 20,
    fingerprint: fp,
    profile: const [],
    tanks: [DownloadedTank(index: 0, o2Percent: 21, transmitterSerial: serial)],
  );

  setUp(() {
    importService = MockDiveImportService();
    computerRepo = MockDiveComputerRepository();
    diveRepo = MockDiveRepository();
    registrar = _RecordingRegistrar();
    linker = _RecordingLinker();
    adapter = DiveComputerAdapter(
      importService: importService,
      computerRepository: computerRepo,
      diveRepository: diveRepo,
      consolidationService: MockDiveConsolidationService(),
      diverId: diverId,
      knownComputer: computer,
      transmitterRegistrar: registrar,
      transmitterGearLinker: linker,
      transmitterRepository: registry = _Registry({'777'}),
    );
    when(
      diveRepo.getSourceKeysByDiveId(diverId: anyNamed('diverId')),
    ).thenAnswer((_) async => {});
  });

  test('a download with a new serial creates its item, links it and raises '
      'the notice', () async {
    final dives = [
      dive('a', '999', 1),
      dive('b', '777', 2),
      dive('c', '555', 3),
    ];
    adapter.setDownloadedDives(dives);
    final bundle = await adapter.buildBundle();
    when(importService.unmatchedTransmitterSerials).thenReturn(['999']);
    for (final (i, d) in dives.indexed) {
      when(
        importService.importSingleDiveAsNew(
          d,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-$i');
    }

    final result = await adapter.performImport(bundle, {
      ImportEntityType.dives: {0, 1, 2},
    }, const {});

    // Every serial the download wrote, planned-dive fills included; the
    // registrar skips the ones it already knows (review).
    expect(registrar.calls.single.$1.toSet(), {'999', '777', '555'});
    expect(registrar.calls.single.$2, diverId);
    expect(linker.calls.single.$1, {'999', '777', '555'});
    expect(linker.calls.single.$2, diverId);
    final byKind = {for (final n in result.notices) n.kind: n.count};
    // 999 is new and 777 has no cylinder; 555 is set up.
    expect(byKind[ImportNoticeKind.unknownTransmitter], 2);
  });

  test('a download of set-up serials raises no notice', () async {
    final dives = [dive('a', '555', 1)];
    adapter.setDownloadedDives(dives);
    final bundle = await adapter.buildBundle();
    when(importService.unmatchedTransmitterSerials).thenReturn(const []);
    when(
      importService.importSingleDiveAsNew(
        dives.single,
        computerId: computer.id,
        diverId: diverId,
      ),
    ).thenAnswer((_) async => 'new-0');

    final result = await adapter.performImport(bundle, {
      ImportEntityType.dives: {0},
    }, const {});

    expect(
      result.notices.where(
        (n) => n.kind == ImportNoticeKind.unknownTransmitter,
      ),
      isEmpty,
    );
    expect(registrar.calls.single.$1, ['555']);
  });

  // Issue #5323: nothing is guessed for a dive whose transmitters fit no
  // cylinder configuration, or several, so the summary asks the diver.
  test('a dive no configuration fits raises its own notice', () async {
    final dives = [dive('a', '555', 1), dive('b', '555', 2)];
    adapter.setDownloadedDives(dives);
    final bundle = await adapter.buildBundle();
    when(importService.unmatchedTransmitterSerials).thenReturn(const []);
    for (final (i, d) in dives.indexed) {
      when(
        importService.importSingleDiveAsNew(
          d,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-$i');
    }
    when(importService.countFittingNoConfiguration(any)).thenReturn(1);

    final result = await adapter.performImport(bundle, {
      ImportEntityType.dives: {0, 1},
    }, const {});

    final byKind = {for (final n in result.notices) n.kind: n.count};
    expect(byKind[ImportNoticeKind.noConfigurationFits], 1);
  });

  // Issue #5323: a serial seen for the first time gets its key only in the
  // registration after the import, attached to the Transmitter item the
  // diver made with that serial, which may sit on a configuration. So the
  // download's dives take the transmitter setup once registration is done.
  test('the download\'s dives take the transmitter setup after '
      'registration', () async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final dives = [dive('a', '999', 1), dive('b', '555', 2)];
    adapter.setDownloadedDives(dives);
    final bundle = await adapter.buildBundle();
    when(importService.unmatchedTransmitterSerials).thenReturn(['999']);
    for (final (i, d) in dives.indexed) {
      when(
        importService.importSingleDiveAsNew(
          d,
          computerId: computer.id,
          diverId: diverId,
        ),
      ).thenAnswer((_) async => 'new-$i');
    }

    // Registration and gear linking must be done when the setup runs: that
    // is when a first-seen serial's key exists.
    var registeredBeforeSetup = false;
    registry.onApply = () => registeredBeforeSetup =
        registrar.calls.isNotEmpty && linker.calls.isNotEmpty;
    await adapter.performImport(bundle, {
      ImportEntityType.dives: {0, 1},
    }, const {});

    expect(registeredBeforeSetup, isTrue);
    expect(registry.applied.single, unorderedEquals(['new-0', 'new-1']));
  });

  // And the existing dives a download updates in place (a source replaced,
  // a reading consolidated): their setup step ran before registration too.
  test('an updated existing dive takes the transmitter setup after '
      'registration', () async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final downloaded = dive('a', '999', 1);
    adapter.setDownloadedDives([downloaded]);
    when(importService.unmatchedTransmitterSerials).thenReturn(['999']);
    const bundle = ImportBundle(
      source: ImportSourceInfo(
        type: ImportSourceType.diveComputer,
        displayName: 'Teric',
      ),
      groups: {
        ImportEntityType.dives: EntityGroup(
          items: [EntityItem(title: 'Mar 1, 2026', subtitle: '20 m')],
          duplicateIndices: {0},
          matchResults: {
            0: DiveMatchResult(
              diveId: 'existing-1',
              score: 0.95,
              timeDifferenceMs: 0,
            ),
          },
        ),
      },
    );

    await adapter.performImport(
      bundle,
      {
        ImportEntityType.dives: {0},
      },
      {
        ImportEntityType.dives: {0: DuplicateAction.replaceSource},
      },
    );

    expect(registry.applied.single, contains('existing-1'));
  });
}
