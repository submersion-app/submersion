import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

import '../../../../helpers/test_database.dart';

/// What a gas switch calls its cylinder: the diver's name for it, else its
/// number on the dive page, which counts in gas order (issue #5806).
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<void> dive(String id, List<DiveTank> tanks) async {
    await repository.createDive(
      Dive(id: id, dateTime: DateTime.utc(2026, 7), tanks: tanks),
    );
    for (final (index, tank) in tanks.indexed) {
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion(
              id: Value('switch-${tank.id}'),
              diveId: Value(id),
              timestamp: Value(index * 60),
              tankId: Value(tank.id),
              createdAt: const Value(0),
            ),
          );
    }
  }

  Map<String, String> names(List<GasSwitchWithTank> switches) => {
    for (final s in switches) s.gasSwitch.tankId: s.tankName,
  };

  test('an unnamed cylinder goes by its number on the dive page', () async {
    await dive('d1', const [
      DiveTank(id: 'ean50', gasMix: GasMix(o2: 50)),
      DiveTank(id: 'named', name: 'Doubles', order: 1),
      DiveTank(id: 'lean', gasMix: GasMix(o2: 18, he: 45), order: 2),
    ]);
    await dive('d2', const [DiveTank(id: 'only')]);
    const expected = {
      'ean50': 'Cylinder 3',
      'named': 'Doubles',
      'lean': 'Cylinder 1',
    };

    expect(names(await repository.getGasSwitchesForDive('d1')), expected);
    final byDive = await repository.getGasSwitchesForDives(['d1', 'd2']);
    expect(names(byDive['d1']!), expected);
    expect(names(byDive['d2']!), {'only': 'Cylinder 1'});
  });
}
