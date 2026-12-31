// How a backup names the sources and computers of a dive's removed-cylinder
// record (issue #5520), and how a restore resolves them.
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_removed_cylinders.dart';
import 'package:submersion/features/dive_import/data/services/restored_removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:xml/xml.dart';

void main() {
  final stamp = DateTime.utc(2026, 3, 1, 12);

  DiveSourceExport source(String id, int ordinal, String computerId) =>
      DiveSourceExport(
        id: id,
        diveId: 'dive-a',
        ordinal: ordinal,
        isPrimary: ordinal == 0,
        importedAt: stamp,
        createdAt: stamp,
        computerId: computerId,
      );

  final sources = [source('src-a', 0, 'comp-a'), source('src-b', 1, 'comp-b')];

  /// What [stored] writes for [sources], read back as the restore parses it.
  Map<String, dynamic>? roundTrip(String? stored) {
    final builder = XmlBuilder();
    builder.element(
      'informationafterdive',
      nest: () => UddfRemovedCylinders.write(builder, stored, sources),
    );
    return UddfRemovedCylinders.read(builder.buildDocument().rootElement);
  }

  test('names each source and computer by its ordinal', () {
    final written = roundTrip(
      const RemovedCylinders(
        reconciled: {'src-b', 'src-a'},
        removed: [
          RemovedCylinder(
            tankOrder: 1,
            sourceTankIndex: 1,
            computerId: 'comp-b',
          ),
          RemovedCylinder(tankOrder: 2, o2Percent: 50),
        ],
      ).encode(),
    );

    expect(written!['reconciled'], [0, 1]);
    final removed = written['removed'] as List;
    expect(removed[0]['computer'], 1);
    expect(removed[1].containsKey('computer'), isFalse);
  });

  test('leaves out a source and a computer no source names', () {
    final written = roundTrip(
      const RemovedCylinders(
        reconciled: {'src-gone', ''},
        removed: [
          RemovedCylinder(tankOrder: 1, computerId: 'comp-gone'),
          RemovedCylinder(tankOrder: 2, computerId: 'comp-a'),
        ],
      ).encode(),
    );

    expect(written!['reconciled'], isEmpty);
    expect((written['removed'] as List).single['order'], 2);
  });

  test('writes nothing for no record, or none left', () {
    expect(roundTrip(null), isNull);
    expect(roundTrip(const RemovedCylinders().encode()), isNull);
    expect(
      roundTrip(
        const RemovedCylinders(
          removed: [RemovedCylinder(tankOrder: 1, computerId: 'comp-gone')],
        ).encode(),
      ),
      isNull,
    );
  });

  test('a restore resolves the ordinals to the restored rows', () {
    final record = restoredRemovedCylinders(
      {
        'reconciled': [0, 1, 7],
        'removed': [
          {'order': 1, 'index': 1, 'computer': 1, 'o2': 32},
          {'order': 2, 'o2': 50},
          {'order': 3, 'computer': 7},
        ],
      },
      sourceIdByOrdinal: const {0: 'new-a', 1: 'new-b'},
      computerIdByOrdinal: const {0: 'new-comp-a', 1: 'new-comp-b'},
    )!;

    expect(record.reconciled, {'new-a', 'new-b'});
    expect(
      [for (final c in record.removed) (c.tankOrder, c.computerId)],
      [(1, 'new-comp-b'), (2, null)],
    );
    expect(record.removed.first.o2Percent, 32);
  });

  test('a restore with nothing it can resolve records nothing', () {
    expect(
      restoredRemovedCylinders(
        {
          'reconciled': [3],
          'removed': [
            {'order': 1, 'computer': 3},
          ],
        },
        sourceIdByOrdinal: const {},
        computerIdByOrdinal: const {},
      ),
      isNull,
    );
    expect(
      restoredRemovedCylinders(
        'not a record',
        sourceIdByOrdinal: const {},
        computerIdByOrdinal: const {},
      ),
      isNull,
    );
  });
}
