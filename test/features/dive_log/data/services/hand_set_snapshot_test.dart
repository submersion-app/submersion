import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_snapshot.dart';

import '../../../../helpers/test_database.dart';

/// Values the diver corrected before hand-set marks existed, read off the
/// source snapshot (issue #5528).
void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  final start = DateTime.utc(2026, 3, 1, 9);

  /// A dive as the source recorded it: 30 m, 15 m average, 50 minutes,
  /// 24 degrees, GF 30/70 on ZHL-16C.
  Future<Dive> insertDive({String? handSetFields}) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: start.millisecondsSinceEpoch,
            entryTime: Value(start.millisecondsSinceEpoch),
            exitTime: Value(start.millisecondsSinceEpoch + 3000 * 1000),
            runtime: const Value(3000),
            maxDepth: const Value(30),
            avgDepth: const Value(15),
            waterTemp: const Value(24),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            decoAlgorithm: const Value('ZHL-16C'),
            handSetFields: Value(handSetFields),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return (db.select(db.dives)..where((t) => t.id.equals('d1'))).getSingle();
  }

  Future<DiveDataSourcesData> insertSource({bool isPrimary = true}) async {
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 's1',
            diveId: 'd1',
            isPrimary: Value(isPrimary),
            maxDepth: const Value(30),
            avgDepth: const Value(15),
            duration: const Value(3000),
            waterTemp: const Value(24),
            entryTime: Value(start),
            exitTime: Value(start.add(const Duration(seconds: 3000))),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            decoAlgorithm: const Value('ZHL-16C'),
            importedAt: start,
            createdAt: start,
          ),
        );
    return (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('s1'))).getSingle();
  }

  group('correctedBeforeMarks', () {
    test('names nothing on a dive as its source recorded it', () async {
      final dive = await insertDive();
      final source = await insertSource();

      expect(correctedBeforeMarks(dive, source), isEmpty);
    });

    test('names nothing without a source', () async {
      final dive = await insertDive();

      expect(
        correctedBeforeMarks(dive.copyWith(maxDepth: const Value(28)), null),
        isEmpty,
      );
    });

    test('names each field whose value moved off the snapshot', () async {
      final dive = await insertDive();
      final source = await insertSource();
      final corrected = dive.copyWith(
        maxDepth: const Value(28.4),
        avgDepth: const Value(14),
        runtime: const Value(3300),
        entryTime: Value(start.millisecondsSinceEpoch + 3600 * 1000),
        diveDateTime: start.millisecondsSinceEpoch + 3600 * 1000,
        exitTime: Value(start.millisecondsSinceEpoch + 7200 * 1000),
        waterTemp: const Value(22),
        gradientFactorLow: const Value(40),
        gradientFactorHigh: const Value(85),
        decoAlgorithm: const Value('VPM-B'),
      );

      expect(correctedBeforeMarks(corrected, source), {
        HandSetField.maxDepth,
        HandSetField.avgDepth,
        HandSetField.runtime,
        HandSetField.entryTime,
        HandSetField.exitTime,
        HandSetField.waterTemp,
        HandSetField.gradientFactorLow,
        HandSetField.gradientFactorHigh,
        HandSetField.decoAlgorithm,
      });
    });

    test('takes no unit round trip for a correction', () async {
      final dive = await insertDive();
      final source = await insertSource();
      // 30 m read in feet and written back to the nearest foot, 24 degrees
      // to the nearest Fahrenheit degree, the times to the minute.
      final roundTripped = dive.copyWith(
        maxDepth: const Value(29.87),
        waterTemp: const Value(23.89),
        runtime: const Value(3000 - 59),
        entryTime: Value(start.millisecondsSinceEpoch + 59 * 1000),
        diveDateTime: start.millisecondsSinceEpoch + 59 * 1000,
      );

      expect(correctedBeforeMarks(roundTripped, source), isEmpty);
    });

    test('reads nothing into a value only one side has', () async {
      final dive = await insertDive();
      final source = await insertSource();
      final cleared = dive.copyWith(
        avgDepth: const Value(null),
        gradientFactorLow: const Value(null),
      );
      final unrecorded = source.copyWith(
        waterTemp: const Value(null),
        decoAlgorithm: const Value(null),
      );

      expect(correctedBeforeMarks(cleared, source), isEmpty);
      expect(
        correctedBeforeMarks(
          dive.copyWith(
            waterTemp: const Value(20),
            decoAlgorithm: const Value('VPM-B'),
          ),
          unrecorded,
        ),
        isEmpty,
      );
    });

    test('reads no depth a live profile edit gave the dive', () async {
      final dive = await insertDive();
      final source = await insertSource();
      final edited = dive.copyWith(
        maxDepth: const Value(20),
        avgDepth: const Value(10),
        waterTemp: const Value(20),
      );

      expect(correctedBeforeMarks(edited, source, depthsFromEdit: true), {
        HandSetField.waterTemp,
      });
    });

    test('reads no start or end against a source re-based onto the '
        'dive\'s timeline', () async {
      final dive = await insertDive();
      final source = (await insertSource()).copyWith(
        timeOffsetSeconds: const Value(-600),
        entryTime: Value(start.add(const Duration(minutes: 10))),
        exitTime: Value(start.add(const Duration(seconds: 3600))),
      );

      expect(correctedBeforeMarks(dive, source), isEmpty);
    });

    test('names no field the snapshot does not record', () async {
      final dive = await insertDive();
      final source = await insertSource();
      final corrected = dive.copyWith(
        bottomTime: const Value(1200),
        diveMode: 'ccr',
        decoConservatism: const Value(2),
        diluentO2: const Value(21),
      );

      expect(correctedBeforeMarks(corrected, source), isEmpty);
    });
  });

  group('keepHandSetFields with the source snapshot', () {
    test('keeps an unmarked correction and lists it', () async {
      final dive = (await insertDive()).copyWith(maxDepth: const Value(28));
      final source = await insertSource();

      final result = keepHandSetFields(
        const DivesCompanion(maxDepth: Value(31), waterTemp: Value(18)),
        dive,
        source: source,
      );

      expect(result.companion.maxDepth.present, isFalse);
      expect(result.companion.waterTemp, const Value<double?>(18));
      expect(result.companion.handSetFields.present, isFalse);
      expect(
        [for (final c in result.kept) (c.field, c.storedValue, c.parsedValue)],
        [(HandSetField.maxDepth, 28.0, 31.0)],
      );
    });

    test('takes the parse where the diver chose it, writing no mark', () async {
      final dive = (await insertDive()).copyWith(maxDepth: const Value(28));
      final source = await insertSource();

      final result = keepHandSetFields(
        const DivesCompanion(maxDepth: Value(31)),
        dive,
        source: source,
        replace: const [
          HandSetChange(
            field: HandSetField.maxDepth,
            storedValue: 28.0,
            parsedValue: 31.0,
          ),
        ],
      );

      expect(result.companion.maxDepth, const Value<double?>(31));
      expect(result.companion.handSetFields.present, isFalse);
      expect(result.kept, isEmpty);
    });

    test('moves an exit that followed a corrected start with the kept start '
        'and the parse\'s runtime', () async {
      final shifted = start.millisecondsSinceEpoch + 3600 * 1000;
      final dive = (await insertDive()).copyWith(
        entryTime: Value(shifted),
        diveDateTime: shifted,
        exitTime: Value(shifted + 3000 * 1000),
      );
      final source = await insertSource();

      final result = keepHandSetFields(
        DivesCompanion(
          entryTime: Value(start.millisecondsSinceEpoch),
          diveDateTime: Value(start.millisecondsSinceEpoch),
          runtime: const Value(3100),
          exitTime: Value(start.millisecondsSinceEpoch + 3100 * 1000),
        ),
        dive,
        source: source,
      );

      expect(result.companion.entryTime.present, isFalse);
      expect(result.companion.runtime, const Value<int?>(3100));
      expect(result.companion.exitTime, Value<int?>(shifted + 3100 * 1000));
      expect([for (final c in result.kept) c.field], [HandSetField.entryTime]);
    });
  });

  group('hasUnmarkedCorrections', () {
    test('reads the primary source', () async {
      await insertDive();
      await insertSource();
      expect(await hasUnmarkedCorrections(db, 'd1'), isFalse);

      await db.customStatement('UPDATE dives SET max_depth = 28');
      expect(await hasUnmarkedCorrections(db, 'd1'), isTrue);
    });

    test('is false with no primary source', () async {
      await insertDive();
      await insertSource(isPrimary: false);
      await db.customStatement('UPDATE dives SET max_depth = 28');

      expect(await hasUnmarkedCorrections(db, 'd1'), isFalse);
    });
  });
}
