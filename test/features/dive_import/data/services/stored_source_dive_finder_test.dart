import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/data/services/stored_source_dive_finder.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/source_diver.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';

class _FakeImportedFiles extends ImportedFileRepository {
  final Map<String, Uint8List> files;
  final Map<String, String> names;
  _FakeImportedFiles(this.files, {this.names = const {}});

  @override
  Future<StoredImportedFile?> readFile(String id) async {
    final bytes = files[id];
    return bytes == null
        ? null
        : StoredImportedFile(bytes: bytes, fileName: names[id]);
  }
}

/// Keeps the options of every parse, so a test can check what the parser
/// was told about the file.
class _RecordingParser implements ImportParser {
  final ImportPayload payload;
  final options = <ImportOptions?>[];
  _RecordingParser(this.payload);

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.ratioXml];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    this.options.add(options);
    return payload;
  }
}

class _ThrowingParser implements ImportParser {
  var parses = 0;

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.uddf];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    parses++;
    throw const FormatException('not UDDF');
  }
}

class _CountingParser implements ImportParser {
  final ImportPayload payload;
  var parses = 0;
  _CountingParser(this.payload);

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.uddf];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    parses++;
    return payload;
  }
}

/// Counts the SELECTs that reach the database.
class _SelectCounter extends QueryInterceptor {
  var selects = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return super.runSelect(executor, statement, args);
  }
}

