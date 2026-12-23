import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A log kept from a MacDive import names its computer by a display name
/// only (issue #4165). libdivecomputer lists some names twice, for computers
/// that write different layouts, and reads the wrong one without complaint.
void main() {
  late AppDatabase db;
  late ReparseBatchService batch;
  final now = DateTime.utc(2026, 1, 15, 10);

  setUp(() async {
    db = createTestDatabase();
    batch = ReparseBatchService(ReparseService(db: db));
    await insertDiver(db, 'diver-1');
    await insertDive(db, 'd1', diverId: 'diver-1');
  });

  tearDown(() => db.close());

  Future<void> addSource({
    String? fileFormat = 'macdiveSqlite',
    String vendor = 'Uwatec',
    String product = 'Aladin 2G',
    int model = 0x13,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: const Value('s1'),
          diveId: const Value('d1'),
          isPrimary: const Value(true),
          sourceFileFormat: Value(fileFormat),
          rawData: Value(Uint8List.fromList([1, 2, 3])),
          descriptorVendor: Value(vendor),
          descriptorProduct: Value(product),
          descriptorModel: Value(model),
          maxDepth: const Value(18),
          duration: const Value(2400),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );

  Future<DiveDataSourcesData> source() => (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals('s1'))).getSingle();

  pigeon.ParsedDive parsed(double depth) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 1,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: depth,
    avgDepthMeters: depth / 2,
    durationSeconds: 2400,
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
      pigeon.ProfileSample(timeSeconds: 1200, depthMeters: depth),
      pigeon.ProfileSample(timeSeconds: 2400, depthMeters: 0),
    ],
    tanks: const [],
    gasMixes: const [],
    events: const [],
  );

  test('the twin computer that reads the log is found and recorded', () async {
    await addSource();
    final tried = <int>[];

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(model == 0x15 ? 18.4 : 900);
      },
    );

    expect(result.succeeded, 1);
    expect(tried, [0x13, 0x15]);
    expect((await source()).maxDepth, 18.4);
    expect((await source()).descriptorModel, 0x15);
  });

  test('a twin that cannot read the log does not end the search', () async {
    await addSource();

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async =>
          model == 0x15 ? parsed(18.4) : throw Exception('bad header'),
    );

    expect(result.succeeded, 1);
    expect((await source()).descriptorModel, 0x15);
  });

  test('the model on record is asked first', () async {
    await addSource(model: 0x15);
    final tried = <int>[];

    await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(18.4);
      },
    );

    expect(tried, [0x15]);
  });

  test('a profile that cannot be this dive leaves it unchanged', () async {
    await addSource(vendor: 'Suunto', product: 'EON Steel', model: 0);

    final result = await batch.run([
      'd1',
    ], parseFn: (vendor, product, model, raw) async => parsed(900));

    expect(result.succeeded, 0);
    expect(result.failures.single.error, contains('does not fit'));
    expect((await source()).maxDepth, 18);
    expect((await source()).lastParsedAt, isNull);
  });

  test('a log no twin can read reports what the first one said', () async {
    await addSource();

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async =>
          throw Exception('model $model'),
    );

    expect(result.failures.single.error, contains('model 19'));
  });

  test("a download's own computer is taken at its word", () async {
    await addSource(fileFormat: null);
    final tried = <int>[];

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(120);
      },
    );

    expect(result.succeeded, 1);
    expect(tried, [0x13]);
    expect((await source()).maxDepth, 120);
  });
}
