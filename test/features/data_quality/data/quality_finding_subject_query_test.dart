import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/data/services/quality_finding_subject_query.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding_subjects.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late QualityFindingSubjectQuery query;
  final entry = DateTime.utc(2026, 7, 1, 10);

  setUp(() async {
    db = await setUpTestDatabase();
    query = QualityFindingSubjectQuery(db);
  });
  tearDown(tearDownTestDatabase);

  Future<void> seedComputer(
    String id, {
    String name = '',
    String? manufacturer,
    String? model,
  }) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion(
          id: Value(id),
          name: Value(name),
          manufacturer: Value(manufacturer),
          model: Value(model),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  Future<void> seedSource(
    String id, {
    String? computerId,
    String? computerModel,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: Value(id),
          diveId: const Value('d1'),
          computerId: Value(computerId),
          computerModel: Value(computerModel),
          importedAt: Value(entry),
          createdAt: Value(entry),
        ),
      );

  group('sourceLabels', () {
    setUp(() async {
      await DiveRepository().createDive(
        domain.Dive(id: 'd1', dateTime: entry, entryTime: entry),
      );
    });

    test('prefers the saved computer, then its make and model, then the '
        'recorded model', () async {
      await seedComputer('named', name: 'My Perdix');
      await seedComputer('unnamed', manufacturer: 'Suunto', model: 'EON Core');
      await seedSource('a', computerId: 'named', computerModel: 'Perdix 2');
      await seedSource('b', computerId: 'unnamed', computerModel: 'EON');
      await seedSource('c', computerModel: 'Perdix 2');
      await seedSource('d');
      await seedComputer('maker', manufacturer: 'Shearwater');
      await seedSource('e', computerId: 'maker', computerModel: 'Perdix 2');

      final labels = await query.sourceLabels([
        'a',
        'b',
        'c',
        'd',
        'e',
        'missing',
      ]);

      expect(labels, {
        'a': 'My Perdix',
        'b': 'Suunto EON Core',
        'c': 'Perdix 2',
        // As DiveComputer.displayName names a computer with a maker alone.
        'e': 'Shearwater',
      });
    });

    test('an empty id list reads nothing', () async {
      expect(await query.sourceLabels(const []), isEmpty);
    });

    // The inbox re-reads on this tick, so a renamed computer relabels the
    // open cards once the write settles.
    test('a computer rename ticks the change stream', () async {
      await seedComputer('c1', name: 'Old');
      await seedSource('a', computerId: 'c1');
      expect(await query.sourceLabels(['a']), {'a': 'Old'});

      final tick = query.watchChanges().first;
      await (db.update(db.diveComputers)..where((t) => t.id.equals('c1')))
          .write(const DiveComputersCompanion(name: Value('New')));
      await tick.timeout(const Duration(seconds: 5));

      expect(await query.sourceLabels(['a']), {'a': 'New'});
    });
  });

  group('tanks', () {
    test('numbers tanks by their order within their own dive', () async {
      await DiveRepository().createDive(
        domain.Dive(
          id: 'd1',
          dateTime: entry,
          entryTime: entry,
          tanks: const [
            domain.DiveTank(id: 'back', order: 0),
            domain.DiveTank(id: 'stage', order: 1, name: 'Stage'),
            domain.DiveTank(id: 'deco', order: 2),
          ],
        ),
      );
      await DiveRepository().createDive(
        domain.Dive(
          id: 'd2',
          dateTime: entry.add(const Duration(hours: 3)),
          entryTime: entry.add(const Duration(hours: 3)),
          tanks: const [domain.DiveTank(id: 'other', order: 0)],
        ),
      );

      final tanks = await query.tanks(['deco', 'stage', 'other', 'missing']);

      expect(tanks, {
        'stage': const QualityTankRef(number: 2, name: 'Stage'),
        'deco': const QualityTankRef(number: 3),
        'other': const QualityTankRef(number: 1),
      });
    });

    // The dive's screens sort by tank order alone, leaving equal orders in
    // table order; an id tie-break would number them differently.
    test('numbers tanks in gas order, counting the ones no finding names '
        '(issue #5806)', () async {
      await DiveRepository().createDive(
        domain.Dive(
          id: 'd1',
          dateTime: entry,
          entryTime: entry,
          diveMode: DiveMode.ccr,
          tanks: const [
            domain.DiveTank(id: 'ean50', gasMix: domain.GasMix(o2: 50)),
            domain.DiveTank(
              id: 'trimix',
              gasMix: domain.GasMix(o2: 18, he: 45),
              order: 1,
            ),
            domain.DiveTank(id: 'dil', role: TankRole.diluent, order: 2),
          ],
        ),
      );

      expect(await query.tanks(['ean50', 'dil']), {
        'dil': const QualityTankRef(number: 1),
        'ean50': const QualityTankRef(number: 3),
      });
    });

    test('equal tank orders keep the order the tanks were stored in', () async {
      await DiveRepository().createDive(
        domain.Dive(
          id: 'd1',
          dateTime: entry,
          entryTime: entry,
          tanks: const [
            domain.DiveTank(id: 'zz-first', order: 0),
            domain.DiveTank(id: 'aa-second', order: 0),
          ],
        ),
      );

      final tanks = await query.tanks(['aa-second', 'zz-first']);

      expect(tanks['zz-first']!.number, 1);
      expect(tanks['aa-second']!.number, 2);
    });

    test('an empty id list reads nothing', () async {
      expect(await query.tanks(const []), isEmpty);
    });
  });
}
