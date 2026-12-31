import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_gas_schedule.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart'
    as divers;
import 'package:submersion/features/divers/domain/entities/diver.dart'
    as domain;
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

class _FakeDiverRepository extends divers.DiverRepository {
  @override
  Future<domain.Diver?> getDiverById(String id) async => null;

  @override
  Future<domain.Diver?> getDefaultDiver() async => null;

  @override
  Future<String?> getActiveDiverIdFromSettings() async => null;

  @override
  Future<void> setActiveDiverIdInSettings(String? diverId) async {}
}

class _FakeDiverSettingsRepository extends DiverSettingsRepository {
  @override
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async {
    return const AppSettings(notificationsEnabled: false);
  }

  @override
  Future<void> updateSettingsForDiver(
    String diverId,
    AppSettings settings, {
    AppSettings? previous,
  }) async {}
}

class _SettingsNotifier extends SettingsNotifier {
  _SettingsNotifier(Ref ref) : super(_FakeDiverSettingsRepository(), ref);
}

/// Generate a simple square-profile dive for testing:
/// Descent to [maxDepth] over [descentSeconds], hold for [bottomSeconds],
/// ascent back to surface over [ascentSeconds].
///
/// Returns a list of [DiveProfilePoint] with 1-second intervals.
List<DiveProfilePoint> _generateSquareProfile({
  double maxDepth = 30.0,
  int descentSeconds = 60,
  int bottomSeconds = 1200,
  int ascentSeconds = 180,
}) {
  final points = <DiveProfilePoint>[];
  int t = 0;

  // Descent
  for (int i = 0; i <= descentSeconds; i++) {
    final depth = maxDepth * (i / descentSeconds);
    points.add(DiveProfilePoint(timestamp: t, depth: depth));
    t++;
  }

  // Bottom
  for (int i = 1; i <= bottomSeconds; i++) {
    points.add(DiveProfilePoint(timestamp: t, depth: maxDepth));
    t++;
  }

  // Ascent
  for (int i = 1; i <= ascentSeconds; i++) {
    final depth = maxDepth * (1.0 - (i / ascentSeconds));
    points.add(DiveProfilePoint(timestamp: t, depth: depth));
    t++;
  }

  return points;
}

