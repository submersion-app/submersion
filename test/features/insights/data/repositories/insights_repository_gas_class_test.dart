import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../../helpers/test_database.dart';

/// Insights counts each dive once, by its bottom gas (issue #5510), and the
/// Gas mix chart's Nitrox row is the dives `gas = nitrox` finds.
///
/// 4 air, 2 air with EAN50 deco, 3 EAN32, 1 sidemount EAN32 pair, 2 trimix
/// 21/35 with EAN50 and oxygen deco: Air 6, Nitrox 4, Trimix 2.
void main() {
  late AppDatabase db;
  late InsightsRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
    var n = 0;
    Future<void> dive(List<(String, double, double)> tanks) async {
      final id = 'd${n++}';
      final t = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch + n * 86400000;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diveDateTime: Value(t),
              diveMode: const Value('oc'),
              createdAt: Value(t),
              updatedAt: Value(t),
            ),
          );
      for (final (i, (role, o2, he)) in tanks.indexed) {
        await db
            .into(db.diveTanks)
            .insert(
              DiveTanksCompanion(
                id: Value('$id-$i'),
                diveId: Value(id),
                tankRole: Value(role),
                o2Percent: Value(o2),
                hePercent: Value(he),
                tankOrder: Value(i),
              ),
            );
      }
    }

    for (var i = 0; i < 4; i++) {
      await dive([('backGas', 21, 0)]);
    }
    for (var i = 0; i < 2; i++) {
      await dive([('backGas', 21, 0), ('deco', 50, 0)]);
    }
    for (var i = 0; i < 3; i++) {
      await dive([('backGas', 32, 0)]);
    }
    await dive([('sidemountLeft', 32, 0), ('sidemountRight', 32, 0)]);
    for (var i = 0; i < 2; i++) {
      await dive([('backGas', 21, 35), ('deco', 50, 0), ('deco', 100, 0)]);
    }
  });

  tearDown(tearDownTestDatabase);

  Map<String, int> counts(Iterable<({String label, int count})> rows) => {
    for (final r in rows) r.label: r.count,
  };

  test('each dive counts once, under its bottom gas', () async {
    final rows = await repository.getGasMixDistribution();
    expect(counts([for (final s in rows) (label: s.label, count: s.count)]), {
      'Air': 6,
      'Nitrox': 4,
      'Trimix': 2,
    });
    expect(rows.fold<int>(0, (sum, s) => sum + s.count), 12);
  });

  test("the Nitrox row's dives are the dives gas = nitrox finds", () async {
    final chart = await repository.getGasMixDiveIds(gasType: 'Nitrox');
    final dives = appQueryRegistry.entityFor(QuerySubject.dives);
    final q = compileQuery(
      const DiveFilterState(gasClass: DiveGasClass.nitrox).toQuery()!,
      dives,
      appQueryRegistry,
      rootAlias: 'd',
    );
    final rows = await db
        .customSelect(
          'SELECT d.id FROM dives d WHERE ${q.where}',
          variables: q.params.map((p) => Variable(p)).toList(),
        )
        .get();
    expect(chart.toSet(), rows.map((r) => r.read<String>('id')).toSet());
    expect(chart, hasLength(4));
  });

  test('a Nitrox gas chip leaves only the Nitrox row', () async {
    final rows = await repository.getGasMixDistribution(
      filter: const DiveFilterState(gasClass: DiveGasClass.nitrox),
    );
    expect(counts([for (final s in rows) (label: s.label, count: s.count)]), {
      'Nitrox': 4,
    });
  });

  test('Focus reads an air dive with a deco bottle as air', () async {
    final rows = await repository.getFocusFactorRows(
      visibilityScales: const VisibilityScales.uniform(
        VisibilityScale.tropical,
      ),
    );
    final byId = {for (final r in rows) r.diveId: r.gasClass};
    expect(byId['d4'], 'air');
    expect(byId['d10'], 'trimix');
    expect(byId.values.where((c) => c == 'nitrox'), hasLength(4));
  });
}
