import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

import '../../helpers/statement_counter.dart';

/// The data repairs fix rows that arrive after the open has run, by import,
/// download or sync (issue #6053). Each case inserts such rows into an open
/// database that was in order until then.
void main() {
  late AppDatabase db;
  late StatementCounter statements;

  Future<void> run(List<String> sql) async {
    // Rows arrive in any order, so an owner may come after what names it.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final statement in sql) {
      await db.customStatement(statement);
    }
    await db.customStatement('PRAGMA foreign_keys = ON');
  }

  Future<Object?> value(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.single;

  String dive(String id, [String columns = '', String values = '']) =>
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at'
      "$columns) VALUES ('$id', 1, 1, 1$values)";
  String computer(String id, String maker, String model, String serial) =>
      'INSERT INTO dive_computers (id, name, manufacturer, model, '
      'serial_number, created_at, updated_at) '
      "VALUES ('$id', '$model', '$maker', '$model', '$serial', 1, 1)";
  String source(String id, String diveId, String columns, String values) =>
      'INSERT INTO dive_data_sources (id, dive_id, imported_at, created_at, '
      "$columns) VALUES ('$id', '$diveId', 1, 1, $values)";
  String series(String id, String diveId, {required int primary}) =>
      'INSERT INTO dive_profile_series (id, dive_id, is_primary, '
      'sample_count, start_timestamp, end_timestamp, max_depth, first_depth, '
      'last_depth, codec_version, samples, created_at, updated_at) VALUES '
      "('$id', '$diveId', $primary, 0, 0, 0, 0, 0, 0, 1, x'00', 1, 1)";

  setUp(() async {
    statements = StatementCounter();
    db = AppDatabase(
      NativeDatabase.memory(
        setup: registerAppSqlFunctions,
      ).interceptWith(statements),
    );
    await run([
      computer('c1', 'Suunto', 'D5', 'A1'),
      computer('c2', 'Garmin', 'Descent', 'B2'),
      computer('c3', 'Shearwater', 'Perdix', 'ABCDEF01'),
      "UPDATE dive_computers SET connection_type = 'ble' WHERE id = 'c3'",
      "INSERT INTO divers (id, name, created_at, updated_at) "
          "VALUES ('me', 'Me', 1, 1)",
    ]);
    await runDataRepairs(db);
    expect((await runDataRepairs(db)).isEmpty, isTrue);
  });
  tearDown(() => db.close());

  for (final (:what, :arrives, :check, :expected, :counts) in [
    (
      what: 'a profile without its history row',
      arrives: [dive('d1'), series('p1', 'd1', primary: 0)],
      check: "SELECT count(*) FROM dive_profile_series_history",
      expected: 1,
      counts: (dives: 0, computers: 0, internal: 1),
    ),
    (
      what: 'a consolidated dive that never recorded its shared cylinder',
      arrives: [
        dive('d1', ', computer_id', ", 'c1'"),
        source('s1', 'd1', 'computer_id, is_primary', "'c1', 1"),
        source('s2', 'd1', 'computer_id, is_primary', "'c2', 0"),
        "INSERT INTO dive_tanks (id, dive_id, computer_id) "
            "VALUES ('t1', 'd1', 'c1')",
        'INSERT INTO tank_pressure_series (id, dive_id, tank_id, '
            'computer_id, sample_count, start_timestamp, end_timestamp, '
            'codec_version, samples, created_at, updated_at) VALUES '
            "('tp1', 'd1', 't1', 'c2', 0, 0, 0, 1, x'00', 1, 1)",
      ],
      check: "SELECT shared_computer_ids FROM dive_tanks WHERE id = 't1'",
      expected: '["c2"]',
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: 'a gas consumption setting in its old spelling',
      arrives: [
        'INSERT INTO diver_settings (id, diver_id, gas_consumption_display, '
            "created_at, updated_at) VALUES ('x', 'me', 'litersPerMin', 1, 1)",
      ],
      check: 'SELECT gas_consumption_display FROM diver_settings',
      expected: 'rmv',
      counts: (dives: 0, computers: 0, internal: 1),
    ),
    (
      what: 'media whose trip arrives after it',
      arrives: [
        'INSERT INTO media (id, file_path, trip_id, created_at, updated_at) '
            "VALUES ('m1', 'a.jpg', 't1', 1, 1)",
        "INSERT INTO trips (id, name, created_at, updated_at) "
            "VALUES ('t1', 'Trip', 1, 1)",
      ],
      check: "SELECT count(*) FROM media_owner_links WHERE trip_id = 't1'",
      expected: 1,
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: 'a dive that names its course the old way',
      arrives: [
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
            "created_at, updated_at) VALUES ('k1', 'me', 'AOW', 'padi', 1, "
            '1, 1)',
        dive('d1', ', course_id', ", 'k1'"),
      ],
      check: "SELECT count(*) FROM dive_courses WHERE course_id = 'k1'",
      expected: 1,
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: 'a dive with a profile and no data source',
      arrives: [dive('d1'), series('p1', 'd1', primary: 1)],
      check: "SELECT count(*) FROM dive_data_sources WHERE dive_id = 'd1'",
      expected: 1,
      counts: (dives: 1, computers: 0, internal: 1),
    ),
    (
      what: 'a dive whose computer only its data source names',
      arrives: [
        dive('d1'),
        source('s1', 'd1', 'computer_id, is_primary', "'c1', 1"),
      ],
      check: "SELECT computer_id FROM dives WHERE id = 'd1'",
      expected: 'c1',
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: 'a downloaded Shearwater serial in decimal',
      arrives: [
        "UPDATE dive_computers SET serial_number = '3735928559' "
            "WHERE id = 'c3'",
      ],
      check: "SELECT serial_number FROM dive_computers WHERE id = 'c3'",
      expected: 'DEADBEEF',
      counts: (dives: 0, computers: 1, internal: 0),
    ),
    (
      what: 'a downloaded data source that lost its computer',
      arrives: [
        dive(
          'd1',
          ', computer_id, dive_computer_model, dive_computer_serial',
          ", 'c1', 'D5', 'A1'",
        ),
        source(
          's1',
          'd1',
          'is_primary, source_format, computer_model, computer_serial',
          "1, 'dive_computer', 'D5', 'A1'",
        ),
      ],
      check: "SELECT computer_id FROM dive_data_sources WHERE id = 's1'",
      expected: 'c1',
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: "a downloaded data source without its computer's serial",
      arrives: [
        dive(
          'd1',
          ', computer_id, dive_computer_model, dive_computer_serial',
          ", 'c1', 'D5', 'A1'",
        ),
        source(
          's1',
          'd1',
          'is_primary, source_format, computer_id, computer_model',
          "1, 'dive_computer', 'c1', 'D5'",
        ),
      ],
      check: "SELECT computer_serial FROM dive_data_sources WHERE id = 's1'",
      expected: 'A1',
      counts: (dives: 1, computers: 0, internal: 0),
    ),
    (
      what: 'a file import naming a computer nobody registered',
      arrives: [
        dive(
          'd1',
          ', dive_computer_model, dive_computer_serial',
          ", 'Teric', 'S9'",
        ),
        source('s1', 'd1', 'is_primary, source_format', "1, 'uddf'"),
      ],
      check:
          'SELECT c.serial_number FROM dives d '
          'JOIN dive_computers c ON c.id = d.computer_id',
      expected: 'S9',
      counts: (dives: 1, computers: 1, internal: 0),
    ),
    (
      what: 'a computer without the connection its data proves',
      arrives: [
        "UPDATE dive_computers SET connection_type = 'ble' WHERE id = 'c1'",
      ],
      check:
          'SELECT count(*) FROM dive_computer_connections '
          "WHERE computer_id = 'c1'",
      expected: 1,
      counts: (dives: 0, computers: 1, internal: 0),
    ),
    (
      what: 'a computer without its gear item',
      arrives: [computer('c9', 'Mares', 'Quad', 'M4')],
      check:
          'SELECT count(*) FROM dive_computers '
          "WHERE id = 'c9' AND equipment_id IS NOT NULL",
      expected: 1,
      counts: (dives: 0, computers: 1, internal: 0),
    ),
  ]) {
    test('repairs $what', () async {
      await run(arrives);

      final repaired = await runDataRepairs(db);
      expect(await value(check), expected);
      expect((
        dives: repaired.dives,
        computers: repaired.computers,
        internal: repaired.internal,
      ), counts);
      expect(repaired.failures, 0);

      expect((await runDataRepairs(db)).isEmpty, isTrue);
    });
  }

  test('one failing repair does not stop the rest', () async {
    await run([
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
          "created_at, updated_at) VALUES ('k1', 'me', 'AOW', 'padi', 1, 1, 1)",
      dive('d1', ', course_id', ", 'k1'"),
      series('p1', 'd1', primary: 1),
    ]);
    statements.failOn = 'INSERT OR IGNORE INTO dive_courses';

    final repaired = await runDataRepairs(db);
    expect(repaired.failures, 1);
    expect(repaired.dives, 1);
    expect(await value('SELECT count(*) FROM dive_data_sources'), 1);
  });

  test('a device whose gear item cannot be made is a failure, and the others '
      'still get theirs', () async {
    await run([
      computer('c8', 'Mares', 'Quad', 'M3'),
      computer('c9', 'Mares', 'Quad', 'M4'),
      'CREATE TRIGGER no_item BEFORE INSERT ON equipment '
          "WHEN NEW.serial_number = 'M3' "
          "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    ]);

    final repaired = await runDataRepairs(db);
    expect(repaired.failures, 1);
    expect(repaired.computers, 1);
  });

  test('screens watching a repaired table hear of it', () async {
    await run([dive('d1'), series('p1', 'd1', primary: 1)]);
    final heard = db.tableUpdates().first;
    await runDataRepairs(db);
    expect(await heard.timeout(const Duration(seconds: 2)), isNotEmpty);
  });

  test('the full pass reports what it repaired', () async {
    await run([dive('d1'), series('p1', 'd1', primary: 1)]);
    await db.customStatement('PRAGMA foreign_keys = OFF');

    final repaired = await db.runFullPass();
    expect((repaired.dives, repaired.internal), (1, 1));
    expect((await db.runFullPass()).isEmpty, isTrue);
  });
}
