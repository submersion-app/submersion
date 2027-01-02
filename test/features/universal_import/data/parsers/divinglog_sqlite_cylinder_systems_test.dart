import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/divinglog_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_cylinder_systems.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';

/// One additional cylinder on the `Tank` table: its O2 and System code.
typedef _ExtraTank = ({double? o2, int? system});

// Dive Log's System selector is stored as `SupplyType`: on Logbook for the
// first cylinder and on each Tank row for the others (#5279). Synthetic data,
// so the regression needs no personal logbook.
Uint8List _logbook({
  String program = 'Dive Log',
  String? primarySystem,
  double? primaryO2 = 32,
  List<_ExtraTank> extras = const [],
  String? gas,
  bool primaryInTankTable = false,
  int? primaryTankRowSystem,
  bool tankIdColumn = true,
}) {
  final dir = Directory.systemTemp.createTempSync('divinglog_systems');
  try {
    final file = File(p.join(dir.path, 'logbook.sql'));
    final db = sqlite3.open(file.path);
    try {
      db.execute('CREATE TABLE DBInfo (PrgName TEXT)');
      db.execute('INSERT INTO DBInfo VALUES (?)', [program]);
      db.execute('''
CREATE TABLE Logbook (
  ID INTEGER PRIMARY KEY, Divedate TEXT, Tanksize REAL, PresS REAL,
  PresE REAL, O2 REAL, SupplyType TEXT, Gas TEXT
)''');
      db.execute('''
CREATE TABLE Tank (
  LogID INTEGER, TankID INTEGER, Tanksize REAL, PresS REAL, PresE REAL,
  O2 REAL, SupplyType INTEGER
)''');
      db.execute('INSERT INTO Logbook VALUES (1, ?, ?, ?, ?, ?, ?, ?)', [
        '2024-06-01',
        primaryO2 == null ? null : 11,
        primaryO2 == null ? null : 200,
        primaryO2 == null ? null : 100,
        primaryO2,
        primarySystem,
        gas,
      ]);
      if (!tankIdColumn) {
        db.execute('ALTER TABLE Tank DROP COLUMN TankID');
      }
      if (primaryInTankTable) {
        db.execute('INSERT INTO Tank VALUES (1, 0, 11, 200, 100, ?, ?)', [
          primaryO2,
          primaryTankRowSystem,
        ]);
      }
      for (var i = 0; i < extras.length; i++) {
        if (tankIdColumn) {
          db.execute('INSERT INTO Tank VALUES (1, ?, 3, 200, 150, ?, ?)', [
            i + 1,
            extras[i].o2,
            extras[i].system,
          ]);
        } else {
          db.execute('INSERT INTO Tank VALUES (1, 3, 200, 150, ?, ?)', [
            extras[i].o2,
            extras[i].system,
          ]);
        }
      }
    } finally {
      db.close();
    }
    return file.readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

Future<Map<String, dynamic>> _dive(Uint8List bytes) async {
  final payload = await const DivingLogSqliteParser().parse(bytes);
  return payload.entitiesOf(ImportEntityType.dives).single;
}

List<Object?> _roles(Map<String, dynamic> dive) => [
  for (final t in dive['tanks'] as List<Map<String, dynamic>>) t['role'],
];

void main() {
  test('a bailout first cylinder with a CCR oxygen cylinder imports as CCR '
      '(#5279)', () async {
    final dive = await _dive(
      _logbook(primarySystem: '6', extras: [(o2: 100, system: 2)]),
    );
    expect(dive['diveMode'], 'ccr');
    expect(_roles(dive), ['bailout', 'oxygenSupply']);
    expect(dive['notes'], isNull);
  });

  test(
    'a CCR first cylinder imports as CCR, its lean gas as diluent',
    () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '2',
          primaryO2: 21,
          extras: [(o2: 100, system: 2), (o2: 32, system: 6)],
        ),
      );
      expect(dive['diveMode'], 'ccr');
      expect(_roles(dive), ['diluent', 'oxygenSupply', 'bailout']);
    },
  );

  test(
    'a bailout cylinder alone does not make a dive a rebreather dive',
    () async {
      final dive = await _dive(_logbook(primarySystem: '6'));
      expect(dive['diveMode'], isNull);
      expect(_roles(dive), ['bailout']);
    },
  );

  test('open circuit cylinders keep the default mode', () async {
    final dive = await _dive(
      _logbook(primarySystem: '0', extras: [(o2: 32, system: 0)]),
    );
    expect(dive['diveMode'], isNull);
    expect(_roles(dive), [null, null]);
    expect(dive['notes'], isNull);
  });

  group('a gas whose System names no role (#6230)', () {
    test('is Deco from 41 % O2 beside a leaner cylinder', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '0',
          primaryO2: 21,
          extras: [
            (o2: 40.9, system: 0),
            (o2: 41, system: null),
            (o2: 100, system: 0),
          ],
        ),
      );
      expect(_roles(dive), [null, null, 'deco', 'deco']);
      expect(dive['notes'], isNull);
    });

    test('is Deco without any System code in the file', () async {
      final dive = await _dive(
        _logbook(primaryO2: 21, extras: [(o2: 50, system: null)]),
      );
      expect(_roles(dive), [null, 'deco']);
    });

    test('stays back gas on the only cylinder', () async {
      final dive = await _dive(_logbook(primarySystem: '0', primaryO2: 50));
      expect(_roles(dive), [null]);
    });

    test('stays back gas on the main cylinder beside a leaner one', () async {
      final dive = await _dive(
        _logbook(
          primaryO2: 50,
          extras: [(o2: 21, system: 0), (o2: null, system: 0)],
        ),
      );
      expect(_roles(dive), [null, null, null]);
    });

    test('stays back gas on a second cylinder of the gas the dive starts '
        'on', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '0',
          primaryO2: 50,
          extras: [(o2: 50, system: 0), (o2: 21, system: 0)],
        ),
      );
      expect(_roles(dive), [null, null, null]);
    });

    test('is Deco when only its helium differs from the starting gas', () {
      final dive = <String, dynamic>{
        'tanks': <Map<String, dynamic>>[{}, {}, {}],
      };
      DivingLogCylinderSystems.apply(
        dive,
        const DivingLogRawDive(
          id: 1,
          tanks: [
            DivingLogRawTank(tankId: 0, o2Percent: 50),
            DivingLogRawTank(tankId: 1, o2Percent: 50, hePercent: 20),
            DivingLogRawTank(tankId: 2, o2Percent: 21),
          ],
        ),
      );
      expect(_roles(dive), [null, 'deco', null]);
    });

    test('goes by the cylinder the profile starts on', () {
      final dive = <String, dynamic>{
        'tanks': <Map<String, dynamic>>[{}, {}],
      };
      DivingLogCylinderSystems.apply(
        dive,
        const DivingLogRawDive(
          id: 1,
          tanks: [
            DivingLogRawTank(tankId: 0, o2Percent: 50),
            DivingLogRawTank(tankId: 1, o2Percent: 21),
          ],
          samples: [
            DivingLogRawSample(timeSeconds: 0, depthMeters: 0),
            DivingLogRawSample(timeSeconds: 20, depthMeters: 9, tankId: 1),
          ],
        ),
      );
      expect(_roles(dive), ['deco', null]);
    });

    test('is left open for uncoded oxygen on a CCR dive', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '2',
          primaryO2: 21,
          extras: [(o2: 100, system: null), (o2: 100, system: 0)],
        ),
      );
      expect(_roles(dive), ['diluent', null, 'bailout']);
    });

    test('is left open for open circuit oxygen on a CCR dive that names no '
        'other', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '2',
          primaryO2: 21,
          extras: [(o2: 100, system: 0), (o2: 50, system: 0)],
        ),
      );
      expect(_roles(dive), ['diluent', null, 'bailout']);
    });

    test('is bailout for oxygen beside the oxygen supply', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '2',
          primaryO2: 21,
          extras: [(o2: 100, system: 2), (o2: 100, system: 0)],
        ),
      );
      expect(_roles(dive), ['diluent', 'oxygenSupply', 'bailout']);
    });

    test('stays back gas when every cylinder is rich', () async {
      final dive = await _dive(
        _logbook(primaryO2: 50, extras: [(o2: 50, system: 0)]),
      );
      expect(_roles(dive), [null, null]);
    });

    test('stays back gas beside a bailout alone', () async {
      final dive = await _dive(
        _logbook(primaryO2: 50, extras: [(o2: 21, system: 6)]),
      );
      expect(_roles(dive), [null, 'bailout']);
    });

    test('is Deco beside sidemount cylinders, whose role stays', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '4',
          primaryO2: 50,
          extras: [(o2: 32, system: 4), (o2: 80, system: 0)],
        ),
      );
      expect(_roles(dive), ['sidemountLeft', 'sidemountRight', 'deco']);
    });

    test('is bailout on a CCR dive with a diluent', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '2',
          primaryO2: 21,
          extras: [
            (o2: 100, system: 2),
            (o2: 50, system: 0),
            (o2: 21, system: 0),
          ],
        ),
      );
      expect(_roles(dive), ['diluent', 'oxygenSupply', 'bailout', 'bailout']);
    });

    test('is left alone on a CCR dive without a diluent', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '0',
          primaryO2: 21,
          extras: [(o2: 100, system: 2), (o2: 50, system: 0)],
        ),
      );
      expect(_roles(dive), [null, 'oxygenSupply', null]);
    });

    test('is left alone on a semi-closed dive', () async {
      final dive = await _dive(
        _logbook(primarySystem: '1', extras: [(o2: 50, system: 0)]),
      );
      expect(_roles(dive), [null, null]);
    });
  });

  test('an SCR cylinder imports as SCR without a note', () async {
    final dive = await _dive(_logbook(primarySystem: '1', primaryO2: 20));
    expect(dive['diveMode'], 'scr');
    expect(dive['notes'], isNull);
  });

  test('a PSCR cylinder imports as SCR and keeps PSCR in the notes', () async {
    final dive = await _dive(
      _logbook(primarySystem: '0', extras: [(o2: 30, system: 3)]),
    );
    expect(dive['diveMode'], 'scr');
    expect(dive['notes'], 'Cylinder 2 system: PSCR');
  });

  test('sidemount cylinders become left then right', () async {
    final dive = await _dive(
      _logbook(primarySystem: '4', extras: [(o2: 32, system: 4)]),
    );
    expect(dive['diveMode'], isNull);
    expect(_roles(dive), ['sidemountLeft', 'sidemountRight']);
  });

  test('code 5 imports as Surface Supply and writes no note (#5753)', () async {
    final dive = await _dive(_logbook(primarySystem: '5'));
    expect(dive['diveMode'], isNull);
    expect(_roles(dive), ['surfaceSupply']);
    expect(dive['notes'], isNull);
  });

  test('an unknown system code is kept in the notes, not guessed', () async {
    final dive = await _dive(
      _logbook(primarySystem: '0', extras: [(o2: 32, system: 9)]),
    );
    expect(dive['diveMode'], isNull);
    expect(_roles(dive), [null, null]);
    expect(dive['notes'], 'Cylinder 2 system (Dive Log): 9');
  });

  test('the first cylinder system counts when the Logbook row has no '
      'cylinder data', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '2',
        primaryO2: null,
        extras: [(o2: 32, system: 6)],
      ),
    );
    expect(dive['diveMode'], 'ccr');
    expect(_roles(dive), ['bailout']);
  });

  test('a first cylinder on the Tank table falls back to the Logbook '
      'system', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '6',
        primaryInTankTable: true,
        extras: [(o2: 100, system: 2)],
      ),
    );
    expect(dive['diveMode'], 'ccr');
    expect(_roles(dive), ['bailout', 'oxygenSupply']);
  });

  test('a first cylinder on the Tank table keeps its own system', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '0',
        primaryInTankTable: true,
        primaryTankRowSystem: 6,
        extras: [(o2: 100, system: 2)],
      ),
    );
    expect(_roles(dive), ['bailout', 'oxygenSupply']);
  });

  test('the Logbook system sets the mode even when Tank row 0 has its own '
      'code', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '2',
        primaryO2: 21,
        primaryInTankTable: true,
        primaryTankRowSystem: 0,
        extras: [(o2: 32, system: 6)],
      ),
    );
    expect(dive['diveMode'], 'ccr');
    expect(_roles(dive), [null, 'bailout']);
  });

  for (final (code, label) in [
    ('6', 'Bailout'),
    ('4', 'Sidemount'),
    ('5', 'Surface'),
  ]) {
    test('a $label system with no cylinder to carry it is kept in the '
        'notes', () async {
      final dive = await _dive(
        _logbook(
          primarySystem: code,
          primaryO2: null,
          extras: [(o2: 32, system: 0)],
        ),
      );
      expect(dive['diveMode'], isNull);
      expect(_roles(dive), [null]);
      expect(dive['notes'], 'System: $label');
    });
  }

  test('a Logbook system that differs from Tank row 0 is kept in the '
      'notes', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '3',
        primaryInTankTable: true,
        primaryTankRowSystem: 0,
      ),
    );
    expect(dive['diveMode'], 'scr');
    expect(dive['notes'], 'System: PSCR');
  });

  test('a DiveMate file keeps its own Tank.SupplyType meaning', () async {
    final dive = await _dive(
      _logbook(
        program: 'DiveMate',
        primaryInTankTable: true,
        extras: [(o2: 100, system: 2)],
      ),
    );
    expect(dive['diveMode'], isNull);
    expect(_roles(dive), ['backGas', 'backGas']);
  });

  // A Tank table without TankID holds only the additional cylinders, so its
  // first row must not pass for cylinder 0 and replace the Logbook's.
  test(
    'a Tank table without TankID keeps the Logbook first cylinder',
    () async {
      final dive = await _dive(
        _logbook(
          primarySystem: '6',
          tankIdColumn: false,
          extras: [(o2: 100, system: 2)],
        ),
      );
      final tanks = dive['tanks'] as List<Map<String, dynamic>>;
      expect(tanks.map((t) => t['uddfTankId']), ['divinglog:0', 'divinglog:1']);
      expect(dive['diveMode'], 'ccr');
      expect(_roles(dive), ['bailout', 'oxygenSupply']);
    },
  );

  test('gauge mode from the computer settings is kept', () async {
    final dive = await _dive(
      _logbook(
        primarySystem: '6',
        gas: 'Gauge',
        extras: [(o2: 100, system: 2)],
      ),
    );
    expect(dive['diveMode'], 'gauge');
    expect(_roles(dive), ['bailout', 'oxygenSupply']);
  });

  test('a Windows Diving Log file reads the same codes', () async {
    final dive = await _dive(
      _logbook(
        program: 'Diving Log',
        primarySystem: '6',
        extras: [(o2: 100, system: 2)],
      ),
    );
    expect(dive['diveMode'], 'ccr');
    expect(_roles(dive), ['bailout', 'oxygenSupply']);
  });
}
