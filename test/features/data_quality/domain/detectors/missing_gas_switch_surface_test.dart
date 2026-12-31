import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/domain/detectors/missing_gas_switch_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';

import '../../helpers/missing_gas_switch_fixtures.dart';
import '../../helpers/quality_test_helpers.dart';

/// Issue #5611: the missing gas switch check on a leaner start, switches at
/// the surface and switches between cylinders on one gas.
void main() {
  const det = MissingGasSwitchDetector();

  test('v5 retires the findings of the old start and surface rules', () {
    expect(det.version, 5);
  });

  // Issue #5611: a stage listed first with the back gas role, while the
  // pressures show the twinset was breathed from the start. The dive starts
  // on the twinset; no switch onto air in the middle of the dive.
  test('a leaner cylinder breathed from the start starts the dive', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'ean40', order: 0, o2: 40),
          tank(id: 'twin', order: 0, role: TankRole.twinSet),
        ],
      ),
      samples: profile(3000, (t) => t == 0 ? 0 : (t < 1400 ? 25 : 18)),
      pressures: {
        'twin': pressure(end: 3000, startBar: 200, falling: (t) => t <= 1400),
        'ean40': pressure(end: 3000, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    expect([for (final s in switches) s['tankId']], ['twin', 'ean40']);
    expect(switches[0]['t'], 0);
    expect(switches[1]['t'] as int, closeTo(1400, 30));
  });

  test('switches between cylinders on one gas are info, not a warning', () {
    // Issue #5611: sidemount on two air cylinders. The switches are real,
    // but they change neither deco nor MOD.
    bool onLeft(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          // Within half a point of the left one's mix: the same gas.
          tank(id: 'right', order: 1, role: TankRole.sidemountRight, o2: 21.3),
        ],
      ),
      samples: profile(2400, (_) => 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: onLeft),
        'right': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onLeft(t),
        ),
      },
    );
    expect(
      missingSwitchFinding(det.detect(ctx))!.severity,
      QualitySeverity.info,
    );
    expect(
      missingSwitchFinding(det.detect(decoDive()))!.severity,
      QualitySeverity.warning,
    );
  });

  test('an unused stage of another gas keeps one-gas switches info', () {
    // Two air sidemount cylinders breathed in turn and an EAN50 stage
    // carried but never breathed: the switches change no gas.
    bool onLeft(int t) => t <= 600 || (t > 1200 && t <= 1800);
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'left', order: 0, role: TankRole.sidemountLeft),
          tank(id: 'right', order: 1, role: TankRole.sidemountRight),
          tank(id: 'stage', order: 2, role: TankRole.stage, o2: 50),
        ],
      ),
      samples: profile(2400, (_) => 18),
      pressures: {
        'left': pressure(end: 2400, startBar: 200, falling: onLeft),
        'right': pressure(
          end: 2400,
          startBar: 200,
          falling: (t) => t > 0 && !onLeft(t),
        ),
        'stage': pressure(end: 2400, startBar: 200, falling: (_) => false),
      },
    );
    final finding = missingSwitchFinding(det.detect(ctx))!;
    expect(
      {
        for (final s in finding.params['missingSwitches'] as List)
          (s as Map)['tankId'],
      },
      {'left', 'right'},
    );
    expect(finding.severity, QualitySeverity.info);
  });

  test('a switch is never placed at the surface between two descents', () {
    // Issue #5611: an entry that joins two descents. The second cylinder's
    // pressure starts falling during the surface interval, as the diver
    // breathes it before the second descent at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'second', order: 1, o2: 32),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(end: 3600, startBar: 200, falling: (t) => t <= 600),
        'second': pressure(end: 3600, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    final toSecond = switches.singleWhere((s) => s['tankId'] == 'second');
    expect(toSecond['t'] as int, greaterThanOrEqualTo(1600));
    expect(toSecond['depth'] as double, greaterThan(0.75));
  });

  test('of two regulators tried at the surface, the later one is taken '
      'down', () {
    // The diver tries the EAN32 regulator at 11:40, then the EAN28 one at
    // 23:20, and descends on that one at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'tried', order: 1, o2: 32),
          tank(id: 'taken', order: 2, o2: 28),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(end: 3600, startBar: 200, falling: (t) => t <= 600),
        'tried': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t > 700 && t <= 1400,
        ),
        'taken': pressure(end: 3600, startBar: 200, falling: (t) => t > 1400),
      },
    );

    final finding = missingSwitchFinding(det.detect(ctx));
    final switches = [
      for (final s in finding!.params['missingSwitches'] as List) s as Map,
    ];
    final atDescent = switches.where((s) => (s['t'] as int) >= 1600).toList();
    expect(atDescent.first['tankId'], 'taken');
  });

  test('a regulator tried at the surface and put back asks for no switch', () {
    // The diver tries the EAN32 regulator at 11:40, goes back to the first
    // cylinder at 23:20 and descends on it at 26:40.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'first', order: 0),
          tank(id: 'tried', order: 1, o2: 32),
        ],
      ),
      samples: profile(3600, (t) {
        if (t == 0 || (t > 600 && t < 1600)) return 0;
        return t <= 600 ? 5 : 25;
      }),
      pressures: {
        'first': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t <= 600 || t > 1400,
        ),
        'tried': pressure(
          end: 3600,
          startBar: 200,
          falling: (t) => t > 700 && t <= 1400,
        ),
      },
    );

    final switches = [
      for (final s
          in missingSwitchFinding(det.detect(ctx))?.params['missingSwitches']
                  as List? ??
              const [])
        s as Map,
    ];
    expect(switches.where((s) => (s['t'] as int) >= 1600), isEmpty);
  });

  test('a restart on back gas stays a warning: the gas between is unknown', () {
    // Back gas is breathed again at 30:00 after a pause; one of the two
    // cylinders without a transmitter, the twin or the EAN50, was breathed
    // in between, and the pressures cannot say which.
    bool onBack(int t) => t <= 1200 || t > 1800;
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          tank(id: 'back', order: 0),
          tank(id: 'twin', order: 1),
          tank(id: 'deco', order: 2, o2: 50, role: TankRole.deco),
        ],
      ),
      samples: profile(3000, (_) => 6),
      pressures: {'back': pressure(end: 3000, startBar: 200, falling: onBack)},
    );

    final finding = missingSwitchFinding(det.detect(ctx))!;
    expect((finding.params['unplacedRestart'] as Map)['tankId'], 'back');
    expect(finding.severity, QualitySeverity.warning);
  });

  test('the one-gas verdict does not depend on which cylinder comes first', () {
    // Three cylinders of 32.0%, 31.6% and 32.4%, breathed in turn: the
    // outer two are 0.8 points apart, so the switches are a warning however
    // the cylinders are listed.
    for (final mixes in [
      [32.0, 31.6, 32.4],
      [31.6, 32.0, 32.4],
    ]) {
      final ids = ['a', 'b', 'c'];
      bool on(int i, int t) =>
          t > i * 600 && t <= (i + 1) * 600 || (i == 0 && t == 0);
      final ctx = makeContext(
        dive: makeTestDive(
          tanks: [
            for (var i = 0; i < 3; i++)
              tank(
                id: ids[i],
                order: i,
                o2: mixes[i],
                role: i == 0 ? TankRole.backGas : TankRole.stage,
              ),
          ],
        ),
        samples: profile(1800, (_) => 18),
        pressures: {
          for (var i = 0; i < 3; i++)
            ids[i]: pressure(
              end: 1800,
              startBar: 200,
              falling: (t) => on(i, t),
            ),
        },
      );
      final finding = missingSwitchFinding(det.detect(ctx))!;
      expect(finding.severity, QualitySeverity.warning, reason: '$mixes');
    }
  });
}
