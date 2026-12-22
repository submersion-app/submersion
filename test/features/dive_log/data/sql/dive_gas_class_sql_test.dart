import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/sql/dive_gas_class_sql.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// `diveGasClassSql` gives a dive the class `DiveGasClass.of` gives it
/// (issue #5510).
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  var n = 0;

  /// Inserts a dive in [mode] with [tanks] as (stored role, o2, he) and
  /// returns its id.
  Future<String> dive(
    List<(String, double, double)> tanks, {
    String mode = 'oc',
  }) async {
    final id = 'd${n++}';
    final now = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            diveMode: Value(mode),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    var i = 0;
    for (final (role, o2, he) in tanks) {
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion(
              id: Value('$id-$i'),
              diveId: Value(id),
              tankRole: Value(role),
              o2Percent: Value(o2),
              hePercent: Value(he),
              tankOrder: Value(i++),
            ),
          );
    }
    return id;
  }

  Future<String?> sqlClass(String id) async {
    final row = await db
        .customSelect(
          'SELECT ${diveGasClassSql('d')} AS c FROM dives d WHERE d.id = ?',
          variables: [Variable(id)],
        )
        .getSingle();
    return row.read<String?>('c');
  }

  /// The Dart twin over the same rows, read back as the app reads them.
  String? dartClass(List<(String, double, double)> tanks, String mode) =>
      DiveGasClass.of([
        for (final (i, (role, o2, he)) in tanks.indexed)
          domain.DiveTank(
            id: '$i',
            role: TankRole.fromName(role),
            gasMix: domain.GasMix(o2: o2, he: he),
          ),
      ], diveMode: DiveMode.values.byName(mode))?.name;

  final cases = <String, (List<(String, double, double)>, String, String?)>{
    'air back gas with EAN50 deco': (
      [('backGas', 21, 0), ('deco', 50, 0)],
      'oc',
      'air',
    ),
    '21/35 with EAN50 and oxygen': (
      [('backGas', 21, 35), ('deco', 50, 0), ('deco', 100, 0)],
      'oc',
      'trimix',
    ),
    'EAN32 back gas': ([('backGas', 32, 0)], 'oc', 'nitrox'),
    '22 percent': ([('backGas', 22, 0)], 'oc', 'air'),
    '22.1 percent': ([('backGas', 22.1, 0)], 'oc', 'nitrox'),
    'sidemount air and EAN32': (
      [('sidemountLeft', 21, 0), ('sidemountRight', 32, 0)],
      'oc',
      'nitrox',
    ),
    'twin set EAN32': ([('twinSet', 32, 0)], 'oc', 'nitrox'),
    'a stage only': ([('stage', 32, 0)], 'oc', 'nitrox'),
    'an oxygen supply only': ([('oxygenSupply', 100, 0)], 'oc', null),
    'a suit inflation bottle only': ([('suitInflation', 0, 0)], 'oc', null),
    'no cylinders': ([], 'oc', null),
    'an empty role is back gas': (
      [('', 32, 0), ('deco', 21, 0)],
      'oc',
      'nitrox',
    ),
    "a newer app's role is back gas": (
      [('futureRole', 32, 0), ('stage', 21, 35)],
      'oc',
      'nitrox',
    ),
    'CCR untagged air diluent and oxygen': (
      [('backGas', 21, 0), ('backGas', 100, 0)],
      'ccr',
      'air',
    ),
    'CCR trimix diluent, oxygen and EAN50 bailout': (
      [('diluent', 10, 50), ('oxygenSupply', 100, 0), ('bailout', 50, 0)],
      'ccr',
      'trimix',
    ),
    'CCR twin set and untagged oxygen, no diluent': (
      [('twinSet', 32, 0), ('backGas', 100, 0)],
      'ccr',
      'nitrox',
    ),
    'CCR untagged oxygen only': ([('backGas', 100, 0)], 'ccr', null),
    // SCR and gauge dives read their cylinders as open circuit does.
    'SCR EAN40 supply with an air bailout': (
      [('backGas', 40, 0), ('bailout', 21, 0)],
      'scr',
      'nitrox',
    ),
    'gauge air back gas with EAN50 deco': (
      [('backGas', 21, 0), ('deco', 50, 0)],
      'gauge',
      'air',
    ),
    // A newer app's role on a CCR dive reads as an untagged cylinder.
    "CCR newer app's role at 100% is the oxygen supply": (
      [('futureRole', 100, 0), ('diluent', 21, 0)],
      'ccr',
      'air',
    ),
  };

  for (final MapEntry(key: name, value: (tanks, mode, expected))
      in cases.entries) {
    test(name, () async {
      final id = await dive(tanks, mode: mode);
      expect(await sqlClass(id), expected);
      expect(dartClass(tanks, mode), expected, reason: 'the Dart twin');
    });
  }
}