Dive makeDive({
  String id = 'test-dive',
  DateTime? dateTime,
  List<DiveTank> tanks = const [],
  GasMix? diluentGas,
  DiveMode diveMode = DiveMode.oc,
  List<DiveProfilePoint> profile = const [],
}) {
  return Dive(
    id: id,
    dateTime: dateTime ?? DateTime.utc(2026, 7, 12),
    tanks: tanks,
    diluentGas: diluentGas,
    diveMode: diveMode,
    profile: profile,
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  group('resolveCcrDiluentMix', () {
    DiveTank tank(GasMix mix, TankRole role) =>
        DiveTank(id: role.name, gasMix: mix, role: role);

    test('prefers the diluent-role tank over the first tank', () {
      final dive = makeDive(
        tanks: [
          tank(const GasMix(o2: 40), TankRole.backGas),
          tank(const GasMix(), TankRole.diluent), // air
        ],
      );
      expect(resolveCcrDiluentMix(dive).o2, 21);
    });

    test('falls back to dive.diluentGas when no diluent tank', () {
      final dive = makeDive(
        tanks: [tank(const GasMix(o2: 40), TankRole.backGas)],
        diluentGas: const GasMix(o2: 18, he: 45),
      );
      expect(resolveCcrDiluentMix(dive).he, 45);
    });

    test('skips O2-supply and bailout tanks in the positional fallback', () {
      final dive = makeDive(
        tanks: [
          tank(const GasMix(o2: 100), TankRole.oxygenSupply),
          tank(const GasMix(o2: 50), TankRole.bailout),
          tank(const GasMix(o2: 18, he: 45), TankRole.backGas),
        ],
      );
      expect(resolveCcrDiluentMix(dive).o2, 18);
    });

    test('skips an untagged pure-O2 tank in the positional fallback', () {
      // File imports leave the O2 supply untagged (back gas); taking it as
      // the diluent would load the loop with no inert gas at all.
      final dive = makeDive(
        tanks: const [
          DiveTank(id: 'o2', gasMix: GasMix(o2: 100)),
          DiveTank(id: 'dil', gasMix: GasMix(o2: 21, he: 35)),
        ],
      );
      expect(resolveCcrDiluentMix(dive).he, 35);
    });

    test('resolves from the analysed computer tanks when given', () {
      final dive = makeDive(
        tanks: [
          tank(const GasMix(o2: 10, he: 50), TankRole.diluent),
          const DiveTank(
            id: 'mine',
            gasMix: GasMix(o2: 21, he: 35),
            role: TankRole.diluent,
          ),
        ],
      );
      expect(resolveCcrDiluentMix(dive, tanks: [dive.tanks[1]]).he, 35);
    });

    test('prefers an untagged diluent over a tagged open-circuit cylinder', () {
      // The switch classifier reads Deco/Stage as open circuit and an
      // untagged cylinder as the diluent; the seed must agree with it.
      final dive = makeDive(
        tanks: [
          tank(const GasMix(o2: 50), TankRole.deco),
          const DiveTank(id: 'dil', gasMix: GasMix(o2: 21, he: 35)),
        ],
      );
      expect(resolveCcrDiluentMix(dive).he, 35);
    });

    test('falls back to a tagged open-circuit cylinder when no diluent is '
        'known, skipping the O2 supply and bailouts', () {
      final dive = makeDive(
        tanks: [
          tank(const GasMix(o2: 100), TankRole.oxygenSupply),
          tank(const GasMix(o2: 21, he: 35), TankRole.bailout),
          tank(const GasMix(o2: 50), TankRole.deco),
        ],
      );
      expect(resolveCcrDiluentMix(dive).o2, 50);
    });

    test('defaults to air with no usable tanks', () {
      final dive = makeDive(tanks: []);
      expect(resolveCcrDiluentMix(dive).isAir, isTrue);
    });
  });

  group('activeGasUsageSegments', () {
    const profile = [
      DiveProfilePoint(timestamp: 10, depth: 20),
      DiveProfilePoint(timestamp: 1200, depth: 20),
    ];
    GasSwitchWithTank switchTo(String tankId, String computerId) =>
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'gs-$tankId',
            diveId: 'test-dive',
            timestamp: 600,
            tankId: tankId,
            computerId: computerId,
            createdAt: DateTime.utc(2026),
          ),
          tankName: tankId,
          gasMix: 'mix',
          o2Fraction: 0.5,
        );
    final dive = makeDive(
      diveMode: DiveMode.ccr,
      tanks: const [
        DiveTank(
          id: 'controller-diluent',
          computerId: 'controller',
          gasMix: GasMix(o2: 10, he: 70),
          role: TankRole.diluent,
        ),
        DiveTank(
          id: 'controller-bailout',
          computerId: 'controller',
          gasMix: GasMix(o2: 50),
          role: TankRole.bailout,
          order: 1,
        ),
        DiveTank(
          id: 'backup-diluent',
          computerId: 'backup',
          gasMix: GasMix(),
          role: TankRole.diluent,
          order: 2,
        ),
      ],
    );

    test('leaves out another computer\'s switches', () {
      final segments = activeGasUsageSegments(
        dive,
        gasSwitches: [switchTo('controller-bailout', 'controller')],
        profile: profile,
        computerId: 'backup',
      );

      expect(segments.single.gasMix.isAir, isTrue);
    });

    test('keeps the viewed computer\'s own switches', () {
      final segments = activeGasUsageSegments(
        dive,
        gasSwitches: [switchTo('controller-bailout', 'controller')],
        profile: profile,
        computerId: 'controller',
      );

      expect(segments.map((s) => s.gasMix.o2), [10, 50]);
    });

    test('with no computer in view, keeps every switch', () {
      final segments = activeGasUsageSegments(
        dive,
        gasSwitches: [switchTo('controller-bailout', 'controller')],
        profile: profile,
      );

      expect(segments, hasLength(2));
    });

    test('off the loop, starts on the viewed computer\'s own cylinder', () {
      final openCircuit = makeDive(
        tanks: const [
          DiveTank(id: 'a', computerId: 'a', gasMix: GasMix(o2: 32)),
          DiveTank(id: 'b', computerId: 'b', gasMix: GasMix(), order: 1),
        ],
      );

      final segments = activeGasUsageSegments(
        openCircuit,
        gasSwitches: null,
        profile: profile,
        computerId: 'b',
      );

      expect(segments.single.gasMix.isAir, isTrue);
    });

    test('off the loop, a diluent-tagged cylinder does not take the start', () {
      final openCircuit = makeDive(
        tanks: const [
          DiveTank(id: 'back', gasMix: GasMix(o2: 32)),
          DiveTank(
            id: 'tagged',
            gasMix: GasMix(),
            role: TankRole.diluent,
            order: 1,
          ),
        ],
      );

      final segments = activeGasUsageSegments(
        openCircuit,
        gasSwitches: null,
        profile: profile,
      );

      expect(segments.single.gasMix.o2, 32);
    });

    test('a computer with no cylinders of its own has no timeline', () {
      final segments = activeGasUsageSegments(
        dive,
        gasSwitches: null,
        profile: profile,
        computerId: 'other',
      );

      expect(segments, isEmpty);
    });
  });

  group('rebreatherLoopGas', () {
    const stage = DiveTank(
      id: 'stage',
      gasMix: GasMix(o2: 40),
      role: TankRole.stage,
    );

    test('is the diluent the deco model uses on a rebreather dive', () {
      final dive = makeDive(
        tanks: const [stage],
        diluentGas: const GasMix(),
        diveMode: DiveMode.ccr,
      );
      expect(rebreatherLoopGas(dive), const GasMix());
    });

    test('is null off the loop', () {
      final dive = makeDive(tanks: const [stage], diluentGas: const GasMix());
      expect(rebreatherLoopGas(dive), isNull);
    });

    test('reads the cylinders of the computer in view', () {
      final dive = makeDive(
        tanks: const [
          DiveTank(
            id: 'controller',
            computerId: 'controller',
            gasMix: GasMix(o2: 10, he: 70),
            role: TankRole.diluent,
          ),
          DiveTank(
            id: 'perdix',
            computerId: 'perdix',
            gasMix: GasMix(),
            role: TankRole.diluent,
          ),
        ],
        diveMode: DiveMode.ccr,
      );

      expect(rebreatherLoopGas(dive, 'perdix'), const GasMix());
      expect(rebreatherLoopGas(dive, 'controller')?.he, 70);
    });

    test('is null when the log records no gas the loop could run on', () {
      final dive = makeDive(
        tanks: const [
          DiveTank(
            id: 'bailout',
            gasMix: GasMix(o2: 32),
            role: TankRole.bailout,
          ),
        ],
        diveMode: DiveMode.ccr,
      );
      expect(rebreatherLoopGas(dive), isNull);
    });
  });

  group('buildCcrProfileGasSegments', () {
    const times = [0, 60, 120, 180, 240];
    const air = GasMix(); // 21/0

    test(
      'flat curve yields one segment with diluent fractions and setpoint',
      () {
        final segments = buildCcrProfileGasSegments(
          timestamps: times,
          loopPpO2Curve: const [1.3, 1.3, 1.3, 1.3, 1.3],
          diluentMix: const GasMix(o2: 18, he: 45),
        );
        expect(segments, hasLength(1));
        expect(segments!.first.setpoint, 1.3);
        expect(segments.first.fHe, closeTo(0.45, 1e-9));
        expect(segments.first.fN2, closeTo(0.37, 1e-9));
      },
    );

    test('a setpoint switch beyond the tolerance starts a new segment', () {
      final segments = buildCcrProfileGasSegments(
        timestamps: times,
        loopPpO2Curve: const [0.7, 0.7, 1.3, 1.3, 1.3],
        diluentMix: air,
      )!;
      expect(segments, hasLength(2));
      expect(segments[0].setpoint, 0.7);
      expect(segments[1].startTimestamp, 120);
      expect(segments[1].setpoint, 1.3);
    });

    test('measured noise within the tolerance stays one segment', () {
      final segments = buildCcrProfileGasSegments(
        timestamps: times,
        loopPpO2Curve: const [1.30, 1.28, 1.32, 1.27, 1.31],
        diluentMix: air,
      );
      expect(segments, hasLength(1));
    });

    test('no curve falls back to a constant fallback setpoint', () {
      final segments = buildCcrProfileGasSegments(
        timestamps: times,
        loopPpO2Curve: null,
        diluentMix: air,
        fallbackSetpoint: 1.2,
      );
      expect(segments, hasLength(1));
      expect(segments!.first.setpoint, 1.2);
    });

    test('no loop ppO2 information at all returns null (legacy path)', () {
      expect(
        buildCcrProfileGasSegments(
          timestamps: times,
          loopPpO2Curve: null,
          diluentMix: air,
        ),
        isNull,
      );
    });
  });

  group('buildProfileGasSegments', () {
    test('defaults to air when dive has no tanks', () {
      final dive = Dive(
        id: 'dive-no-tanks',
        dateTime: DateTime.utc(2026, 3, 31),
      );

      final segments = buildProfileGasSegments(dive, const []);

      expect(segments, hasLength(1));
      expect(segments.single.startTimestamp, equals(0));
      expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
      expect(segments.single.fHe, closeTo(0.0, 0.000001));
    });

    test('a hose listed after a bailout seeds the schedule (#5753)', () {
      final dive = Dive(
        id: 'dive-hose',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'bail', gasMix: GasMix(o2: 32), role: TankRole.bailout),
          DiveTank(id: 'hose', order: 1, role: TankRole.surfaceSupply),
        ],
      );

      final segments = buildProfileGasSegments(dive, const []);

      expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
    });

    test('returns primary tank gas when there are no switches', () {
      final dive = Dive(
        id: 'dive-1',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [DiveTank(id: 'tank-air', gasMix: GasMix(o2: 21, he: 0))],
      );

      final segments = buildProfileGasSegments(dive, const []);

      expect(segments, hasLength(1));
      expect(segments.single.startTimestamp, equals(0));
      expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
      expect(segments.single.fHe, closeTo(0.0, 0.000001));
    });

    test(
      'prefers backgas over the first tank when tanks are ordered oddly',
      () {
        final dive = Dive(
          id: 'dive-role-order',
          dateTime: DateTime.utc(2026, 3, 31),
          tanks: const [
            DiveTank(
              id: 'tank-stage',
              role: TankRole.stage,
              gasMix: GasMix(o2: 50, he: 0),
            ),
            DiveTank(
              id: 'tank-backgas',
              role: TankRole.backGas,
              gasMix: GasMix(o2: 21, he: 0),
            ),
          ],
        );

        final segments = buildProfileGasSegments(dive, const []);

        expect(segments, hasLength(1));
        expect(segments.single.startTimestamp, equals(0));
        expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
        expect(segments.single.fHe, closeTo(0.0, 0.000001));
      },
    );

    test('seeds the first segment from a non-air primary tank mix', () {
      // Every other primary-tank test here starts on air, which takes the
      // isAir branch of the fN2 ternary; a nitrox primary with no switches
      // exercises the other branch, computed from o2/he directly.
      final dive = Dive(
        id: 'dive-nitrox-primary',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'tank-ean32', gasMix: GasMix(o2: 32, he: 0)),
        ],
      );

      final segments = buildProfileGasSegments(dive, const []);

      expect(segments, hasLength(1));
      expect(segments.single.fN2, closeTo(0.68, 0.000001));
      expect(segments.single.fHe, closeTo(0.0, 0.000001));
    });

    test('falls back to the first tank when none is role backGas', () {
      final dive = Dive(
        id: 'dive-no-backgas-role',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(
            id: 'tank-deco',
            role: TankRole.deco,
            gasMix: GasMix(o2: 50, he: 0),
          ),
          DiveTank(
            id: 'tank-bailout',
            role: TankRole.bailout,
            gasMix: GasMix(o2: 21, he: 0),
          ),
        ],
      );

      final segments = buildProfileGasSegments(dive, const []);

      // No backGas-role tank exists, so the seed falls back to the first
      // tank in list order (the deco tank), not the bailout tank.
      expect(segments, hasLength(1));
      expect(segments.single.fN2, closeTo(0.5, 0.000001));
    });

    test('adds sorted switch segments using switch tank gas mixes', () {
      final dive = Dive(
        id: 'dive-2',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'tank-air', gasMix: GasMix(o2: 21, he: 0)),
          DiveTank(id: 'tank-ean32', gasMix: GasMix(o2: 32, he: 0)),
          DiveTank(id: 'tank-tx50', gasMix: GasMix(o2: 50, he: 0)),
        ],
      );

      final switches = [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-2',
            diveId: dive.id,
            timestamp: 1200,
            tankId: 'tank-tx50',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: '50%',
          gasMix: 'EAN50',
          o2Fraction: 0.50,
        ),
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-1',
            diveId: dive.id,
            timestamp: 600,
            tankId: 'tank-ean32',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: '32%',
          gasMix: 'EAN32',
          o2Fraction: 0.32,
        ),
      ];

      final segments = buildProfileGasSegments(dive, switches);

      expect(segments, hasLength(3));
      expect(segments[0].startTimestamp, equals(0));
      expect(segments[0].fN2, closeTo(airN2Fraction, 0.000001));
      expect(segments[1].startTimestamp, equals(600));
      expect(segments[1].fN2, closeTo(0.68, 0.000001));
      expect(segments[2].startTimestamp, equals(1200));
      expect(segments[2].fN2, closeTo(0.5, 0.000001));
    });

    test('later switch replaces earlier one at the same timestamp', () {
      final dive = Dive(
        id: 'dive-same-time',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'tank-air', gasMix: GasMix(o2: 21, he: 0)),
          DiveTank(id: 'tank-ean32', gasMix: GasMix(o2: 32, he: 0)),
          DiveTank(id: 'tank-ean50', gasMix: GasMix(o2: 50, he: 0)),
        ],
      );

      final segments = buildProfileGasSegments(dive, [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-1',
            diveId: dive.id,
            timestamp: 600,
            tankId: 'tank-ean32',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: '32%',
          gasMix: 'EAN32',
          o2Fraction: 0.32,
        ),
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-2',
            diveId: dive.id,
            timestamp: 600,
            tankId: 'tank-ean50',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: '50%',
          gasMix: 'EAN50',
          o2Fraction: 0.50,
        ),
      ]);

      expect(segments, hasLength(2));
      expect(segments[1].startTimestamp, equals(600));
      expect(segments[1].fN2, closeTo(0.5, 0.000001));
      expect(segments[1].fHe, closeTo(0.0, 0.000001));
    });

    test('treats an existing default-air tank as an air segment', () {
      final dive = Dive(
        id: 'dive-air-default',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'tank-1', gasMix: GasMix()),
          DiveTank(id: 'tank-2', gasMix: GasMix()),
        ],
      );

      final segments = buildProfileGasSegments(dive, [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-air',
            diveId: dive.id,
            timestamp: 300,
            tankId: 'tank-2',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: 'Backgas 2',
          gasMix: 'Air',
          o2Fraction: 0.21,
          heFraction: 0.0,
        ),
      ]);

      expect(segments, hasLength(2));
      expect(segments[1].fN2, closeTo(airN2Fraction, 0.000001));
    });

    test('tanks: override seeds the t=0 segment from that computer\'s own '
        'backgas, not dive.tanks\' (issue: combined-dive analysis picking up '
        'the wrong computer\'s tank)', () {
      // Two computers on one merged dive: computer A's backgas is air,
      // computer B's is EAN32. dive.tanks lists B first, so without the
      // tanks: override the t=0 segment would wrongly seed from B's gas
      // while analyzing A's own profile.
      final dive = Dive(
        id: 'dive-multi-computer',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(
            id: 'tank-b',
            computerId: 'computer-b',
            gasMix: GasMix(o2: 32, he: 0),
          ),
          DiveTank(
            id: 'tank-a',
            computerId: 'computer-a',
            gasMix: GasMix(o2: 21, he: 0),
          ),
        ],
      );

      final segments = buildProfileGasSegments(
        dive,
        const [],
        tanks: dive.tanks.where((t) => t.computerId == 'computer-a').toList(),
      );

      expect(segments, hasLength(1));
      expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
    });

    test('startTimestamp: seeds the first segment before a negative-offset '
        'secondary computer\'s own first sample (issue: combined-dive '
        'analysis throwing "gasSegments.first.startTimestamp must be less '
        'than or equal to the first profile timestamp")', () {
      // A secondary computer switched on before the merged dive's t=0
      // reference point: its own bucket's first sample is at -30, so the
      // schedule must start there too, not at a hardcoded 0.
      final dive = Dive(
        id: 'dive-negative-start',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [DiveTank(id: 'tank-air', gasMix: GasMix(o2: 21))],
      );

      final segments = buildProfileGasSegments(
        dive,
        const [],
        startTimestamp: -30,
      );

      expect(segments, hasLength(1));
      expect(segments.single.startTimestamp, equals(-30));
    });

    test('startTimestamp: drops switches timestamped before the schedule '
        'start rather than leaving the list non-monotonic', () {
      final dive = Dive(
        id: 'dive-negative-start-switch',
        dateTime: DateTime.utc(2026, 3, 31),
        tanks: const [
          DiveTank(id: 'tank-air', gasMix: GasMix(o2: 21)),
          DiveTank(id: 'tank-ean32', gasMix: GasMix(o2: 32)),
        ],
      );

      final segments = buildProfileGasSegments(dive, [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-before-start',
            diveId: dive.id,
            timestamp: -60,
            tankId: 'tank-ean32',
            createdAt: DateTime.utc(2026, 3, 31),
          ),
          tankName: '32%',
          gasMix: 'EAN32',
          o2Fraction: 0.32,
        ),
      ], startTimestamp: -30);

      expect(segments, hasLength(1));
      expect(segments.single.startTimestamp, equals(-30));
      expect(segments.single.fN2, closeTo(airN2Fraction, 0.000001));
    });
  });

  group('combineMultiTankPressures', () {
    test('returns the tank pressure series when the tank has no volume', () {
      // Reproduces a Shearwater Teric import: per-sample tank pressure is
      // present, but cylinder volume is unknown (dive computers log pressure,
      // not tank size). SAC on the profile graph is shown in bar/min and does
      // not require volume, so a pressure series must still be produced.
      const tank = DiveTank(id: 'tank-1', gasMix: GasMix(o2: 21, he: 0));
      final tankPressures = {
        'tank-1': const [
          TankPressurePoint(tankId: 'tank-1', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'tank-1', timestamp: 60, pressure: 190),
          TankPressurePoint(tankId: 'tank-1', timestamp: 120, pressure: 180),
        ],
      };

      final result = combineMultiTankPressures(
        timestamps: const [0, 60, 120],
        tankPressures: tankPressures,
        tanks: const [tank],
      );

      expect(result, isNotNull);
      expect(result, hasLength(3));
      expect(result![0], closeTo(200, 0.001));
      expect(result[1], closeTo(190, 0.001));
      expect(result[2], closeTo(180, 0.001));
    });

    test('weights tanks by volume when volumes are present', () {
      // Tank A (10 L) drops 200 -> 100; tank B (20 L) holds at 200. The
      // combined series must be volume-weighted, not a plain average:
      //   t=60: (100*10 + 200*20) / 30 = 166.67  (plain average would be 150).
      const tankA = DiveTank(id: 'a', volume: 10, gasMix: GasMix());
      const tankB = DiveTank(id: 'b', volume: 20, gasMix: GasMix());
      final tankPressures = {
        'a': const [
          TankPressurePoint(tankId: 'a', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'a', timestamp: 60, pressure: 100),
        ],
        'b': const [
          TankPressurePoint(tankId: 'b', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'b', timestamp: 60, pressure: 200),
        ],
      };

      final result = combineMultiTankPressures(
        timestamps: const [0, 60],
        tankPressures: tankPressures,
        tanks: const [tankA, tankB],
      );

      expect(result, isNotNull);
      expect(result![0], closeTo(200, 0.01));
      expect(result[1], closeTo(166.667, 0.01));
    });

    test('weights tanks equally when none has a volume', () {
      // Same pressures as the volume-weighted case but with no volumes: the
      // fallback weights tanks equally, so t=60 is (100 + 200) / 2 = 150.
      const tankA = DiveTank(id: 'a', gasMix: GasMix());
      const tankB = DiveTank(id: 'b', gasMix: GasMix());
      final tankPressures = {
        'a': const [
          TankPressurePoint(tankId: 'a', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'a', timestamp: 60, pressure: 100),
        ],
        'b': const [
          TankPressurePoint(tankId: 'b', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'b', timestamp: 60, pressure: 200),
        ],
      };

      final result = combineMultiTankPressures(
        timestamps: const [0, 60],
        tankPressures: tankPressures,
        tanks: const [tankA, tankB],
      );

      expect(result, isNotNull);
      expect(result![0], closeTo(200, 0.01));
      expect(result[1], closeTo(150, 0.01));
    });

    test('interpolates between pressure points (O(N) merge-walk)', () {
      // Single tank, points at t=0 (200 bar) and t=100 (100 bar). At t=50 the
      // pressure is linearly interpolated: 200 + (100-200)*(50/100) = 150.
      const tank = DiveTank(id: 'tank-1', gasMix: GasMix());
      final tankPressures = {
        'tank-1': const [
          TankPressurePoint(tankId: 'tank-1', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'tank-1', timestamp: 100, pressure: 100),
        ],
      };
      final result = combineMultiTankPressures(
        timestamps: const [0, 50, 100],
        tankPressures: tankPressures,
        tanks: const [tank],
      );
      expect(result, isNotNull);
      expect(result![0], closeTo(200, 0.001));
      expect(result[1], closeTo(150, 0.001));
      expect(result[2], closeTo(100, 0.001));
    });

    test('uses the first point for timestamps before the series starts', () {
      const tank = DiveTank(id: 'tank-1', gasMix: GasMix());
      final tankPressures = {
        'tank-1': const [
          TankPressurePoint(tankId: 'tank-1', timestamp: 10, pressure: 200),
          TankPressurePoint(tankId: 'tank-1', timestamp: 20, pressure: 180),
        ],
      };
      final result = combineMultiTankPressures(
        timestamps: const [0, 10, 20],
        tankPressures: tankPressures,
        tanks: const [tank],
      );
      expect(result, isNotNull);
      expect(result![0], closeTo(200, 0.001)); // before first -> first pressure
      expect(result[1], closeTo(200, 0.001));
      expect(result[2], closeTo(180, 0.001));
    });

    test('holds the last point for timestamps past the series end', () {
      const tank = DiveTank(id: 'tank-1', gasMix: GasMix());
      final tankPressures = {
        'tank-1': const [
          TankPressurePoint(tankId: 'tank-1', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'tank-1', timestamp: 10, pressure: 180),
        ],
      };
      final result = combineMultiTankPressures(
        timestamps: const [0, 10, 50],
        tankPressures: tankPressures,
        tanks: const [tank],
      );
      expect(result, isNotNull);
      expect(result![0], closeTo(200, 0.001));
      expect(result[1], closeTo(180, 0.001));
      expect(result[2], closeTo(180, 0.001)); // past end -> last pressure
    });

    test('returns null when no tank pressure data is available', () {
      final result = combineMultiTankPressures(
        timestamps: const [0, 60],
        tankPressures: const {},
        tanks: const [DiveTank(id: 'tank-1', gasMix: GasMix())],
      );

      expect(result, isNull);
    });

    test('still produces SAC when pressure tank_id no longer matches a tank', () {
      // Regression for #276: dive-scoped pressure is fetched by dive id, but a
      // re-import / reparse can re-key the dive's tanks with fresh UUIDs. The
      // pressure rows then reference a tank id the dive no longer has, and the
      // SAC join silently drops them ("un-keyed"). Since the pressure is already
      // scoped to this dive, it must still produce a curve.
      const currentTank = DiveTank(id: 'tank-new', gasMix: GasMix());
      final tankPressures = {
        'tank-old': const [
          TankPressurePoint(tankId: 'tank-old', timestamp: 0, pressure: 200),
          TankPressurePoint(tankId: 'tank-old', timestamp: 60, pressure: 190),
          TankPressurePoint(tankId: 'tank-old', timestamp: 120, pressure: 180),
        ],
      };

      final result = combineMultiTankPressures(
        timestamps: const [0, 60, 120],
        tankPressures: tankPressures,
        tanks: const [currentTank],
      );

      expect(result, isNotNull);
      final combined = result!;
      expect(combined, hasLength(3));
      expect(combined[0], closeTo(200, 0.001));
      expect(combined[1], closeTo(190, 0.001));
      expect(combined[2], closeTo(180, 0.001));
    });
  });

  group('ProfileAnalysisService - Gradient Factor override', () {
    test('different GF values produce different NDL curves', () {
      // Conservative GF 30/70
      final conservativeService = ProfileAnalysisService(
        gfLow: 0.30,
        gfHigh: 0.70,
      );

      // Liberal GF 100/100 (no GF limiting)
      final liberalService = ProfileAnalysisService(gfLow: 1.00, gfHigh: 1.00);

      final profile = _generateSquareProfile(maxDepth: 30.0);
      final depths = profile.map((p) => p.depth).toList();
      final timestamps = profile.map((p) => p.timestamp).toList();

      final conservativeAnalysis = conservativeService.analyze(
        diveId: 'test-1',
        depths: depths,
        timestamps: timestamps,
      );

      final liberalAnalysis = liberalService.analyze(
        diveId: 'test-2',
        depths: depths,
        timestamps: timestamps,
      );

      // With the same profile, liberal GF should give higher NDL values
      // (more time before deco obligation)
      // Find a point at depth where NDL is meaningful
      const midBottomIndex = 60 + 300; // 5 min into bottom time
      expect(
        liberalAnalysis.ndlCurve[midBottomIndex],
        greaterThan(conservativeAnalysis.ndlCurve[midBottomIndex]),
        reason:
            'Liberal GF 100/100 should produce higher NDL than conservative '
            'GF 30/70 at the same depth',
      );
    });

    test('different GF values produce different ceiling curves', () {
      final conservativeService = ProfileAnalysisService(
        gfLow: 0.30,
        gfHigh: 0.70,
      );

      final liberalService = ProfileAnalysisService(gfLow: 1.00, gfHigh: 1.00);

      // Use a deeper/longer dive more likely to create deco obligation
      final profile = _generateSquareProfile(
        maxDepth: 40.0,
        bottomSeconds: 1800,
      );
      final depths = profile.map((p) => p.depth).toList();
      final timestamps = profile.map((p) => p.timestamp).toList();

      final conservativeAnalysis = conservativeService.analyze(
        diveId: 'test-1',
        depths: depths,
        timestamps: timestamps,
      );

      final liberalAnalysis = liberalService.analyze(
        diveId: 'test-2',
        depths: depths,
        timestamps: timestamps,
      );

      // Conservative GF should produce deeper ceilings (more restrictive)
      final maxConservativeCeiling = conservativeAnalysis.ceilingCurve.reduce(
        (a, b) => a > b ? a : b,
      );
      final maxLiberalCeiling = liberalAnalysis.ceilingCurve.reduce(
        (a, b) => a > b ? a : b,
      );

      expect(
        maxConservativeCeiling,
        greaterThanOrEqualTo(maxLiberalCeiling),
        reason:
            'Conservative GF 30/70 should produce deeper or equal ceiling '
            'compared to liberal GF 100/100',
      );
    });

    test('dive-specific GF of 30/70 matches service with 30/70', () {
      final service = ProfileAnalysisService(gfLow: 0.30, gfHigh: 0.70);

      final profile = _generateSquareProfile(maxDepth: 30.0);
      final depths = profile.map((p) => p.depth).toList();
      final timestamps = profile.map((p) => p.timestamp).toList();

      final analysis = service.analyze(
        diveId: 'test-gf',
        depths: depths,
        timestamps: timestamps,
      );

      // Verify the analysis is valid
      expect(analysis.ndlCurve.length, equals(depths.length));
      expect(analysis.ceilingCurve.length, equals(depths.length));
      expect(analysis.maxDepth, closeTo(30.0, 0.1));
    });
  });

  group('ProfileAnalysis.copyWith', () {
    test('returns identical analysis when no overrides provided', () {
      final service = ProfileAnalysisService();
      final profile = _generateSquareProfile(maxDepth: 20.0);
      final depths = profile.map((p) => p.depth).toList();
      final timestamps = profile.map((p) => p.timestamp).toList();

      final original = service.analyze(
        diveId: 'test-copy',
        depths: depths,
        timestamps: timestamps,
      );

      final copy = original.copyWith();

      expect(copy.ndlCurve, equals(original.ndlCurve));
      expect(copy.ceilingCurve, equals(original.ceilingCurve));
      expect(copy.ttsCurve, equals(original.ttsCurve));
      expect(copy.cnsCurve, equals(original.cnsCurve));
      expect(copy.maxDepth, equals(original.maxDepth));
      expect(copy.averageDepth, equals(original.averageDepth));
    });

    test('overrides specific fields while preserving others', () {
      final service = ProfileAnalysisService();
      final profile = _generateSquareProfile(maxDepth: 20.0);
      final depths = profile.map((p) => p.depth).toList();
      final timestamps = profile.map((p) => p.timestamp).toList();

      final original = service.analyze(
        diveId: 'test-copy-override',
        depths: depths,
        timestamps: timestamps,
      );

      final newNdl = List<int>.filled(original.ndlCurve.length, 999);
      final copy = original.copyWith(ndlCurve: newNdl);

      expect(copy.ndlCurve, equals(newNdl));
      // Other fields should remain unchanged
      expect(copy.ceilingCurve, equals(original.ceilingCurve));
      expect(copy.ppO2Curve, equals(original.ppO2Curve));
      expect(copy.maxDepth, equals(original.maxDepth));
    });
  });

  group('overlayComputerDecoData', () {
    late ProfileAnalysisService service;
    late List<DiveProfilePoint> baseProfile;
    late ProfileAnalysis baseAnalysis;

    setUp(() {
      service = ProfileAnalysisService(gfLow: 0.30, gfHigh: 0.70);
      baseProfile = _generateSquareProfile(maxDepth: 30.0, bottomSeconds: 600);

      final depths = baseProfile.map((p) => p.depth).toList();
      final timestamps = baseProfile.map((p) => p.timestamp).toList();

      baseAnalysis = service.analyze(
        diveId: 'test-overlay',
        depths: depths,
        timestamps: timestamps,
      );
    });

    test('returns original curves when no computer data present', () {
      // Profile with no computer deco data (all ndl/ceiling/tts/cns null)
      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        baseProfile,
      );
      expect(result.ndlCurve, same(baseAnalysis.ndlCurve));
      expect(result.ceilingCurve, same(baseAnalysis.ceilingCurve));
      expect(result.decoStopCurve, same(baseAnalysis.decoStopCurve));
      expect(result.ttsCurve, same(baseAnalysis.ttsCurve));
      expect(result.cnsCurve, same(baseAnalysis.cnsCurve));
      expect(result.gtrCurve, same(baseAnalysis.gtrCurve));
      expect(result.events, same(baseAnalysis.events));
      expect(result.hasComputerStopInfo, isFalse);
      expect(sourceInfo.ndlActual, MetricDataSource.calculated);
      expect(sourceInfo.ceilingActual, MetricDataSource.calculated);
      expect(sourceInfo.ttsActual, MetricDataSource.calculated);
      expect(sourceInfo.cnsActual, MetricDataSource.calculated);
    });

    test('CCR: computer ppO2 wins, labeled as not-average', () {
      final profile = baseProfile
          .map((p) => p.copyWith(ppO2: 1.3, o2Sensor1: 1.1, setpoint: 0.7))
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.ppO2Curve.first, 1.3);
      expect(result.ppO2FromSensorAverage, isFalse);
      // Cells still exposed for the tooltip.
      expect(result.o2SensorCurves, isNotNull);
      expect(result.o2SensorCurves!.first.first, 1.1);
    });

    test('CCR: no computer ppO2 -> cell average, labeled as average', () {
      final profile = baseProfile
          .map(
            (p) => p.copyWith(o2Sensor1: 1.2, o2Sensor2: 1.3, o2Sensor3: 1.4),
          )
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      // (1.2 + 1.3 + 1.4) / 3 = 1.3
      expect(result.ppO2Curve.first, closeTo(1.3, 1e-9));
      expect(result.ppO2FromSensorAverage, isTrue);
      expect(result.o2SensorCurves!.length, 3);
    });

    test('CCR: sensor gaps hold last cell value, never drop to setpoint', () {
      // Cells on every other sample, setpoint 0.7 on all. The cell-less samples
      // must carry the cell value forward, not jump back to the setpoint.
      final profile = <DiveProfilePoint>[];
      for (var i = 0; i < baseProfile.length; i++) {
        final p = baseProfile[i].copyWith(setpoint: 0.7);
        profile.add(i.isEven ? p.copyWith(o2Sensor1: 1.3) : p);
      }

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.ppO2Curve.every((v) => v == 1.3), isTrue);
      expect(result.ppO2Curve.any((v) => v == 0.7), isFalse);
      expect(result.ppO2FromSensorAverage, isTrue);
    });

    test('CCR: only setpoint -> ppO2 from setpoint, never OC', () {
      final profile = baseProfile
          .map((p) => p.copyWith(setpoint: 1.3))
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.ppO2Curve.every((v) => v == 1.3), isTrue);
      expect(result.ppO2FromSensorAverage, isFalse);
      expect(result.o2SensorCurves, isNull);
    });

    test('O2 cell millivolts are exposed as per-cell curves', () {
      final profile = baseProfile
          .map(
            (p) => p.copyWith(
              ppO2: 1.19,
              o2SensorMv1: 58,
              o2SensorMv2: 61,
              o2SensorMv3: 43,
            ),
          )
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.o2CellMvCurves, isNotNull);
      expect(result.o2CellMvCurves!.length, 3);
      expect(result.o2CellMvCurves![0].first, 58);
      expect(result.o2CellMvCurves![2].first, 43);
    });

    test(
      'a silent lower cell keeps its slot so higher cells stay numbered',
      () {
        // Cell 2 reports nothing for the whole dive. Dropping it would shift
        // cell 3 down to index 1 and mislabel it in the tooltip and legend, so
        // it is padded with an all-null curve instead.
        final profile = baseProfile
            .map((p) => p.copyWith(o2SensorMv1: 58, o2SensorMv3: 43))
            .toList();

        final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

        expect(result.o2CellMvCurves!.length, 3);
        expect(result.o2CellMvCurves![0].first, 58);
        expect(result.o2CellMvCurves![1], everyElement(isNull));
        expect(result.o2CellMvCurves![2].first, 43);
      },
    );

    test('millivolt curves survive with no ppO2, cells or setpoint', () {
      // Issue #810 in full: an untrusted calibration means no per-cell bar
      // value, so resolveRebreatherPpO2 bails and the overlay early-returns.
      // The millivolt curves must not be lost on that path.
      final profile = baseProfile
          .map((p) => p.copyWith(o2SensorMv1: 58, o2SensorMv2: 61))
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      // No ppO2 was resolved, so nothing about the ppO2 overlay changed.
      expect(result.ppO2FromSensorAverage, isFalse);
      expect(result.o2SensorCurves, isNull);
      expect(result.o2CellMvCurves, isNotNull);
      expect(result.o2CellMvCurves!.length, 2);
      expect(result.o2CellMvCurves![1].first, 61);
    });

    test('a millivolt gap stays null rather than carrying the last value', () {
      // A cell that stops reporting must break its line, not interpolate.
      final profile = <DiveProfilePoint>[];
      for (var i = 0; i < baseProfile.length; i++) {
        profile.add(
          i.isEven ? baseProfile[i].copyWith(o2SensorMv1: 58) : baseProfile[i],
        );
      }

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.o2CellMvCurves![0][0], 58);
      expect(result.o2CellMvCurves![0][1], isNull);
    });

    test('no millivolt data leaves the curves null', () {
      final profile = baseProfile
          .map((p) => p.copyWith(o2Sensor1: 1.1, ppO2: 1.1))
          .toList();

      final (result, _) = overlayComputerDecoData(baseAnalysis, profile);

      expect(result.o2SensorCurves, isNotNull);
      expect(result.o2CellMvCurves, isNull);
    });

    test('OC (no setpoint/cells/ppO2) leaves ppO2 curve untouched', () {
      final (result, _) = overlayComputerDecoData(baseAnalysis, baseProfile);
      expect(result.ppO2Curve, equals(baseAnalysis.ppO2Curve));
    });

    test('overlays computer NDL when available', () {
      // Add computer NDL to some profile points
      final profileWithNdl = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 100 && i < 200) {
          profileWithNdl.add(baseProfile[i].copyWith(ndl: 600));
        } else {
          profileWithNdl.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileWithNdl,
        ndlSource: MetricDataSource.computer,
      );

      // Points with computer NDL should use computer value
      expect(result.ndlCurve[150], equals(600));

      // Points without computer NDL should fall back to calculated values
      expect(result.ndlCurve[50], equals(baseAnalysis.ndlCurve[50]));

      expect(sourceInfo.ndlActual, MetricDataSource.computer);
    });

    test('overlays computer ceiling when available', () {
      final profileWithCeiling = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 200 && i < 400) {
          profileWithCeiling.add(baseProfile[i].copyWith(ceiling: 3.0));
        } else {
          profileWithCeiling.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileWithCeiling,
        ceilingSource: MetricDataSource.computer,
      );

      // Points with computer ceiling should use computer value
      expect(result.ceilingCurve[250], closeTo(3.0, 0.001));

      // Points without computer ceiling should fall back to calculated values
      expect(
        result.ceilingCurve[50],
        closeTo(baseAnalysis.ceilingCurve[50], 0.001),
      );

      expect(sourceInfo.ceilingActual, MetricDataSource.computer);
    });

    test('overlays computer TTS when available', () {
      final profileWithTts = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 100 && i < 300) {
          profileWithTts.add(baseProfile[i].copyWith(tts: 120));
        } else {
          profileWithTts.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileWithTts,
        ttsSource: MetricDataSource.computer,
      );

      // Points with computer TTS should use computer value
      expect(result.ttsCurve![200], equals(120));

      // Points without computer TTS should fall back to calculated values
      expect(result.ttsCurve![50], equals(baseAnalysis.ttsCurve![50]));

      expect(sourceInfo.ttsActual, MetricDataSource.computer);
    });

    test('overlays computer CNS when available', () {
      final profileWithCns = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 100 && i < 300) {
          profileWithCns.add(baseProfile[i].copyWith(cns: 25.0));
        } else {
          profileWithCns.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileWithCns,
        cnsSource: MetricDataSource.computer,
      );

      // Points with computer CNS should use computer value
      expect(result.cnsCurve![150], closeTo(25.0, 0.001));

      // Points without computer CNS should fall back to calculated values
      expect(result.cnsCurve![50], closeTo(baseAnalysis.cnsCurve![50], 0.001));

      expect(sourceInfo.cnsActual, MetricDataSource.computer);
    });

    test('handles mixed computer data - some points have data, some do not', () {
      // Alternate: every other point has computer NDL
      final profileMixed = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i % 2 == 0 && i >= 60 && i < 660) {
          profileMixed.add(baseProfile[i].copyWith(ndl: 777));
        } else {
          profileMixed.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileMixed,
        ndlSource: MetricDataSource.computer,
        ceilingSource: MetricDataSource.computer,
        ttsSource: MetricDataSource.computer,
        cnsSource: MetricDataSource.computer,
      );

      // Even indices in range should have computer value
      expect(result.ndlCurve[100], equals(777));

      // Odd indices without computer data should fall back to calculated values
      expect(result.ndlCurve[101], equals(baseAnalysis.ndlCurve[101]));

      expect(sourceInfo.ndlActual, MetricDataSource.computer);
    });

    test('overlays multiple curves simultaneously', () {
      final profileMulti = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 100 && i < 200) {
          profileMulti.add(
            baseProfile[i].copyWith(ndl: 500, ceiling: 6.0, tts: 90, cns: 15.0),
          );
        } else {
          profileMulti.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileMulti,
        ndlSource: MetricDataSource.computer,
        ceilingSource: MetricDataSource.computer,
        ttsSource: MetricDataSource.computer,
        cnsSource: MetricDataSource.computer,
      );

      // All four curves should be overlaid at index 150
      expect(result.ndlCurve[150], equals(500));
      expect(result.ceilingCurve[150], closeTo(6.0, 0.001));
      expect(result.ttsCurve![150], equals(90));
      expect(result.cnsCurve![150], closeTo(15.0, 0.001));

      expect(sourceInfo.ndlActual, MetricDataSource.computer);
      expect(sourceInfo.ceilingActual, MetricDataSource.computer);
      expect(sourceInfo.ttsActual, MetricDataSource.computer);
      expect(sourceInfo.cnsActual, MetricDataSource.computer);
    });

    test('handles empty analysis curves gracefully', () {
      // Create a truly empty analysis with null optional curves
      final emptyAnalysis = ProfileAnalysis(
        ascentRates: baseAnalysis.ascentRates,
        ascentRateStats: baseAnalysis.ascentRateStats,
        ascentRateViolations: baseAnalysis.ascentRateViolations,
        events: baseAnalysis.events,
        ceilingCurve: baseAnalysis.ceilingCurve,
        ndlCurve: baseAnalysis.ndlCurve,
        decoStatuses: baseAnalysis.decoStatuses,
        o2Exposure: baseAnalysis.o2Exposure,
        ppO2Curve: baseAnalysis.ppO2Curve,
        // Explicitly null optional curves
        ttsCurve: null,
        cnsCurve: null,
        maxDepth: baseAnalysis.maxDepth,
        averageDepth: baseAnalysis.averageDepth,
        maxDepthTimestamp: baseAnalysis.maxDepthTimestamp,
        durationSeconds: baseAnalysis.durationSeconds,
      );

      final profileWithTts = <DiveProfilePoint>[];
      for (int i = 0; i < baseProfile.length; i++) {
        if (i >= 100 && i < 200) {
          profileWithTts.add(baseProfile[i].copyWith(tts: 120, cns: 20.0));
        } else {
          profileWithTts.add(baseProfile[i]);
        }
      }

      final (result, sourceInfo) = overlayComputerDecoData(
        emptyAnalysis,
        profileWithTts,
        ndlSource: MetricDataSource.computer,
        ceilingSource: MetricDataSource.computer,
        ttsSource: MetricDataSource.computer,
        cnsSource: MetricDataSource.computer,
      );

      // Even with null base curves, computer data should produce curves
      // with computer values where available and 0 fallback elsewhere
      expect(result.ttsCurve, isNotNull);
      expect(result.ttsCurve![150], equals(120));
      expect(result.ttsCurve![50], equals(0));

      expect(result.cnsCurve, isNotNull);
      expect(result.cnsCurve![150], closeTo(20.0, 0.001));
      expect(result.cnsCurve![50], closeTo(0.0, 0.001));

      expect(sourceInfo.ttsActual, MetricDataSource.computer);
      expect(sourceInfo.cnsActual, MetricDataSource.computer);
    });

    test('source=calculated ignores available computer NDL data', () {
      final profileWithNdl = List.generate(baseProfile.length, (i) {
        return baseProfile[i].copyWith(ndl: i < 5 ? 12 : null);
      });

      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        profileWithNdl,
        ndlSource: MetricDataSource.calculated,
      );
      expect(result.ndlCurve, equals(baseAnalysis.ndlCurve));
      expect(sourceInfo.ndlActual, MetricDataSource.calculated);
    });

    test('source=computer without data falls back to calculated', () {
      final (result, sourceInfo) = overlayComputerDecoData(
        baseAnalysis,
        baseProfile,
        ndlSource: MetricDataSource.computer,
      );
      expect(result.ndlCurve, equals(baseAnalysis.ndlCurve));
      expect(sourceInfo.ndlActual, MetricDataSource.calculated);
    });
  });

  group('diveProfileAnalysisProvider', () {
    test('returns analysis for a dive with profile data', () {
      final profile = _generateSquareProfile(
        maxDepth: 18.0,
        descentSeconds: 30,
        bottomSeconds: 600,
        ascentSeconds: 90,
      );
      final dive = Dive(
        id: 'test-dive',
        dateTime: DateTime(2025, 1, 1),
        profile: profile,
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          diverRepositoryProvider.overrideWithValue(_FakeDiverRepository()),
          settingsProvider.overrideWith((ref) => _SettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(diveProfileAnalysisProvider(dive));
      expect(result, isNotNull);
      expect(result!.ascentRates, isNotEmpty);
    });

    test('returns null for empty profile', () {
      final dive = Dive(
        id: 'empty-dive',
        dateTime: DateTime(2025, 1, 1),
        profile: const [],
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          diverRepositoryProvider.overrideWithValue(_FakeDiverRepository()),
          settingsProvider.overrideWith((ref) => _SettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(diveProfileAnalysisProvider(dive));
      expect(result, isNull);
    });

    test('always overlays the raw DC deco stop band (decoStopSource: computer '
        'is wired at this call site)', () {
      // diveProfileAnalysisProvider always prefers computer-reported data
      // (used by widgets that render a dive independently of the legend's
      // session toggles). 4.5 m is not a multiple of the 3 m stop spacing
      // the calculated curve quantizes to, and this profile is far too
      // shallow/brief to owe any calculated decompression, so 4.5 can only
      // reach the result if overlayComputerDecoData's decoStopSource
      // parameter is actually passed as computer at this call site.
      final profile = [
        const DiveProfilePoint(timestamp: 0, depth: 0),
        const DiveProfilePoint(timestamp: 30, depth: 20, ceiling: 4.5),
        const DiveProfilePoint(timestamp: 60, depth: 20, ceiling: 4.5),
        const DiveProfilePoint(timestamp: 90, depth: 0),
      ];
      final dive = Dive(
        id: 'dc-ceiling-dive',
        dateTime: DateTime(2025, 1, 1),
        profile: profile,
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          diverRepositoryProvider.overrideWithValue(_FakeDiverRepository()),
          settingsProvider.overrideWith((ref) => _SettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(diveProfileAnalysisProvider(dive));

      expect(result, isNotNull);
      expect(result!.decoStopCurve, [0.0, 4.5, 4.5, 0.0]);
    });

    test(
      'CCR dive analysis loads on the loop, not the first tank (issue #455)',
      () async {
        // 44 m square profile at setpoint 1.3, air diluent, EAN40 first tank.
        final profile = [
          for (final (t, d) in [
            (0, 0.0),
            (180, 44.0),
            (1200, 44.0),
            (2400, 44.0),
            (2700, 0.0),
          ])
            DiveProfilePoint(timestamp: t, depth: d, setpoint: 1.3),
        ];
        final ccrDive = makeDive(
          diveMode: DiveMode.ccr,
          profile: profile,
          tanks: const [
            DiveTank(id: 'bg', gasMix: GasMix(o2: 40), role: TankRole.backGas),
            DiveTank(id: 'dil', gasMix: GasMix(), role: TankRole.diluent),
          ],
        );
        // Identical dive analyzed as if the segments were absent (legacy
        // model): first tank EAN40 open circuit.
        final legacyDive = makeDive(
          diveMode: DiveMode.oc,
          profile: profile,
          tanks: const [
            DiveTank(id: 'bg', gasMix: GasMix(o2: 40), role: TankRole.backGas),
            DiveTank(id: 'dil', gasMix: GasMix(), role: TankRole.diluent),
          ],
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(_prefs),
            diverRepositoryProvider.overrideWithValue(_FakeDiverRepository()),
            settingsProvider.overrideWith((ref) => _SettingsNotifier(ref)),
          ],
        );
        addTearDown(container.dispose);

        final ccr = container.read(diveProfileAnalysisProvider(ccrDive));
        final legacy = container.read(diveProfileAnalysisProvider(legacyDive));

        expect(ccr, isNotNull);
        // Loop at 1.3 over air diluent at 44 m loads more N2 than OC EAN40:
        // the CCR TTS at the last bottom sample exceeds the legacy value.
        expect(ccr!.ttsCurve![3], greaterThan(legacy!.ttsCurve![3]));
      },
    );
  });

  group('buildAvailableGases forCcrBailout', () {
    final dive = makeDive(
      diveMode: DiveMode.ccr,
      tanks: const [
        DiveTank(id: 'dil', gasMix: GasMix(), role: TankRole.diluent),
        DiveTank(
          id: 'o2',
          gasMix: GasMix(o2: 100),
          role: TankRole.oxygenSupply,
        ),
        DiveTank(
          id: 'bail',
          gasMix: GasMix(o2: 21, he: 35),
          role: TankRole.bailout,
        ),
        DiveTank(id: 'deco', gasMix: GasMix(o2: 50), role: TankRole.deco),
      ],
    );

    for (final gasSet in AscentGasSet.values) {
      test('drops the diluent but keeps the O2 supply (${gasSet.name})', () {
        final gases = buildAvailableGases(
          dive,
          maxPpO2: 1.6,
          gasSet: gasSet,
          forCcrBailout: true,
        );
        expect(gases.map((g) => g.fO2), [
          closeTo(1.0, 1e-9),
          closeTo(0.21, 1e-9),
          closeTo(0.5, 1e-9),
        ]);
      });
    }

    test('uses only the given tanks', () {
      final gases = buildAvailableGases(
        dive,
        maxPpO2: 1.6,
        gasSet: AscentGasSet.allCarried,
        forCcrBailout: true,
        tanks: [dive.tanks[2]],
      );
      expect(gases.map((g) => g.fO2), [closeTo(0.21, 1e-9)]);
    });

    // An untagged (back gas) cylinder is read the way the CCR switch
    // classifier reads it: pure O2 is the O2 supply, anything else the
    // diluent.
    final untaggedDive = makeDive(
      diveMode: DiveMode.ccr,
      tanks: const [
        DiveTank(id: 'dil', gasMix: GasMix(o2: 32)),
        DiveTank(id: 'o2', gasMix: GasMix(o2: 100)),
        DiveTank(
          id: 'bail',
          gasMix: GasMix(o2: 21, he: 35),
          role: TankRole.bailout,
        ),
      ],
    );
    for (final gasSet in AscentGasSet.values) {
      test('reads untagged cylinders as the CCR roles (${gasSet.name})', () {
        final gases = buildAvailableGases(
          untaggedDive,
          maxPpO2: 1.6,
          gasSet: gasSet,
          forCcrBailout: true,
        );
        expect(gases.map((g) => g.fO2), [
          closeTo(1.0, 1e-9),
          closeTo(0.21, 1e-9),
        ]);
      });
    }
  });
}
