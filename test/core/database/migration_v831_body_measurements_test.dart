import 'package:drift/native.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v831: local Apple Health body measurements after main's v830.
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

  test('v831 follows main v830 without raising the v780 floor', () {
    expect(AppDatabase.currentSchemaVersion, 831);
    expect(AppDatabase.migrationVersions, contains(831));
    expect(AppDatabase.minimumCompatibleSchemaVersion, 780);
  });

  test('a populated v791 fixture keeps energy provenance and export identity '
      'through v820, v830 and v831', () async {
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

  test('direct v790 to v831 creates both local table sets', () async {
    final db = AppDatabase(dbAt(790));
    addTearDown(db.close);

    expect(await hasTable(db, 'dive_energy_records'), isTrue);
    expect(await hasTable(db, 'dive_energy_exports'), isTrue);
    expect(await hasTable(db, 'diver_health_measurements'), isTrue);
  });

  test(
    'v830 to v831 adds health measurements without touching energy',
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
}
