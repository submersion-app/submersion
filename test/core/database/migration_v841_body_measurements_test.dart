import 'dart:io';

import 'package:drift/native.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v841: local Apple Health body measurements after main's v840.
void main() {
  const diveId = 'dive-1';

  NativeDatabase dbAt(int version, {bool withEnergy = false}) =>
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = $version');
          raw.execute(
            'CREATE TABLE divers (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL DEFAULT \'Diver\', created_at INTEGER NOT NULL '
            'DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0)',
          );
          raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
          raw.execute(
            'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
            'common_name TEXT NOT NULL, scientific_name TEXT, '
            'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
            'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
            'hlc TEXT, is_group INTEGER NOT NULL DEFAULT 0)',
          );
          raw.execute("INSERT INTO divers (id) VALUES ('diver-1')");
          raw.execute("INSERT INTO dives (id) VALUES ('$diveId')");
          if (withEnergy) {
            raw.execute('''
          CREATE TABLE dive_energy_records (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            candidate_key TEXT NOT NULL,
            active_kilocalories REAL NOT NULL,
            provenance TEXT NOT NULL,
            method TEXT,
            algorithm_version TEXT,
            inputs_json TEXT NOT NULL DEFAULT '{}',
            parameters_json TEXT NOT NULL DEFAULT '{}',
            source_id TEXT,
            source_name TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            UNIQUE (dive_id, candidate_key)
          )
        ''');
            raw.execute('''
          CREATE TABLE dive_energy_exports (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            destination TEXT NOT NULL,
            fingerprint TEXT NOT NULL,
            external_record_id TEXT,
            active_kilocalories REAL NOT NULL,
            exported_at INTEGER NOT NULL,
            UNIQUE (dive_id, destination)
          )
        ''');
            raw.execute('''
          INSERT INTO dive_energy_records
            (id, dive_id, candidate_key, active_kilocalories, provenance,
             method, algorithm_version, inputs_json, parameters_json,
             source_id, source_name, created_at, updated_at)
          VALUES
            ('energy-1', '$diveId', 'healthkit', 412.5, 'imported',
             'healthkit', 'v1', '{"workout":"w1"}', '{"met":7.5}',
             'source-1', 'Apple Watch', 100, 101)
        ''');
            raw.execute('''
          INSERT INTO dive_energy_exports
            (id, dive_id, destination, fingerprint, external_record_id,
             active_kilocalories, exported_at)
          VALUES
            ('export-1', '$diveId', 'healthkit', 'fingerprint-1',
             'HKWorkout-1', 412.5, 102)
        ''');
          }
        },
      );

  Future<Map<String, Object?>> energy(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT candidate_key, active_kilocalories, provenance, '
                'source_id FROM dive_energy_records WHERE dive_id = ? '
                'ORDER BY id',
                variables: [Variable.withString(diveId)],
              )
              .getSingle())
          .data;

  Future<Map<String, Object?>> receipt(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT destination, fingerprint, external_record_id '
                'FROM dive_energy_exports WHERE dive_id = ?',
                variables: [Variable.withString(diveId)],
              )
              .getSingle())
          .data;

  Future<bool> hasTable(AppDatabase db, String name) async =>
      (await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            'AND name = ?',
            variables: [Variable.withString(name)],
          )
          .getSingleOrNull()) !=
      null;

  test('v841 follows main v840 without raising the v780 floor', () {
    expect(AppDatabase.currentSchemaVersion, 841);
    expect(AppDatabase.migrationVersions, contains(841));
    expect(AppDatabase.minimumCompatibleSchemaVersion, 780);
  });

  test('a populated v791 fixture keeps energy provenance and export identity '
      'through v820, v830, v840 and v841', () async {
    final db = AppDatabase(dbAt(791, withEnergy: true));
    addTearDown(db.close);

    expect(await energy(db), {
      'candidate_key': 'healthkit',
      'active_kilocalories': 412.5,
      'provenance': 'imported',
      'source_id': 'source-1',
    });
    expect(await receipt(db), {
      'destination': 'healthkit',
      'fingerprint': 'fingerprint-1',
      'external_record_id': 'HKWorkout-1',
    });
    expect(await hasTable(db, 'diver_health_measurements'), isTrue);
  });

  test('direct v790 to v841 creates both local table sets', () async {
    final db = AppDatabase(dbAt(790));
    addTearDown(db.close);

    expect(await hasTable(db, 'dive_energy_records'), isTrue);
    expect(await hasTable(db, 'dive_energy_exports'), isTrue);
    expect(await hasTable(db, 'diver_health_measurements'), isTrue);
  });

  test(
    'v830 to v841 adds health measurements without touching energy',
    () async {
      final db = AppDatabase(dbAt(830, withEnergy: true));
      addTearDown(db.close);

      expect(await energy(db), {
        'candidate_key': 'healthkit',
        'active_kilocalories': 412.5,
        'provenance': 'imported',
        'source_id': 'source-1',
      });
      expect(await hasTable(db, 'diver_health_measurements'), isTrue);
    },
  );

  test('a populated on-disk v840 database reaches v841 intact', () async {
    final dir = await Directory.systemTemp.createTemp('migration_v841');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'submersion.sqlite');

    final seeded = sqlite3.open(path);
    seeded.execute('PRAGMA user_version = 840');
    seeded.execute(
      'CREATE TABLE divers (id TEXT NOT NULL PRIMARY KEY, '
      'name TEXT NOT NULL DEFAULT \'Diver\', created_at INTEGER NOT NULL '
      'DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0)',
    );
    seeded.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
    seeded.execute(
      'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
      'common_name TEXT NOT NULL, scientific_name TEXT, '
      'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
      'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
      'hlc TEXT, is_group INTEGER NOT NULL DEFAULT 0)',
    );
    seeded.execute(
      'CREATE TABLE dive_computers ('
      'id TEXT NOT NULL PRIMARY KEY, diver_id TEXT, '
      'name TEXT NOT NULL, dive_count INTEGER NOT NULL DEFAULT 0, '
      'is_favorite INTEGER NOT NULL DEFAULT 0, '
      "notes TEXT NOT NULL DEFAULT '', "
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
      'hlc TEXT, is_backup INTEGER NOT NULL DEFAULT 0)',
    );
    seeded.execute("INSERT INTO divers (id) VALUES ('diver-1')");
    seeded.execute("INSERT INTO dives (id) VALUES ('$diveId')");
    seeded.execute(
      "INSERT INTO dive_computers "
      "(id, name, created_at, updated_at, is_backup) "
      "VALUES ('computer-1', 'Backup computer', 1, 1, 1)",
    );
    seeded.execute('''
          CREATE TABLE dive_energy_records (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            candidate_key TEXT NOT NULL,
            active_kilocalories REAL NOT NULL,
            provenance TEXT NOT NULL,
            method TEXT,
            algorithm_version TEXT,
            inputs_json TEXT NOT NULL DEFAULT '{}',
            parameters_json TEXT NOT NULL DEFAULT '{}',
            source_id TEXT,
            source_name TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            UNIQUE (dive_id, candidate_key)
          )
    ''');
    seeded.execute('''
          CREATE TABLE dive_energy_exports (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            destination TEXT NOT NULL,
            fingerprint TEXT NOT NULL,
            external_record_id TEXT,
            active_kilocalories REAL NOT NULL,
            exported_at INTEGER NOT NULL,
            UNIQUE (dive_id, destination)
          )
    ''');
    seeded.execute('''
          INSERT INTO dive_energy_records
            (id, dive_id, candidate_key, active_kilocalories, provenance,
             method, algorithm_version, inputs_json, parameters_json,
             source_id, source_name, created_at, updated_at)
          VALUES
            ('energy-1', '$diveId', 'healthkit', 412.5, 'imported',
             'healthkit', 'v1', '{"workout":"w1"}', '{"met":7.5}',
             'source-1', 'Apple Watch', 100, 101)
    ''');
    seeded.execute('''
          INSERT INTO dive_energy_exports
            (id, dive_id, destination, fingerprint, external_record_id,
             active_kilocalories, exported_at)
          VALUES
            ('export-1', '$diveId', 'healthkit', 'fingerprint-1',
             'HKWorkout-1', 412.5, 102)
    ''');
    seeded.close();

    final db = AppDatabase(NativeDatabase(File(path)));
    final versionBeforeClose = await db
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(versionBeforeClose.read<int>('user_version'), 841);
    await db.close();

    final reopened = sqlite3.open(path);
    addTearDown(reopened.close);
    final version = reopened
        .select('PRAGMA user_version')
        .single['user_version'];
    expect(version, 841);
    final computer = reopened.select(
      'SELECT is_backup FROM dive_computers WHERE id = ?',
      ['computer-1'],
    ).single;
    expect(computer['is_backup'], 1);
    expect(
      reopened.select(
        'SELECT candidate_key, provenance, source_id '
        'FROM dive_energy_records WHERE id = ?',
        ['energy-1'],
      ).single,
      {
        'candidate_key': 'healthkit',
        'provenance': 'imported',
        'source_id': 'source-1',
      },
    );
    expect(
      reopened.select(
        'SELECT external_record_id FROM dive_energy_exports WHERE id = ?',
        ['export-1'],
      ).single['external_record_id'],
      'HKWorkout-1',
    );
    expect(
      reopened.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name = 'diver_health_measurements'",
      ),
      isNotEmpty,
    );
  });
}
