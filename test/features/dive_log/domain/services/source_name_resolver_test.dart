import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/services/source_name_resolver.dart';

DiveDataSource _source({
  String id = 'src-1',
  String? computerName,
  String? computerModel,
  String? computerSerial,
  String? computerId,
  String? sourceFormat,
  String? sourceFileName,
  bool isPrimary = true,
}) {
  return DiveDataSource(
    id: id,
    diveId: 'dive-1',
    computerId: computerId,
    isPrimary: isPrimary,
    computerName: computerName,
    computerModel: computerModel,
    computerSerial: computerSerial,
    sourceFormat: sourceFormat,
    sourceFileName: sourceFileName,
    importedAt: DateTime(2026, 1, 1),
    createdAt: DateTime(2026, 1, 1),
  );
}

const labels = SourceNameLabels(
  unknownComputer: 'Unknown Computer',
  manualEntry: 'Manual Entry',
  importedFile: 'Imported File',
  editedSuffix: ' (edited)',
);

void main() {
  test('prefers friendly name over model and serial', () {
    final source = _source(
      computerName: 'Kiyans Teric',
      computerModel: 'Teric',
      computerSerial: '1234',
      computerId: 'dc-1',
    );
    expect(resolveSourceName(source, labels), 'Kiyans Teric');
  });

  test('falls back name -> model -> serial', () {
    expect(
      resolveSourceName(
        _source(
          computerModel: 'Teric',
          computerSerial: '1234',
          computerId: 'dc-1',
        ),
        labels,
      ),
      'Teric',
    );
    expect(
      resolveSourceName(
        _source(computerSerial: '1234', computerId: 'dc-1'),
        labels,
      ),
      '1234',
    );
  });

  test('computer-less manual source resolves to Manual Entry', () {
    expect(
      resolveSourceName(_source(sourceFormat: 'manual'), labels),
      'Manual Entry',
    );
  });

  test('computer-less file import resolves to Imported File', () {
    expect(
      resolveSourceName(_source(sourceFileName: 'log.uddf'), labels),
      'Imported File',
    );
  });

  test('download with no identifying data resolves to Unknown Computer', () {
    expect(
      resolveSourceName(_source(computerId: 'dc-1'), labels),
      'Unknown Computer',
    );
  });

  test('edited variant appends suffix', () {
    final source = _source(computerName: 'Kiyans Teric', computerId: 'dc-1');
    expect(
      resolveSourceName(source, labels, edited: true),
      'Kiyans Teric (edited)',
    );
  });

  group('tankSourceName', () {
    final teric = _source(computerName: 'Teric', computerId: 'dc-1');
    final perdix = _source(
      computerName: 'Perdix',
      computerId: 'dc-2',
      isPrimary: false,
    );

    test('names the computer a tank was attributed to', () {
      expect(
        tankSourceName(
          sourceId: null,
          computerId: 'dc-2',
          sources: [teric, perdix],
          labels: labels,
        ),
        'Perdix',
      );
    });

    test('a tank with no computer belongs to the primary source', () {
      expect(
        tankSourceName(
          sourceId: null,
          computerId: null,
          sources: [perdix, teric],
          labels: labels,
        ),
        'Teric',
      );
    });

    test('a single-source dive has nothing to tell apart', () {
      expect(
        tankSourceName(
          sourceId: null,
          computerId: 'dc-1',
          sources: [teric],
          labels: labels,
        ),
        isNull,
      );
    });

    test('a computer none of the sources carries is not named', () {
      expect(
        tankSourceName(
          sourceId: null,
          computerId: 'dc-9',
          sources: [teric, perdix],
          labels: labels,
        ),
        isNull,
      );
    });
  });

  group('tankSourceName for sources that name no computer (#2716)', () {
    final fileA = _source(id: 'src-a', sourceFileName: 'a.csv');
    final fileB = _source(
      id: 'src-b',
      sourceFileName: 'b.csv',
      isPrimary: false,
    );

    test('names the tank\'s own source by its file', () {
      // Both would read "Imported File"; the file tells them apart.
      expect(
        tankSourceName(
          sourceId: 'src-b',
          computerId: null,
          sources: [fileA, fileB],
          labels: labels,
        ),
        'b.csv',
      );
    });

    test('a tank with no source is the primary source\'s', () {
      expect(
        tankSourceName(
          sourceId: null,
          computerId: null,
          sources: [fileA, fileB],
          labels: labels,
        ),
        'a.csv',
      );
    });

    test('a computer still wins over the source', () {
      final teric = _source(
        id: 'src-t',
        computerName: 'Teric',
        computerId: 'dc-1',
      );
      expect(
        tankSourceName(
          sourceId: 'src-b',
          computerId: 'dc-1',
          sources: [teric, fileB],
          labels: labels,
        ),
        'Teric',
      );
    });

    test('a source none of the sources is, is not named', () {
      expect(
        tankSourceName(
          sourceId: 'src-gone',
          computerId: null,
          sources: [fileA, fileB],
          labels: labels,
        ),
        isNull,
      );
    });
  });

  group('tankRecorderNames (#5804)', () {
    final perdix = _source(
      id: 'src-perdix',
      computerId: 'perdix',
      computerName: 'Perdix 2 Black',
      isPrimary: false,
    );
    final petrel = _source(
      id: 'src-petrel',
      computerId: 'petrel',
      computerName: 'Petrel 2 (JJ)',
      isPrimary: false,
    );

    List<String> names(
      List<DiveDataSource> sources, {
      String? computerId,
      List<String>? sharedComputerIds,
    }) => tankRecorderNames(
      computerId: computerId,
      sharedComputerIds: sharedComputerIds,
      sources: sources,
      labels: labels,
    );

    test('names the owner and every computer that shares the cylinder', () {
      expect(
        names(
          [perdix.copyWith(isPrimary: true), petrel],
          computerId: 'perdix',
          sharedComputerIds: const ['petrel'],
        ),
        ['Perdix 2 Black', 'Petrel 2 (JJ)'],
      );
    });

    test('puts the primary computer first, whichever owns the cylinder', () {
      // The Perdix was imported first and owns the cylinder; the Petrel is
      // the primary computer.
      expect(
        names(
          [perdix, petrel.copyWith(isPrimary: true)],
          computerId: 'perdix',
          sharedComputerIds: const ['petrel'],
        ),
        ['Petrel 2 (JJ)', 'Perdix 2 Black'],
      );
    });

    test('import order alone does not change the names or their order', () {
      final ownedByPerdix = names(
        [perdix, petrel.copyWith(isPrimary: true)],
        computerId: 'perdix',
        sharedComputerIds: const ['petrel'],
      );
      final ownedByPetrel = names(
        [petrel.copyWith(isPrimary: true), perdix],
        computerId: 'petrel',
        sharedComputerIds: const ['perdix'],
      );
      expect(ownedByPetrel, ownedByPerdix);
    });

    test('a cylinder only its owner recorded has one name', () {
      expect(
        names(
          [perdix.copyWith(isPrimary: true), petrel],
          computerId: 'petrel',
          sharedComputerIds: const [],
        ),
        ['Petrel 2 (JJ)'],
      );
    });

    test('a computer listed twice is named once', () {
      expect(
        names(
          [perdix.copyWith(isPrimary: true), petrel],
          computerId: 'perdix',
          sharedComputerIds: const ['perdix', 'petrel', 'petrel'],
        ),
        ['Perdix 2 Black', 'Petrel 2 (JJ)'],
      );
    });

    test('a sharer that is not one of the sources is left out', () {
      expect(
        names(
          [perdix.copyWith(isPrimary: true), petrel],
          computerId: 'perdix',
          sharedComputerIds: const ['gone'],
        ),
        ['Perdix 2 Black'],
      );
    });

    test(
      'a sharer is still named when the owner is not one of the sources',
      () {
        expect(
          names(
            [perdix.copyWith(isPrimary: true), petrel],
            computerId: 'gone',
            sharedComputerIds: const ['petrel'],
          ),
          ['Petrel 2 (JJ)'],
        );
      },
    );

    test('nothing on a dive with fewer than two sources', () {
      expect(
        names(
          [perdix.copyWith(isPrimary: true)],
          computerId: 'perdix',
          sharedComputerIds: const ['petrel'],
        ),
        isEmpty,
      );
    });

    test('a cylinder stored under no computer is not named by its sharers', () {
      // A null owner is the whole dive's cylinder, so naming only the
      // sharers would say they alone recorded it.
      expect(
        names(
          [perdix.copyWith(isPrimary: true), petrel],
          sharedComputerIds: const ['petrel'],
        ),
        isEmpty,
      );
    });

    test('two computers of one name are told apart by serial', () {
      final a = _source(
        id: 'src-a',
        computerId: 'a',
        computerModel: 'Perdix 2',
        computerSerial: '1111',
      );
      final b = _source(
        id: 'src-b',
        computerId: 'b',
        computerModel: 'Perdix 2',
        computerSerial: '2222',
        isPrimary: false,
      );
      expect(names([a, b], computerId: 'a', sharedComputerIds: const ['b']), [
        '1111',
        '2222',
      ]);
    });

    test('two computers of one name and no serial are told apart by file', () {
      final a = _source(
        id: 'src-a',
        computerId: 'a',
        computerModel: 'Perdix 2',
        sourceFileName: 'perdix-a.xml',
      );
      final b = _source(
        id: 'src-b',
        computerId: 'b',
        computerModel: 'Perdix 2',
        sourceFileName: 'perdix-b.xml',
        isPrimary: false,
      );
      expect(names([a, b], computerId: 'a', sharedComputerIds: const ['b']), [
        'perdix-a.xml',
        'perdix-b.xml',
      ]);
    });

    test('nothing for a cylinder no computer is named on', () {
      expect(names([perdix.copyWith(isPrimary: true), petrel]), isEmpty);
    });
  });
}
