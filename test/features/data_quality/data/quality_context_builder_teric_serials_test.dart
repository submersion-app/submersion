import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_context_builder.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../helpers/test_database.dart';
import '../../dive_computer/domain/services/teric_log_fixture.dart';

/// The context carries, per Teric on the dive, which stored serials its
/// download says are reversed (issue #5782).
void main() {
  late DiveRepository diveRepo;
  late QualityContextBuilder builder;

  setUp(() async {
    await setUpTestDatabase();
    diveRepo = DiveRepository();
    builder = QualityContextBuilder();
  });
  tearDown(tearDownTestDatabase);

  Future<void> addSource({
    required String id,
    required String diveId,
    String? computerModel,
    String? descriptorProduct,
    Uint8List? raw,
  }) async {
    final db = DatabaseService.instance.database;
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: id,
            diveId: diveId,
            isPrimary: const Value(true),
            computerModel: Value(computerModel),
            descriptorProduct: Value(descriptorProduct),
            rawData: Value(raw),
            importedAt: DateTime.utc(2026, 6, 1),
            createdAt: DateTime.utc(2026, 6, 1),
          ),
        );
  }

  Future<void> addDive(String id) => diveRepo.createDive(
    domain.Dive(
      id: id,
      dateTime: DateTime.utc(2026, 6, 1),
      tanks: [domain.DiveTank(id: 't-$id', transmitterSerial: '770718')],
    ),
  );

  test('a stored Teric download of log version 16 or newer gives its '
      'reversed serials, keyed by its source', () async {
    await addDive('d1');
    await addSource(
      id: 's1',
      diveId: 'd1',
      computerModel: 'Teric',
      raw: tericTestLog(logVersion: 17),
    );

    final ctx = (await builder.buildAll(['d1'])).single;

    final download = ctx.tericSerialCorrections['s1']!;
    expect(download.corrections, {'770718': '180777', '830122': '220183'});
    expect(download.computerId, isNull);
    expect(download.isPrimary, isTrue);
  });

  test(
    'the descriptor product names the Teric when the model does not',
    () async {
      await addDive('d1');
      await addSource(
        id: 's1',
        diveId: 'd1',
        computerModel: 'Shearwater',
        descriptorProduct: 'Teric',
        raw: tericTestLog(logVersion: 16),
      );

      final ctx = (await builder.buildAll(['d1'])).single;
      expect(
        ctx.tericSerialCorrections['s1']!.corrections,
        containsPair('770718', '180777'),
      );
    },
  );

  test(
    'another computer, an older Teric log or no raw bytes give nothing',
    () async {
      await addDive('perdix');
      await addSource(
        id: 's-perdix',
        diveId: 'perdix',
        computerModel: 'Perdix 2',
        // Even bytes claiming a Teric are not read off a Perdix source.
        raw: tericTestLog(logVersion: 17),
      );
      await addDive('old');
      await addSource(
        id: 's-old',
        diveId: 'old',
        computerModel: 'Teric',
        raw: tericTestLog(logVersion: 15),
      );
      await addDive('noraw');
      await addSource(id: 's-noraw', diveId: 'noraw', computerModel: 'Teric');

      final contexts = await builder.buildAll(['perdix', 'old', 'noraw']);
      for (final ctx in contexts) {
        expect(ctx.tericSerialCorrections, isEmpty, reason: ctx.dive.id);
      }
    },
  );
}