/// The stored-file lookup resync and the transmitter slot matcher share
/// (issue #4347).
void main() {
  late AppDatabase db;
  late _SelectCounter counter;
  final when = DateTime(2026, 9, 1, 9);

  setUp(() async {
    counter = _SelectCounter();
    db = AppDatabase(
      NativeDatabase.memory(
        setup: registerAppSqlFunctions,
      ).interceptWith(counter),
    );
  });

  tearDown(() async => db.close());

  Future<void> seedDive(
    String id, {
    DateTime? dateTime,
    String? diverKey,
    String? importedFileId = 'file-uddf',
    String sourceFileFormat = 'uddf',
    String? sourceUuid,
    String? computerSerial,
    String? computerModel,
    DateTime? sourceEntryTime,
    String? sourceFileName,
  }) async {
    final at = dateTime ?? when;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: at.millisecondsSinceEpoch,
            maxDepth: const Value(18.0),
            bottomTime: const Value(40 * 60),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    if (importedFileId == null) return;
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-$id',
            diveId: id,
            isPrimary: const Value(true),
            importedAt: at,
            createdAt: at,
            sourceFileFormat: Value(sourceFileFormat),
            sourceFileName: Value(sourceFileName),
            importedFileId: Value(importedFileId),
            sourceDiverKey: Value(diverKey),
            sourceUuid: Value(sourceUuid),
            computerSerial: Value(computerSerial),
            computerModel: Value(computerModel),
            entryTime: Value(sourceEntryTime),
          ),
        );
  }

  Map<String, dynamic> parsedAt(
    DateTime at, {
    String? diverKey,
    String? uuid,
    String? serial,
    String? model,
  }) => {
    'dateTime': at,
    'maxDepth': 18.2,
    'duration': const Duration(minutes: 41),
    ...?(diverKey == null ? null : {SourceDiver.mapKey: diverKey}),
    ...?(uuid == null ? null : {'sourceUuid': uuid}),
    ...?(serial == null ? null : {'diveComputerSerial': serial}),
    ...?(model == null ? null : {'diveComputerModel': model}),
  };

  StoredSourceDiveFinder finder(
    List<Map<String, dynamic>> dives, {
    _CountingParser? parser,
  }) => StoredSourceDiveFinder(
    db: db,
    importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
    parserFor: (_) =>
        parser ??
        _CountingParser(
          ImportPayload(entities: {ImportEntityType.dives: dives}),
        ),
  );

  test('a dive that no longer exists is diveMissing', () async {
    final lookup = await finder(const []).find('gone');

    expect(lookup.failure, DiveResyncFailure.diveMissing);
    expect(lookup.parsedDive, isNull);
  });

  test('a dive without a stored file is noStoredFile', () async {
    await seedDive('d1', importedFileId: null);

    final lookup = await finder(const []).find('d1');

    expect(lookup.failure, DiveResyncFailure.noStoredFile);
  });

  test('a format resync cannot read is unsupportedFormat', () async {
    await seedDive('d1', sourceFileFormat: 'csv');

    final lookup = await finder(const []).find('d1');

    expect(lookup.failure, DiveResyncFailure.unsupportedFormat);
  });

  test('a stored file that is gone is storedFileMissing', () async {
    await seedDive('d1', importedFileId: 'file-gone');

    final lookup = await finder(const []).find('d1');

    expect(lookup.failure, DiveResyncFailure.storedFileMissing);
  });

  test('no probable match is noMatchingDive', () async {
    await seedDive('d1');

    final lookup = await finder([
      parsedAt(when.add(const Duration(days: 3))),
    ]).find('d1');

    expect(lookup.failure, DiveResyncFailure.noMatchingDive);
  });

  test('two divers matching with no stored key is ambiguousDiver', () async {
    await seedDive('d1');

    final lookup = await finder([
      parsedAt(when, diverKey: 'a'),
      parsedAt(when, diverKey: 'b'),
    ]).find('d1');

    expect(lookup.failure, DiveResyncFailure.ambiguousDiver);
  });

  test('a dive whose log this device cannot decode is refused', () async {
    // What it could write is less than the dive already has, from the device
    // that decoded it (issue #4165).
    await seedDive('d1', sourceFileFormat: 'shearwaterDb');
    final undecoded = {
      ...parsedAt(when),
      UndecodedDiveLog.mapKey: UndecodedDiveLog(
        computer: const DiveComputerModel(
          vendor: 'Shearwater',
          product: 'Teric',
          model: 8,
        ),
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
    };

    final lookup = await finder([undecoded]).find('d1');

    expect(lookup.failure, DiveResyncFailure.unsupportedFormat);
    expect(lookup.parsedDive, isNull);
    expect(await finder([undecoded]).findMany(['d1']), isEmpty);
  });

  test('picks the matching dive out of a multi-dive file', () async {
    await seedDive('d1');

    final lookup = await finder([
      parsedAt(when.add(const Duration(days: 3))),
      parsedAt(when),
    ]).find('d1');

    expect(lookup.failure, isNull);
    expect(lookup.parsedDive!['dateTime'], when);
  });

  // A logbook can hold one dive twice: duplicate rows, or the same dive from
  // two computers. Both copies score alike against the stored dive, so the
  // copy is told apart by what the stored source recorded about itself, and
  // never by file order (issue #5517).
  group('a file holding the dive twice', () {
    test('the stored source UUID picks its own copy', () async {
      await seedDive('d1', sourceUuid: 'uuid-b');

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-a'),
        parsedAt(when, uuid: 'uuid-b'),
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.parsedDive!['sourceUuid'], 'uuid-b');
    });

    test('the stored computer serial picks its own copy', () async {
      await seedDive('d1', computerSerial: 'SN-2');

      final lookup = await finder([
        parsedAt(when, serial: 'SN-1'),
        parsedAt(when, serial: 'SN-2'),
      ]).find('d1');

      expect(lookup.parsedDive!['diveComputerSerial'], 'SN-2');
    });

    test('the UUID outranks the serial', () async {
      // One computer, the dive logged twice with different UUIDs: the serial
      // matches both copies and only the UUID names the right one.
      await seedDive('d1', sourceUuid: 'uuid-b', computerSerial: 'SN-1');

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-a', serial: 'SN-1'),
        parsedAt(when, uuid: 'uuid-b', serial: 'SN-1'),
      ]).find('d1');

      expect(lookup.parsedDive!['sourceUuid'], 'uuid-b');
    });

    test('the stored UUID beats a copy that scores higher', () async {
      // Both are probable matches; the identity, not the score, names the
      // copy this dive was imported from.
      await seedDive('d1', sourceUuid: 'uuid-b');

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-a'),
        parsedAt(when.add(const Duration(minutes: 8)), uuid: 'uuid-b'),
      ]).find('d1');

      expect(lookup.parsedDive!['sourceUuid'], 'uuid-b');
    });

    test('the stored UUID settles which diver a keyless source is', () async {
      // Imported before the diver key was stored, so two divers match; the
      // UUID still names one copy.
      await seedDive('d1', sourceUuid: 'uuid-ann');

      final lookup = await finder([
        parsedAt(when, diverKey: 'name:Bo', uuid: 'uuid-bo'),
        parsedAt(when, diverKey: 'name:Ann', uuid: 'uuid-ann'),
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.parsedDive![SourceDiver.mapKey], 'name:Ann');
    });

    test('the serial tells apart copies sharing the stored UUID', () async {
      await seedDive('d1', sourceUuid: 'uuid-a', computerSerial: 'SN-2');

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-a', serial: 'SN-1'),
        parsedAt(when, uuid: 'uuid-a', serial: 'SN-2'),
      ]).find('d1');

      expect(lookup.parsedDive!['diveComputerSerial'], 'SN-2');
    });

    test('a Shearwater serial matches across hex and decimal', () async {
      // Stored as the hex the computer shows; a re-parse can print the same
      // serial in libdivecomputer's decimal (computer_serial_identity.dart).
      await seedDive(
        'd1',
        computerSerial: '8629AC48',
        computerModel: 'Shearwater Perdix 2',
      );

      final lookup = await finder([
        parsedAt(when, serial: '1111', model: 'Perdix 2'),
        parsedAt(when, serial: '2250878024', model: 'Perdix 2'),
      ]).find('d1');

      expect(lookup.parsedDive!['diveComputerSerial'], '2250878024');
    });

    test('a serial matches regardless of case and spacing', () async {
      await seedDive('d1', computerSerial: 'ab12');

      final lookup = await finder([
        parsedAt(when, serial: 'CD34'),
        parsedAt(when, serial: ' AB12 '),
      ]).find('d1');

      expect(lookup.parsedDive!['diveComputerSerial'], ' AB12 ');
    });

    test('the stored UUID picks its copy after a clock repair', () async {
      // The dive was moved two hours by a clock repair, so both copies sit
      // a whole number of hours from it; the UUID still names one.
      await seedDive('d1', sourceUuid: 'uuid-b');
      final fileTime = when.subtract(const Duration(hours: 2));

      final lookup = await finder([
        parsedAt(fileTime, uuid: 'uuid-a'),
        parsedAt(fileTime, uuid: 'uuid-b'),
      ]).find('d1');

      expect(lookup.parsedDive!['sourceUuid'], 'uuid-b');
      expect(lookup.clockShift, const Duration(hours: 2));
    });

    test('a UUID no copy carries falls back to the serial', () async {
      await seedDive('d1', sourceUuid: 'uuid-gone', computerSerial: 'SN-2');

      final lookup = await finder([
        parsedAt(when, serial: 'SN-1'),
        parsedAt(when, serial: 'SN-2'),
      ]).find('d1');

      expect(lookup.parsedDive!['diveComputerSerial'], 'SN-2');
    });

    test('copies nothing tells apart are ambiguousCopy', () async {
      await seedDive('d1');

      final lookup = await finder([
        {...parsedAt(when), 'avgDepth': 11.0},
        parsedAt(when),
      ]).find('d1');

      expect(lookup.failure, DiveResyncFailure.ambiguousCopy);
      expect(lookup.parsedDive, isNull);
    });

    test('copies sharing the stored UUID are ambiguousCopy', () async {
      await seedDive('d1', sourceUuid: 'uuid-a', computerSerial: 'SN-1');

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-a', serial: 'SN-1'),
        parsedAt(when, uuid: 'uuid-a', serial: 'SN-1'),
      ]).find('d1');

      expect(lookup.failure, DiveResyncFailure.ambiguousCopy);
    });

    test('a closer copy still wins over a weaker match', () async {
      // Only a tie is ambiguous: a copy the scorer ranks higher is still the
      // dive, as before.
      await seedDive('d1');

      final lookup = await finder([
        parsedAt(when.add(const Duration(minutes: 8))),
        parsedAt(when),
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.parsedDive!['dateTime'], when);
    });

    test('a matching UUID never makes a different dive match', () async {
      await seedDive('d1', sourceUuid: 'uuid-a');

      final lookup = await finder([
        parsedAt(when.add(const Duration(days: 3)), uuid: 'uuid-a'),
      ]).find('d1');

      expect(lookup.failure, DiveResyncFailure.noMatchingDive);
    });

    test('findMany leaves an ambiguous copy out', () async {
      await seedDive('d1');

      final found = await finder([
        parsedAt(when),
        parsedAt(when),
      ]).findMany(['d1']);

      expect(found, isEmpty);
    });
  });

  test('findMany parses a shared file once and skips dives it cannot '
      'find', () async {
    final second = when.add(const Duration(days: 1));
    await seedDive('d1');
    await seedDive('d2', dateTime: second);
    await seedDive('d3', importedFileId: null);
    final parser = _CountingParser(
      ImportPayload(
        entities: {
          ImportEntityType.dives: [parsedAt(when), parsedAt(second)],
        },
      ),
    );

    final found = await finder(
      const [],
      parser: parser,
    ).findMany(['d1', 'd2', 'd3']);

    expect(parser.parses, 1);
    expect(found.keys, unorderedEquals(['d1', 'd2']));
    expect(found['d2']!['dateTime'], second);
  });

  test(
    'a stored diver key picks that diver\'s copy of a shared dive',
    () async {
      await seedDive('d1', diverKey: 'b');

      final lookup = await finder([
        {...parsedAt(when, diverKey: 'a'), 'maxDepth': 30.0},
        parsedAt(when, diverKey: 'b'),
      ]).find('d1');

      expect(lookup.parsedDive![SourceDiver.mapKey], 'b');
    },
  );

  test('findMany skips the dives of a file that fails to parse, parsing it '
      'once', () async {
    await seedDive('d1');
    await seedDive('d2', dateTime: when.add(const Duration(days: 1)));
    final parser = _ThrowingParser();

    final found = await StoredSourceDiveFinder(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => parser,
    ).findMany(['d1', 'd2']);

    expect(found, isEmpty);
    expect(parser.parses, 1);
  });

  test('findMany looks up every dive and source in two queries', () async {
    final days = [for (var i = 0; i < 3; i++) when.add(Duration(days: i))];
    for (final (i, at) in days.indexed) {
      await seedDive('d$i', dateTime: at);
    }
    final parser = _CountingParser(
      ImportPayload(
        entities: {
          ImportEntityType.dives: [for (final at in days) parsedAt(at)],
        },
      ),
    );
    counter.selects = 0;

    final found = await finder(
      const [],
      parser: parser,
    ).findMany(['d0', 'd1', 'd2']);

    expect(found.keys, unorderedEquals(['d0', 'd1', 'd2']));
    expect(counter.selects, 2);
  });

  test('findMany skips a dive it cannot look up at all', () async {
    final closed = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    await closed.close();

    final found = await StoredSourceDiveFinder(
      db: closed,
      importedFiles: _FakeImportedFiles(const {}),
      parserFor: (_) => throw StateError('must not be called'),
    ).findMany(['d1']);

    expect(found, isEmpty);
  });

  // A dive whose start was corrected after import (issue #5523): by hand,
  // or by a whole-hour clock repair that moves the dive and its primary
  // source's window together.
  group('a corrected start', () {
    test('a hand-edited start still matches on the source\'s recorded start, '
        'with no clock shift', () async {
      await seedDive(
        'd1',
        dateTime: when.add(const Duration(hours: 3, minutes: 20)),
        sourceEntryTime: when,
      );

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.clockShift, Duration.zero);
      expect(lookup.parsedDive!['dateTime'], when);
      expect(lookup.startSetByHand, isTrue);
    });

    test('a start nudged by hand within the match window is still the '
        'diver\'s', () async {
      await seedDive(
        'd1',
        dateTime: when.add(const Duration(minutes: 8)),
        sourceEntryTime: when,
      );

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.startSetByHand, isTrue);
    });

    test('the recorded start is compared with the file\'s entry time, the '
        'value an import records it from', () async {
      final entry = when.subtract(const Duration(minutes: 20));
      await seedDive(
        'd1',
        dateTime: when.add(const Duration(hours: 3, minutes: 20)),
        sourceEntryTime: entry,
      );

      final lookup = await finder([
        {...parsedAt(when), 'entryTime': entry},
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.startSetByHand, isTrue);
    });

    test('an unmoved dive is never set by hand when a parser fix moves only '
        'the file\'s start', () async {
      // The app's UDDF records an entry time ahead of the start; the
      // source's start is that entry time.
      final entry = when.subtract(const Duration(minutes: 1));
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'd1',
              diveDateTime: when.millisecondsSinceEpoch,
              entryTime: Value(entry.millisecondsSinceEpoch),
              maxDepth: const Value(18.0),
              bottomTime: const Value(40 * 60),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-d1',
              diveId: 'd1',
              isPrimary: const Value(true),
              importedAt: when,
              createdAt: when,
              sourceFileFormat: const Value('uddf'),
              importedFileId: const Value('file-uddf'),
              entryTime: Value(entry),
            ),
          );

      final lookup = await finder([
        {...parsedAt(when.add(const Duration(minutes: 8))), 'entryTime': entry},
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.startSetByHand, isFalse);
    });

    test('a whole-hour clock repair matches, and the file\'s times move onto '
        'the corrected clock', () async {
      final corrected = when.add(const Duration(hours: 2));
      await seedDive('d1', dateTime: corrected, sourceEntryTime: corrected);

      final lookup = await finder([
        parsedAt(when.add(const Duration(days: 3))),
        {
          ...parsedAt(when),
          'entryTime': when,
          'exitTime': when.add(const Duration(minutes: 41)),
        },
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.clockShift, const Duration(hours: 2));
      expect(lookup.startSetByHand, isFalse);
      // The parse as the file reads it, untouched.
      expect(lookup.parsedDive!['dateTime'], when);
      final onDiveClock = lookup.parsedDiveOnDiveClock!;
      expect(onDiveClock['dateTime'], corrected);
      expect(onDiveClock['entryTime'], corrected);
      expect(
        onDiveClock['exitTime'],
        corrected.add(const Duration(minutes: 41)),
      );
      expect(onDiveClock['maxDepth'], 18.2);
    });

    test('after a whole-hour repair, the file\'s next dive at the corrected '
        'start is not taken for this one when the file still holds its '
        'UUID', () async {
      // A computer three hours off on a liveaboard with dives three hours
      // apart: the repair moves dive 1 onto the time the file gives dive 2.
      final corrected = when.add(const Duration(hours: 3));
      await seedDive(
        'd1',
        dateTime: corrected,
        sourceEntryTime: corrected,
        sourceUuid: 'uuid-1',
      );

      final lookup = await finder([
        parsedAt(when, uuid: 'uuid-1'),
        parsedAt(corrected, uuid: 'uuid-2'),
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.parsedDive!['sourceUuid'], 'uuid-1');
      expect(lookup.clockShift, const Duration(hours: 3));
    });

    test('a repair backwards matches too', () async {
      final corrected = when.subtract(const Duration(hours: 10));
      await seedDive('d1', dateTime: corrected, sourceEntryTime: corrected);

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.clockShift, const Duration(hours: -10));
      expect(lookup.parsedDiveOnDiveClock!['dateTime'], corrected);
    });

    test('an offset that is not whole hours is noMatchingDive', () async {
      await seedDive(
        'd1',
        dateTime: when.add(const Duration(hours: 2, minutes: 30)),
      );

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.failure, DiveResyncFailure.noMatchingDive);
    });

    test('an offset beyond any clock error is noMatchingDive', () async {
      await seedDive('d1', dateTime: when.add(const Duration(hours: 27)));

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.failure, DiveResyncFailure.noMatchingDive);
    });

    test('two file dives each a whole number of hours away is '
        'noMatchingDive, not a guess', () async {
      await seedDive('d1', dateTime: when.add(const Duration(hours: 2)));

      final lookup = await finder([
        parsedAt(when),
        parsedAt(when.add(const Duration(hours: 5))),
      ]).find('d1');

      expect(lookup.failure, DiveResyncFailure.noMatchingDive);
    });

    test('two divers matching a whole number of hours away with no stored '
        'key is ambiguousDiver', () async {
      await seedDive('d1', dateTime: when.add(const Duration(hours: 2)));

      final lookup = await finder([
        parsedAt(when, diverKey: 'a'),
        parsedAt(when, diverKey: 'b'),
      ]).find('d1');

      expect(lookup.failure, DiveResyncFailure.ambiguousDiver);
    });

    test('the stored diver key picks its copy a whole number of hours '
        'away', () async {
      await seedDive(
        'd1',
        dateTime: when.add(const Duration(hours: 2)),
        diverKey: 'b',
      );

      final lookup = await finder([
        parsedAt(when, diverKey: 'a'),
        parsedAt(when, diverKey: 'b'),
      ]).find('d1');

      expect(lookup.failure, isNull);
      expect(lookup.parsedDive![SourceDiver.mapKey], 'b');
    });

    test('a dive on the file\'s clock is never shifted', () async {
      await seedDive('d1', dateTime: when.add(const Duration(minutes: 3)));

      final lookup = await finder([parsedAt(when)]).find('d1');

      expect(lookup.clockShift, Duration.zero);
      expect(lookup.parsedDiveOnDiveClock!['dateTime'], when);
      expect(lookup.startSetByHand, isFalse);
    });
  });

  group('parses the stored file with the options the import built '
      '(issue #5521)', () {
    // A Ratio file carries the computer model, serial and dive number only in
    // its name, so a parse without the name loses them.
    const ratioName = 'IX3M_2_PRO_012345-dive_16-19880819_165840.xml';
    final ratioBytes = Uint8List.fromList(
      '<?xml version="1.0"?><diveSegment><segmentHeader/></diveSegment>'
          .codeUnits,
    );

    StoredSourceDiveFinder recordingFinder(
      _RecordingParser parser, {
      Uint8List? bytes,
      String? storedName,
    }) => StoredSourceDiveFinder(
      db: db,
      importedFiles: _FakeImportedFiles(
        {'file-uddf': bytes ?? ratioBytes},
        names: {'file-uddf': ?storedName},
      ),
      parserFor: (_) => parser,
    );

    _RecordingParser parserOf(List<Map<String, dynamic>> dives) =>
        _RecordingParser(
          ImportPayload(entities: {ImportEntityType.dives: dives}),
        );

    test('names the file as this dive was imported, with its format and '
        'the source app the import detected', () async {
      await seedDive(
        'd1',
        sourceFileFormat: 'ratioXml',
        sourceFileName: ratioName,
      );
      final parser = parserOf([parsedAt(when)]);

      final lookup = await recordingFinder(
        parser,
        storedName: 'renamed-later.xml',
      ).find('d1');

      expect(lookup.failure, isNull);
      expect(parser.options, [
        const ImportOptions(
          sourceApp: SourceApp.ratio,
          format: ImportFormat.ratioXml,
          fileName: ratioName,
        ),
      ]);
    });

    test('falls back to the stored file\'s own name when the source has '
        'none', () async {
      await seedDive('d1', sourceFileFormat: 'ratioXml');
      final parser = parserOf([parsedAt(when)]);

      await recordingFinder(parser, storedName: ratioName).find('d1');

      expect(parser.options.single?.fileName, ratioName);
    });

    test('a file the detector cannot place parses as a generic source, in '
        'the stored format', () async {
      await seedDive('d1', sourceFileName: 'logbook.uddf');
      final parser = parserOf([parsedAt(when)]);

      await recordingFinder(parser, bytes: Uint8List(0)).find('d1');

      expect(
        parser.options.single,
        const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.uddf,
          fileName: 'logbook.uddf',
        ),
      );
    });

    test('findMany parses a shared file once per name it was imported '
        'under', () async {
      final second = when.add(const Duration(days: 1));
      final third = when.add(const Duration(days: 2));
      await seedDive(
        'd1',
        sourceFileFormat: 'ratioXml',
        sourceFileName: 'a.xml',
      );
      await seedDive(
        'd2',
        dateTime: second,
        sourceFileFormat: 'ratioXml',
        sourceFileName: 'b.xml',
      );
      await seedDive(
        'd3',
        dateTime: third,
        sourceFileFormat: 'ratioXml',
        sourceFileName: 'a.xml',
      );
      final parser = parserOf([
        parsedAt(when),
        parsedAt(second),
        parsedAt(third),
      ]);

      final found = await recordingFinder(parser).findMany(['d1', 'd2', 'd3']);

      expect(found.keys, unorderedEquals(['d1', 'd2', 'd3']));
      expect(
        parser.options.map((o) => o?.fileName),
        unorderedEquals(['a.xml', 'b.xml']),
      );
    });
  });
}
