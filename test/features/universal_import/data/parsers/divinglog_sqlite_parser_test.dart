import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/divinglog_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';

import '../../../../fixtures/sqlite_logbooks/divinglog_logbook.dart';

/// Inserts one dive, optionally tombstoned, optionally with Tank rows.
Uint8List buildDivingLogWithRows({
  bool tombstoneTheDive = false,
  bool withTankRows = false,
}) {
  final dir = Directory.systemTemp.createTempSync('dl_parser');
  final path = '${dir.path}/logbook.sql';
  final db = sqlite3.open(path);
  fillDivingLogLogbook(
    db,
    tombstoneTheDive: tombstoneTheDive,
    withTankRows: withTankRows,
  );
  db.close();
  final bytes = File(path).readAsBytesSync();
  dir.deleteSync(recursive: true);
  return bytes;
}

void main() {
  group('DivingLogSqliteParser', () {
    test('parses a Diving Log file into dives and sites', () async {
      final payload = await const DivingLogSqliteParser().parse(
        buildDivingLogWithRows(),
      );
      expect(payload.entitiesOf(ImportEntityType.dives), hasLength(1));
      expect(payload.entitiesOf(ImportEntityType.sites), hasLength(1));
      expect(payload.metadata['source'], 'divinglog_sqlite');
    });

    test('reports a non-SQLite file as an error with no entities', () async {
      final bytes = Uint8List.fromList('not a database'.codeUnits);
      final payload = await const DivingLogSqliteParser().parse(bytes);
      expect(payload.entities, isEmpty);
      expect(
        payload.warnings.any((w) => w.severity == ImportWarningSeverity.error),
        isTrue,
      );
    });

    test('reports an empty file as an error', () async {
      final payload = await const DivingLogSqliteParser().parse(Uint8List(0));
      expect(payload.entities, isEmpty);
      expect(
        payload.warnings.any((w) => w.severity == ImportWarningSeverity.error),
        isTrue,
      );
    });

    test('declares the format it handles', () {
      expect(const DivingLogSqliteParser().supportedFormats, [
        ImportFormat.divingLogSqlite,
      ]);
    });

    test(
      'reports a Logbook table that shares only the name as an error',
      () async {
        final dir = Directory.systemTemp.createTempSync('dl_parser_odd');
        final path = '${dir.path}/logbook.sql';
        final db = sqlite3.open(path);
        db.execute('CREATE TABLE Logbook (Foo TEXT)');
        db.close();
        final bytes = Uint8List.fromList(File(path).readAsBytesSync());
        dir.deleteSync(recursive: true);

        final payload = await const DivingLogSqliteParser().parse(bytes);
        expect(payload.entities, isEmpty);
        expect(
          payload.warnings.any(
            (w) =>
                w.severity == ImportWarningSeverity.error &&
                w.message.contains('Failed to read Diving Log logbook'),
          ),
          isTrue,
        );
      },
    );

    test('keeps the schema notes when no dive could be read', () async {
      final dir = Directory.systemTemp.createTempSync('dl_parser_noid');
      final path = '${dir.path}/logbook.sql';
      final db = sqlite3.open(path);
      // No ID column, so every row is skipped and the note is the only
      // thing that explains the empty result.
      db.execute('CREATE TABLE Logbook (Divedate TEXT, Depth REAL)');
      db.execute("INSERT INTO Logbook VALUES ('2024-06-01', 18.5)");
      db.close();
      final bytes = Uint8List.fromList(File(path).readAsBytesSync());
      dir.deleteSync(recursive: true);

      final payload = await const DivingLogSqliteParser().parse(bytes);
      expect(payload.entities, isEmpty);
      expect(
        payload.warnings.any((w) => w.message.contains('Logbook is missing')),
        isTrue,
      );
    });

    test('is registered for its format', () {
      expect(
        parserForFormat(ImportFormat.divingLogSqlite),
        isA<DivingLogSqliteParser>(),
      );
    });

    test('the format is marked supported', () {
      expect(ImportFormat.divingLogSqlite.isSupported, isTrue);
      expect(ImportFormat.divingLogSqlite.displayName, 'Diving Log');
    });

    test('Diving Log has export instructions naming the logbook', () {
      final text = SourceApp.divingLog.exportInstructions;
      expect(text, isNotNull);
      expect(text!.toLowerCase(), contains('logbook'));
    });
  });
}
