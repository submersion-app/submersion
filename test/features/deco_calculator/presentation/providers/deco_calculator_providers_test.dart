import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier({double? descentRate, double ccrSetpointHigh = 1.3})
    : super(
        const AppSettings().copyWith(
          plannerDescentRate: descentRate,
          ccrSetpointHigh: ccrSetpointHigh,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderContainer _container({
  required double depth,
  required double o2,
  double he = 0,
  double? altitude,
  WaterType? waterType,
  double? descentRate,
  double ccrSetpointHigh = 1.3,
}) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _TestSettingsNotifier(
          descentRate: descentRate,
          ccrSetpointHigh: ccrSetpointHigh,
        ),
      ),
    ],
  );
  container.read(calcDepthProvider.notifier).state = depth;
  container.read(calcO2Provider.notifier).state = o2;
  container.read(calcHeProvider.notifier).state = he;
  container.read(calcAltitudeProvider.notifier).state = altitude;
  container.read(calcWaterTypeProvider.notifier).state = waterType;
  return container;
}

void main() {
  test('CCR setpoint starts from the Settings high setpoint', () {
    final container = _container(depth: 30, o2: 21, ccrSetpointHigh: 1.4);
    addTearDown(container.dispose);

    expect(container.read(calcSetpointProvider), 1.4);
  });

  test('CCR uses the fixed setpoint instead of the diluent composition', () {
    final container = _container(depth: 30, o2: 10, he: 50);
    addTearDown(container.dispose);
    container.read(calcModeProvider.notifier).state = DecoCalculatorMode.ccr;
    container.read(calcSetpointProvider.notifier).state = 1.3;

    expect(container.read(calcPpO2Provider), closeTo(1.3, 1e-12));

    final ccrLoading = container
        .read(calcDecoStatusProvider)
        .compartments
        .first
        .currentPN2;
    container.read(calcModeProvider.notifier).state = DecoCalculatorMode.oc;
    final ocLoading = container
        .read(calcDecoStatusProvider)
        .compartments
        .first
        .currentPN2;
    expect(ocLoading, isNot(closeTo(ccrLoading, 1e-12)));
  });

  // Issue #5183: the time counts from leaving the surface, as the logbook,
  // the tables and the planner's quick plan count bottom time.
  group('the calculator time includes the descent', () {
    int ndlAfter({required int minutes, double? descentRate}) {
      final container = _container(depth: 40, o2: 21, descentRate: descentRate);
      addTearDown(container.dispose);
      container.read(calcTimeProvider.notifier).state = minutes;
      return container.read(calcDecoStatusProvider).ndlSeconds;
    }

    int ndlWithInstantDescent(int minutes) {
      final container = _container(depth: 40, o2: 21);
      addTearDown(container.dispose);
      final algorithm = BuhlmannAlgorithm(
        gfLow: container.read(gfLowDecimalProvider),
        gfHigh: container.read(gfHighDecimalProvider),
      )..calculateSegment(depthMeters: 40, durationSeconds: minutes * 60);
      return algorithm.getDecoStatus(currentDepth: 40).ndlSeconds;
    }

    test('less time at depth than the whole time, so a longer NDL', () {
      expect(ndlAfter(minutes: 5), greaterThan(ndlWithInstantDescent(5)));
    });

    test('a slower descent leaves less time at depth', () {
      expect(
        ndlAfter(minutes: 8, descentRate: 9),
        greaterThan(ndlAfter(minutes: 8, descentRate: 18)),
      );
    });

    test('a time shorter than the descent is raised to the shortest bottom '
        'time, as the quick plan raises it', () {
      // 40 m at 18 m/min takes 2:13: 3 min down, plus a full minute.
      final container = _container(depth: 40, o2: 21);
      addTearDown(container.dispose);
      container.read(calcTimeProvider.notifier).state = 1;
      expect(container.read(calcEffectiveTimeProvider), 4);
      expect(ndlAfter(minutes: 1), ndlAfter(minutes: 4));
    });
  });

  // Issue #4299: the Gas Safety card read 1 bar and 10 m per bar while the
  // decompression result beside it used the selected altitude and water.
  group('calculator gas values follow the selected environment', () {
    test('EAN36 at 35 m in a 3000 m fresh-water lake', () {
      final container = _container(
        depth: 35,
        o2: 36,
        altitude: 3000,
        waterType: WaterType.fresh,
      );
      addTearDown(container.dispose);
      final env = container.read(calcEnvironmentProvider);

      final ppO2 = container.read(calcPpO2Provider);
      expect(ppO2, closeTo(env.pressureAtDepth(35) * 0.36, 1e-12));
      // The flat model read 1.62 bar, over the 1.6 bar danger line.
      expect(ppO2, lessThan(1.6));

      expect(
        container.read(calcMODProvider),
        closeTo(env.depthAtPressure(1.4 / 0.36), 1e-9),
      );
    });

    test('oxygen at 6 m in salt water below sea level', () {
      final container = _container(
        depth: 6,
        o2: 100,
        altitude: -430,
        waterType: WaterType.salt,
      );
      addTearDown(container.dispose);
      final env = container.read(calcEnvironmentProvider);

      final ppO2 = container.read(calcPpO2Provider);
      expect(ppO2, closeTo(env.pressureAtDepth(6), 1e-12));
      // The flat model read exactly 1.60 bar, under the danger line.
      expect(ppO2, greaterThan(1.6));
    });

    test('END of a trimix at altitude reads the same water', () {
      final container = _container(
        depth: 60,
        o2: 21,
        he: 35,
        altitude: 3000,
        waterType: WaterType.fresh,
      );
      addTearDown(container.dispose);
      final env = container.read(calcEnvironmentProvider);

      expect(
        container.read(calcENDProvider),
        closeTo(env.depthAtPressure(env.pressureAtDepth(60) * 0.65), 1e-9),
      );
    });

    test('with no altitude or water chosen the values are unchanged', () {
      final container = _container(depth: 35, o2: 36);
      addTearDown(container.dispose);

      expect(container.read(calcEnvironmentProvider), DiveEnvironment.standard);
      expect(container.read(calcPpO2Provider), closeTo(1.62, 1e-12));
      expect(
        container.read(calcMODProvider),
        closeTo((1.4 / 0.36 - 1) * 10, 1e-9),
      );
    });
  });
}
