import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/universal_import/data/services/imported_diver_profile_writer.dart';
import 'package:submersion/features/universal_import/domain/services/diver_profile_fill.dart';

import '../../../../helpers/test_database.dart';

const DiverProfileValues _values = (
  name: 'Alex Example',
  email: 'alex@example.test',
  phone: '+41 00 000 00 00',
  bloodType: 'A+',
  notes: 'Emergency message: call Sam',
  birthYear: 1980,
  emergencyContactName: 'Sam Example',
  emergencyContactPhone: '+41 11 111 11 11',
);

void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDiver(DiversCompanion row) =>
      db.into(db.divers).insert(row);

  DiversCompanion diver({
    String name = '',
    String? email,
    String notes = '',
    int? birthYear,
    String? contactName,
    String? contactRelation,
  }) => DiversCompanion.insert(
    id: 'd1',
    name: name,
    email: Value(email),
    notes: Value(notes),
    birthYear: Value(birthYear),
    emergencyContactName: Value(contactName),
    emergencyContactRelation: Value(contactRelation),
    createdAt: 1,
    updatedAt: 1,
  );

  Future<Diver> stored() =>
      (db.select(db.divers)..where((t) => t.id.equals('d1'))).getSingle();

  Future<bool> pending() async => (await SyncRepository().getPendingRecords())
      .any((r) => r.entityType == 'divers' && r.recordId == 'd1');

  group('ImportedDiverProfileWriter.fillEmptyFields (#5944)', () {
    test('fills every empty field', () async {
      await insertDiver(diver());

      final written = await ImportedDiverProfileWriter().fillEmptyFields(
        'd1',
        _values,
      );

      final row = await stored();
      expect(written, 8);
      expect(row.name, 'Alex Example');
      expect(row.email, 'alex@example.test');
      expect(row.phone, '+41 00 000 00 00');
      expect(row.bloodType, 'A+');
      expect(row.notes, 'Emergency message: call Sam');
      expect(row.birthYear, 1980);
      expect(row.emergencyContactName, 'Sam Example');
      expect(row.emergencyContactPhone, '+41 11 111 11 11');
      expect(row.updatedAt, greaterThan(1));
      expect(await pending(), isTrue);
    });

    test('keeps every value the stored profile holds at write time', () async {
      // Values entered, or synced in, after the import read the profile:
      // the write must see them, not a snapshot taken before.
      await insertDiver(
        diver(
          name: 'Testtaucher',
          email: 'own@example.test',
          notes: 'my notes',
          birthYear: 1990,
          contactName: 'Kim',
        ),
      );

      final written = await ImportedDiverProfileWriter().fillEmptyFields(
        'd1',
        _values,
      );

      final row = await stored();
      expect(row.name, 'Testtaucher');
      expect(row.email, 'own@example.test');
      expect(row.notes, 'my notes');
      expect(row.birthYear, 1990);
      expect(row.emergencyContactName, 'Kim');
      // Kim's number is not the logbook contact's: a contact the profile
      // names at all takes nothing from the logbook.
      expect(row.emergencyContactPhone, isNull);
      // Only the empty fields are written.
      expect(written, 2);
      expect(row.phone, '+41 00 000 00 00');
      expect(row.bloodType, 'A+');
    });

    test('fills the emergency contact only when the profile has none at '
        'all', () async {
      // A relation alone still marks a contact the diver began entering;
      // the logbook's person must not be written into it.
      await insertDiver(diver(name: 'Testtaucher', contactRelation: 'Parent'));

      await ImportedDiverProfileWriter().fillEmptyFields('d1', _values);

      final row = await stored();
      expect(row.emergencyContactName, isNull);
      expect(row.emergencyContactPhone, isNull);
      expect(row.emergencyContactRelation, 'Parent');
    });

    test('writes a contact the logbook names only in part', () async {
      await insertDiver(diver(name: 'Testtaucher'));

      final written = await ImportedDiverProfileWriter().fillEmptyFields('d1', (
        name: null,
        email: null,
        phone: null,
        bloodType: null,
        notes: null,
        birthYear: null,
        emergencyContactName: 'Sam Example',
        emergencyContactPhone: null,
      ));

      final row = await stored();
      expect(written, 1);
      expect(row.emergencyContactName, 'Sam Example');
      expect(row.emergencyContactPhone, isNull);
    });

    test('treats a blank stored value as empty', () async {
      await insertDiver(diver(name: 'Testtaucher', email: '   '));

      await ImportedDiverProfileWriter().fillEmptyFields('d1', _values);

      expect((await stored()).email, 'alex@example.test');
    });

    test('writes nothing and marks nothing pending when all is held', () async {
      await insertDiver(diver(name: 'Testtaucher', email: 'own@example.test'));

      final written = await ImportedDiverProfileWriter().fillEmptyFields('d1', (
        name: 'Alex Example',
        email: 'alex@example.test',
        phone: null,
        bloodType: null,
        notes: null,
        birthYear: null,
        emergencyContactName: null,
        emergencyContactPhone: null,
      ));

      expect(written, 0);
      expect((await stored()).updatedAt, 1);
      expect(await pending(), isFalse);
    });

    test('leaves other profiles alone', () async {
      await insertDiver(diver());
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd2',
              name: '',
              createdAt: 1,
              updatedAt: 1,
            ),
          );

      await ImportedDiverProfileWriter().fillEmptyFields('d1', _values);

      final other = await (db.select(
        db.divers,
      )..where((t) => t.id.equals('d2'))).getSingle();
      expect(other.email, isNull);
      expect(other.name, '');
    });
  });
}
