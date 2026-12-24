import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/data/services/estimated_tank_pressure_synthesizer.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A chart state whose preset in effect has estimated pressure off.
class _EstimatesOffLegend extends ProfileLegend {
  @override
  ProfileLegendState build() =>
      super.build().copyWith(showEstimatedTankPressure: false);
}

void main() {
  test('augments real map with an estimated line for a manual tank', () async {
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      tanks: const [
        DiveTank(
          id: 't1',
          gasMix: GasMix(o2: 21),
          startPressure: 200,
          endPressure: 60,
        ),
      ],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 1800, depth: 0),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tankPressuresProvider(
          'd1',
        ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, {'t1'});
    expect(result.pressures['t1']!.first.pressure, 200);
    expect(result.pressures['t1']!.last.pressure, 60);
  });

  test('does not estimate pressures for a gauge dive', () async {
    // Issue #731: a gauge (bottom-timer) dive models no gas, so a synthesized
    // pressure trace would be fabricated data rather than a measurement.
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      diveMode: DiveMode.gauge,
      tanks: const [
        DiveTank(
          id: 't1',
          gasMix: GasMix(o2: 21),
          startPressure: 200,
          endPressure: 60,
        ),
      ],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 1800, depth: 0),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tankPressuresProvider(
          'd1',
        ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, isEmpty);
    expect(result.pressures, isEmpty);
  });

  test('keeps real transmitter pressures on a gauge dive', () async {
    // Only the synthesized line is suppressed; measured air-integrated data
    // is real and still plots.
    const real = <String, List<TankPressurePoint>>{
      't1': [
        TankPressurePoint(tankId: 't1', timestamp: 0, pressure: 200),
        TankPressurePoint(tankId: 't1', timestamp: 1800, pressure: 60),
      ],
    };
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      diveMode: DiveMode.gauge,
      tanks: const [
        DiveTank(
          id: 't1',
          gasMix: GasMix(o2: 21),
          startPressure: 200,
          endPressure: 60,
        ),
      ],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 1800, depth: 0),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tankPressuresProvider('d1').overrideWith((ref) async => real),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, isEmpty);
    expect(result.pressures['t1'], hasLength(2));
  });

  test(
    'does not estimate pressures when the diver turned estimates off',
    () async {
      // Issue #731: the estimated line had no off switch. With the preference
      // off the series is never synthesized, so no legend chip, tooltip row, or
      // "(est.)" label appears anywhere.
      final dive = Dive(
        id: 'd1',
        dateTime: DateTime(2026, 1, 1),
        tanks: const [
          DiveTank(
            id: 't1',
            gasMix: GasMix(o2: 21),
            startPressure: 200,
            endPressure: 60,
          ),
        ],
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 1800, depth: 0),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              const AppSettings(defaultShowEstimatedTankPressure: false),
            ),
          ),
          tankPressuresProvider(
            'd1',
          ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
          diveProvider('d1').overrideWith((ref) async => dive),
          gasSwitchesProvider(
            'd1',
          ).overrideWith((ref) async => <GasSwitchWithTank>[]),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        estimatedTankPressuresProvider('d1').future,
      );

      expect(result.estimatedTankIds, isEmpty);
      expect(result.pressures, isEmpty);
    },
  );

  test(
    'follows the chart state, not the default, once a preset turned it off',
    () async {
      // Issue #5504: estimated pressure is one of a chart preset's switches,
      // so the preset in effect decides, whatever the Default preset says.
      final dive = Dive(
        id: 'd1',
        dateTime: DateTime(2026, 1, 1),
        tanks: const [
          DiveTank(
            id: 't1',
            gasMix: GasMix(o2: 21),
            startPressure: 200,
            endPressure: 60,
          ),
        ],
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 1800, depth: 0),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              const AppSettings(defaultShowEstimatedTankPressure: true),
            ),
          ),
          profileLegendProvider.overrideWith(_EstimatesOffLegend.new),
          tankPressuresProvider(
            'd1',
          ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
          diveProvider('d1').overrideWith((ref) async => dive),
          gasSwitchesProvider(
            'd1',
          ).overrideWith((ref) async => <GasSwitchWithTank>[]),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        estimatedTankPressuresProvider('d1').future,
      );

      expect(result.estimatedTankIds, isEmpty);
    },
  );

  test('estimates pressures when the preference is left on', () async {
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      tanks: const [
        DiveTank(
          id: 't1',
          gasMix: GasMix(o2: 21),
          startPressure: 200,
          endPressure: 60,
        ),
      ],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 1800, depth: 0),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(
            const AppSettings(defaultShowEstimatedTankPressure: true),
          ),
        ),
        tankPressuresProvider(
          'd1',
        ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, {'t1'});
  });

  test('estimates pressures by default', () async {
    expect(const AppSettings().defaultShowEstimatedTankPressure, isTrue);
  });

  test('builds on the active source\'s pressures, not the union', () async {
    // Two computers on one transmitter (#543's pressure twin): the union
    // interleaves both computers' readings on t1, the active-source read
    // keeps one. The chart draws this provider, so it must start from the
    // scoped map or the fuzzy union comes straight back.
    const scoped = <String, List<TankPressurePoint>>{
      't1': [
        TankPressurePoint(tankId: 't1', timestamp: 2, pressure: 225.5),
        TankPressurePoint(tankId: 't1', timestamp: 4, pressure: 225.0),
      ],
    };
    const union = <String, List<TankPressurePoint>>{
      't1': [
        TankPressurePoint(tankId: 't1', timestamp: 2, pressure: 225.5),
        TankPressurePoint(tankId: 't1', timestamp: 3, pressure: 223.5),
        TankPressurePoint(tankId: 't1', timestamp: 4, pressure: 225.0),
        TankPressurePoint(tankId: 't1', timestamp: 5, pressure: 223.3),
      ],
    };
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 5, 6),
      tanks: const [DiveTank(id: 't1', gasMix: GasMix(o2: 32))],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 6, depth: 0),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tankPressuresProvider('d1').overrideWith((ref) async => union),
        activeSourceTankPressuresProvider(
          'd1',
        ).overrideWith((ref) async => scoped),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, isEmpty);
    expect(result.pressures['t1']!.map((p) => p.timestamp), [2, 4]);
  });

  test('passes the real map through when the dive no longer exists', () async {
    // A deleted dive mid-navigation: nothing to estimate against, so the
    // measured series (if any) are returned unchanged and nothing is marked
    // as an estimate.
    const real = <String, List<TankPressurePoint>>{
      't1': [TankPressurePoint(tankId: 't1', timestamp: 0, pressure: 200)],
    };
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        activeSourceTankPressuresProvider(
          'd1',
        ).overrideWith((ref) async => real),
        diveProvider('d1').overrideWith((ref) async => null),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );

    expect(result.estimatedTankIds, isEmpty);
    expect(result.pressures, same(real));
  });

  group('windows from the drawn computer\'s own switches (#4300)', () {
    GasSwitchWithTank change(String computer, int time, String tankId) =>
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'switch-$computer-$tankId',
            diveId: 'd1',
            timestamp: time,
            tankId: tankId,
            computerId: computer,
            createdAt: DateTime.utc(2026),
          ),
          tankName: tankId,
          gasMix: 'EAN50',
          o2Fraction: 0.5,
        );

    Future<EstimatedTankPressures> estimate({
      required Dive dive,
      required List<GasSwitchWithTank> switches,
      SourceProfile? active,
    }) async {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          activeSourceTankPressuresProvider(
            'd1',
          ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
          activeSourceProfileProvider('d1').overrideWith((ref) => active),
          diveProvider('d1').overrideWith((ref) async => dive),
          gasSwitchesProvider('d1').overrideWith((ref) async => switches),
        ],
      );
      addTearDown(container.dispose);
      return container.read(estimatedTankPressuresProvider('d1').future);
    }

    /// The last moment [points] still reads [start]: where the drop begins.
    int dropStart(List<TankPressurePoint> points, double start) => points
        .where((p) => p.pressure == start)
        .map((p) => p.timestamp)
        .reduce((a, b) => a > b ? a : b);

    test(
      'another computer\'s earlier switch does not start the drop',
      () async {
        const profile = [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 1200, depth: 0),
        ];
        final dive = Dive(
          id: 'd1',
          dateTime: DateTime(2026, 1, 1),
          tanks: const [
            DiveTank(
              id: 'air',
              computerId: 'computer-a',
              sharedComputerIds: ['computer-b'],
              gasMix: GasMix(o2: 21),
              startPressure: 200,
              endPressure: 100,
            ),
            DiveTank(
              id: 'deco',
              computerId: 'computer-a',
              sharedComputerIds: ['computer-b'],
              gasMix: GasMix(o2: 50),
              role: TankRole.deco,
              order: 1,
              startPressure: 200,
              endPressure: 150,
            ),
          ],
          profile: profile,
        );

        final result = await estimate(
          dive: dive,
          switches: [
            change('computer-b', 600, 'deco'),
            change('computer-a', 900, 'deco'),
          ],
          active: const SourceProfile(
            sourceId: 's-a',
            computerId: 'computer-a',
            isEdited: false,
            points: profile,
          ),
        );

        expect(dropStart(result.pressures['deco']!, 200), 900);
      },
    );

    test(
      'spans the drawn computer\'s own recording, not the merged one',
      () async {
        // The merged profile runs to 1200 s, but A's recording, the series the
        // chart draws, ends at 1000 s: the estimate must end with it.
        final dive = Dive(
          id: 'd1',
          dateTime: DateTime(2026, 1, 1),
          tanks: const [
            DiveTank(
              id: 'air',
              computerId: 'computer-a',
              gasMix: GasMix(o2: 21),
              startPressure: 200,
              endPressure: 100,
            ),
          ],
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0),
            DiveProfilePoint(timestamp: 1200, depth: 0),
          ],
        );

        final result = await estimate(
          dive: dive,
          switches: const [],
          active: const SourceProfile(
            sourceId: 's-a',
            computerId: 'computer-a',
            isEdited: false,
            points: [
              DiveProfilePoint(timestamp: 10, depth: 0),
              DiveProfilePoint(timestamp: 1000, depth: 0),
            ],
          ),
        );

        expect(result.pressures['air']!.last.timestamp, 1000);
      },
    );

    test(
      'an open-circuit dive starts on the back gas, not the diluent',
      () async {
        // Off the loop a diluent tag does not take the start, as on the chart's
        // gas strip, so the back gas is breathed until the switch at 600 s.
        final dive = Dive(
          id: 'd1',
          dateTime: DateTime(2026, 1, 1),
          diveMode: DiveMode.oc,
          tanks: const [
            DiveTank(
              id: 'dil',
              gasMix: GasMix(o2: 10, he: 50),
              role: TankRole.diluent,
              startPressure: 200,
              endPressure: 180,
            ),
            DiveTank(
              id: 'back',
              gasMix: GasMix(o2: 21),
              order: 1,
              startPressure: 200,
              endPressure: 120,
            ),
            DiveTank(
              id: 'deco',
              gasMix: GasMix(o2: 50),
              role: TankRole.deco,
              order: 2,
              startPressure: 200,
              endPressure: 150,
            ),
          ],
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0),
            DiveProfilePoint(timestamp: 1200, depth: 0),
          ],
        );

        final result = await estimate(
          dive: dive,
          switches: [change('computer-a', 600, 'deco')],
        );

        final back = result.pressures['back']!;
        expect(
          back.firstWhere((p) => p.pressure == 120).timestamp,
          600,
          reason: 'the back gas is breathed from the start until the switch',
        );
      },
    );
  });

  test('draws no pressure line for a hose row (#5753)', () async {
    // A downloaded cylinder the diver made a surface supply hose keeps its
    // recorded series in the database, but a hose has no pressure to draw.
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      tanks: const [
        DiveTank(id: 'h', gasMix: GasMix(o2: 21), role: TankRole.surfaceSupply),
        DiveTank(
          id: 'b',
          gasMix: GasMix(o2: 21),
          role: TankRole.bailout,
          startPressure: 200,
          endPressure: 195,
        ),
      ],
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 1800, depth: 0),
      ],
    );
    const series = <String, List<TankPressurePoint>>{
      'h': [
        TankPressurePoint(tankId: 'h', timestamp: 0, pressure: 200),
        TankPressurePoint(tankId: 'h', timestamp: 1800, pressure: 170),
      ],
    };
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tankPressuresProvider('d1').overrideWith((ref) async => series),
        diveProvider('d1').overrideWith((ref) async => dive),
        gasSwitchesProvider(
          'd1',
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      ],
    );
    addTearDown(container.dispose);

    final measured = await container.read(
      activeSourceTankPressuresProvider('d1').future,
    );
    expect(measured.containsKey('h'), isFalse);
    final result = await container.read(
      estimatedTankPressuresProvider('d1').future,
    );
    expect(result.pressures.containsKey('h'), isFalse);
    expect(result.estimatedTankIds, {'b'});
  });

  test('a failed pressure read is the provider\'s error, not an unhandled '
      'one (#5753)', () async {
    // The query fails while the dive's hose ids are still loading: its
    // error must reach the provider, not escape as an unhandled one.
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final dive = Completer<Dive?>();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        diveProvider('d1').overrideWith((ref) => dive.future),
        activeSourceProfileProvider('d1').overrideWith(
          (ref) => const SourceProfile(
            sourceId: 's1',
            computerId: 'c1',
            isEdited: false,
            points: [],
          ),
        ),
        tankPressureRepositoryProvider.overrideWithValue(_FailingPressures()),
      ],
    );
    addTearDown(container.dispose);

    final read = container.read(activeSourceTankPressuresProvider('d1').future);
    await Future<void>.delayed(Duration.zero);
    dive.complete(null);

    await expectLater(read, throwsA(isA<StateError>()));
  });
}

class _FailingPressures implements TankPressureRepository {
  @override
  Future<Map<String, List<TankPressurePoint>>> getTankPressuresForComputer(
    String diveId,
    String? computerId, {
    String? sourceId,
  }) => Future.error(StateError('read failed'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
