import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../core/services/export/uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import '../../../../helpers/test_database.dart';

/// A backup taken after a fill left a filled dive's planned start beside the
/// computer's entry time (issue #5702). Restored as it was, the dive list
/// would show the guess again, and a peer's sync apply would rewrite the
/// start this device kept, so the import starts a logged dive at its entry
/// time where the two disagree on the same day, as the v443 repair does.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final planned = DateTime.utc(2026, 12, 13, 9, 1);
  final dived = DateTime.utc(2026, 12, 13, 8, 38);

  /// Each imported dive's stored start, in UTC milliseconds, by number.
  Future<Map<int, int>> importStarts(List<Map<String, dynamic>> dives) async {
    final diverId = await createTestDiver();
    final data = UddfImportResult(
      dives: [
        for (var i = 0; i < dives.length; i++)
          {'maxDepth': 20.0, 'diveNumber': i + 1, ...dives[i]},
      ],
    );
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    final rows = await db.select(db.dives).get();
    return {for (final row in rows) row.diveNumber!: row.diveDateTime};
  }

  test('a logged dive starts at its entry time on the same day', () async {
    final starts = await importStarts([
      {'dateTime': planned, 'entryTime': dived},
    ]);

    expect(starts[1], dived.millisecondsSinceEpoch);
    // The repair is no edit of the diver's to list or undo.
    final logged = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM change_log_fields f '
          'JOIN change_log_events e ON e.id = f.event_id '
          "WHERE e.action = 'U' AND f.column_name = 'dive_date_time'",
        )
        .getSingle();
    expect(logged.read<int>('n'), 0);
  });

  test('a start a day or more from the entry time is kept', () async {
    final otherDay = DateTime.utc(2026, 12, 12, 9, 1);
    final starts = await importStarts([
      {'dateTime': otherDay, 'entryTime': dived},
    ]);

    expect(starts[1], otherDay.millisecondsSinceEpoch);
  });

  // As the v443 repair leaves it, so a peer's sync apply agrees.
  test('a start a whole number of quarter hours from the entry time is kept, '
      'a time an older import read in the wrong zone', () async {
    final starts = await importStarts([
      {
        'dateTime': dived,
        'entryTime': dived.subtract(const Duration(hours: 2)),
      },
    ]);

    expect(starts[1], dived.millisecondsSinceEpoch);
  });

  test('a plan keeps its own start', () async {
    final starts = await importStarts([
      {'dateTime': planned, 'entryTime': dived, 'isPlanned': true},
    ]);

    expect(starts[1], planned.millisecondsSinceEpoch);
  });

  test('the exit is the entry time plus the runtime', () async {
    await importStarts([
      {
        'dateTime': planned,
        'entryTime': dived,
        'runtime': const Duration(minutes: 41),
      },
    ]);

    final row = await db.select(db.dives).getSingle();
    expect(
      row.exitTime,
      dived.add(const Duration(minutes: 41)).millisecondsSinceEpoch,
    );
  });
}
