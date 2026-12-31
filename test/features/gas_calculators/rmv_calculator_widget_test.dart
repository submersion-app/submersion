import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/dive_search.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_picker_row.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/rmv_calculator_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv_calculator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

const _metric = AppSettings(
  hasAcceptedPlanningDisclaimer: true,
  gasModel: GasModel.ideal,
);
const _imperial = AppSettings(
  hasAcceptedPlanningDisclaimer: true,
  gasModel: GasModel.ideal,
  volumeUnit: VolumeUnit.cubicFeet,
  pressureUnit: PressureUnit.psi,
  depthUnit: DepthUnit.feet,
);

Finder _field(String label) => find.descendant(
  of: find.widgetWithText(RmvNumberField, label),
  matching: find.byType(TextField),
);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  AppSettings settings = _metric,
  ValueChanged<double>? onUseInPlan,
  Size size = const Size(800, 1600),
  Locale locale = const Locale('en'),
  List<Override> extraOverrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(settings),
  );
  final router = GoRouter(
    initialLocation: '/rmv',
    routes: [
      GoRoute(
        path: '/rmv',
        builder: (_, _) =>
            Scaffold(body: RmvCalculator(onUseInPlan: onUseInPlan)),
      ),
      GoRoute(
        path: '/planning/gas-calculators/consumption',
        builder: (_, _) => const Scaffold(body: Text('consumption page')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    testAppRouter(
      router: router,
      locale: locale,
      overrides: [...overrides.cast<Override>(), ...extraOverrides],
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(RmvCalculator)));
}

Future<void> _enter(WidgetTester tester, Map<String, String> values) async {
  for (final MapEntry(key: label, value: text) in values.entries) {
    await tester.enterText(_field(label), text);
  }
  await tester.pumpAndSettle();
}

const _example = {
  'Cylinder Size': '12',
  'Start Pressure': '200',
  'End Pressure': '50',
  'Dive Time': '45',
  'Average Depth': '15',
};

Dive _dive({DiveMode mode = DiveMode.oc, int cylinders = 1}) => Dive(
  id: 'd',
  dateTime: DateTime(2024),
  runtime: const Duration(minutes: 45),
  avgDepth: 15,
  diveMode: mode,
  tanks: [
    for (var i = 0; i < cylinders; i++)
      DiveTank(
        id: '$i',
        role: i == 0 ? TankRole.backGas : TankRole.stage,
        volume: 12,
        workingPressure: 232,
        startPressure: i < 2 ? 200 : null,
        endPressure: i < 2 ? 50 : null,
      ),
  ],
);

/// Records what the dive picker asks the logbook for.
class _PickerRepository implements DiveRepository {
  final loggedOnly = <bool>[];

  @override
  Future<List<DivePickerRow>> getDivePickerRows({
    String? diverId,
    String query = '',
    DiveSummaryCursor? cursor,
    int limit = kDivePickerPageSize,
    bool loggedOnly = false,
  }) async {
    this.loggedOnly.add(loggedOnly);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('asks for figures first, then shows RMV and SAC', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Enter the cylinder size'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget); // Choose a dive

    await _enter(tester, _example);

    expect(find.text('16.0 L/min'), findsOneWidget);
    expect(find.text('SAC: 1.33 bar/min'), findsOneWidget);
    expect(find.text('2.50 bar'), findsOneWidget);
  });

  testWidgets('swapped pressures are explained', (tester) async {
    await _pump(tester);
    await _enter(tester, {
      ..._example,
      'Start Pressure': '50',
      'End Pressure': '200',
    });

    expect(
      find.text('The end pressure must be lower than the start pressure.'),
      findsOneWidget,
    );
  });

  testWidgets('text that is no number clears the result', (tester) async {
    await _pump(tester);
    await _enter(tester, _example);
    await _enter(tester, {'Dive Time': '-'});

    expect(find.text('16.0 L/min'), findsNothing);
  });

  testWidgets('a negative pressure or depth gives no result', (tester) async {
    await _pump(tester);
    for (final label in ['End Pressure', 'Average Depth']) {
      await _enter(tester, {..._example, label: '-5'});

      expect(find.text('Enter 0 or more'), findsOneWidget);
      expect(find.text('Still missing: $label'), findsOneWidget);
    }
  });

  testWidgets('a time or size of 0 gives no result', (tester) async {
    await _pump(tester);
    for (final label in ['Dive Time', 'Cylinder Size']) {
      await _enter(tester, {..._example, label: '0'});

      expect(find.text('Must be greater than 0'), findsOneWidget);
      expect(find.text('Still missing: $label'), findsOneWidget);
    }
  });

  testWidgets('a cylinder chip fills in the size', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '15 L'));
    await tester.pumpAndSettle();

    expect(_text(tester, 'Cylinder Size'), '15');
  });

  testWidgets('imperial figures size the cylinder by its rating', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    // "80 cuft at 3000 psi" is an AL80: 11.1 L of water.
    await _enter(tester, {
      'Cylinder Size': '80',
      'Working pressure': '3000',
      'Start Pressure': '3000',
      'End Pressure': '1000',
      'Dive Time': '40',
      'Average Depth': '50',
    });

    final inputs = container.read(rmvCalculatorProvider).inputs;
    expect(inputs.cylinders.single.volumeLiters, closeTo(11.1, 0.05));
    expect(inputs.avgDepthMeters, closeTo(15.24, 0.01));
    expect(find.textContaining('cuft/min'), findsWidgets);
  });

  testWidgets('a dive fills in the fields and can be let go of', (
    tester,
  ) async {
    final container = await _pump(tester);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(), label: '#7 Example');
    await tester.pumpAndSettle();

    expect(find.text('#7 Example'), findsOneWidget);
    expect(_text(tester, 'Start Pressure'), '200');
    expect(find.text('16.0 L/min'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear the dive'));
    await tester.pumpAndSettle();
    expect(find.text('#7 Example'), findsNothing);
    expect(_text(tester, 'Start Pressure'), '');
  });

  testWidgets('says that time at the surface was left out of a dive', (
    tester,
  ) async {
    final note = find.textContaining('leave out time at the surface');
    final container = await _pump(tester);
    final notifier = container.read(rmvCalculatorProvider.notifier);
    notifier.useDive(_dive(), label: '#7');
    await tester.pumpAndSettle();
    expect(note, findsNothing);

    notifier.useDive(
      _dive().copyWith(
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 60, depth: 15),
          DiveProfilePoint(timestamp: 1740, depth: 15),
          DiveProfilePoint(timestamp: 1800, depth: 0),
          DiveProfilePoint(timestamp: 2700, depth: 0),
        ],
      ),
      label: '#8',
    );
    await tester.pumpAndSettle();
    expect(note, findsOneWidget);
  });

  testWidgets('surface minutes are shown apart from time and depth', (
    tester,
  ) async {
    final note = find.text('Breathed at the surface: 10.0 min');
    final container = await _pump(tester, size: const Size(800, 2400));
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(
          _dive().copyWith(
            tanks: const [
              DiveTank(
                id: 'a',
                startPressure: 200,
                endPressure: 50,
                surfaceBreathingDuration: Duration(minutes: 10),
              ),
            ],
          ),
          label: '#7',
        );
    await tester.pumpAndSettle();
    await _enter(tester, {'Cylinder Size': '12'});

    expect(_text(tester, 'Dive Time'), '45');
    expect(_text(tester, 'Average Depth'), '15');
    expect(note, findsOneWidget);
    // 1800 L / (45 min x 2.50 bar + 10 min x 1.00 bar) = 14.7 L/min
    expect(find.text('14.7 L/min'), findsOneWidget);
    expect(find.text('45.0 min'), findsOneWidget);
    expect(find.text('2.50 bar'), findsOneWidget);
    expect(find.text('10.0 min'), findsOneWidget);
    expect(find.text('1.00 bar'), findsOneWidget);
    expect(find.textContaining('surface pressure)'), findsOneWidget);

    // They stay beside a corrected depth, and go once the cylinder gave none.
    await _enter(tester, {'Average Depth': '16'});
    expect(note, findsOneWidget);
    await _enter(tester, {'End Pressure': '200'});
    expect(note, findsNothing);
  });

  testWidgets('a dive without surface minutes says nothing about them', (
    tester,
  ) async {
    await _pump(tester);
    await _enter(tester, _example);

    expect(find.textContaining('Breathed at the surface'), findsNothing);
    expect(
      find.text('RMV = gas used \u00f7 (dive time \u00d7 ambient pressure)'),
      findsOneWidget,
    );
  });

  testWidgets('offers only dives that were logged', (tester) async {
    final repository = _PickerRepository();
    await _pump(
      tester,
      extraOverrides: [
        diveRepositoryProvider.overrideWithValue(repository),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
      ],
    );
    await tester.tap(find.text('Choose a dive'));
    await tester.pumpAndSettle();

    expect(repository.loggedOnly, [true]);
  });

  testWidgets('every cylinder of a dive is listed, an idle one marked', (
    tester,
  ) async {
    final container = await _pump(tester, size: const Size(800, 2400));
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(cylinders: 3), label: '#7');
    await tester.pumpAndSettle();

    expect(find.text('Cylinder 3'), findsOneWidget);
    expect(find.textContaining('Not counted'), findsOneWidget);
    expect(find.text('32.0 L/min'), findsOneWidget);
    // Above the Consumption slider's 30 L/min: said, not cut down to 30.
    expect(find.textContaining('above the range'), findsOneWidget);
  });

  testWidgets('a rebreather dive explains why there is no RMV', (tester) async {
    final container = await _pump(tester);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(mode: DiveMode.ccr), label: '#7');
    await tester.pumpAndSettle();

    expect(find.textContaining('rebreather dive'), findsOneWidget);
    expect(find.byType(RmvNumberField), findsNothing);
  });

  testWidgets('a surface-supplied dive names its supply', (tester) async {
    final container = await _pump(tester);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(
          _dive().copyWith(
            tanks: const [DiveTank(id: 'h', role: TankRole.surfaceSupply)],
          ),
          label: '#7',
        );
    await tester.pumpAndSettle();

    expect(find.textContaining('fed from the surface'), findsOneWidget);
    expect(find.textContaining('Hydrotank'), findsNothing);
    expect(find.byType(RmvNumberField), findsNothing);
  });

  testWidgets('says that typed figures count as air under real gas', (
    tester,
  ) async {
    final note = find.textContaining('count as air');
    final container = await _pump(
      tester,
      settings: _metric.copyWith(gasModel: GasModel.real),
    );
    expect(note, findsOneWidget);

    // A chosen dive brings its own mix.
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(), label: '#7');
    await tester.pumpAndSettle();
    expect(note, findsNothing);
  });

  testWidgets('leaves the gas out while the mix makes no difference', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.textContaining('count as air'), findsNothing);
  });

  testWidgets('an unused cylinder can be put back after a try', (tester) async {
    final container = await _pump(tester, size: const Size(800, 2400));
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(cylinders: 3), label: '#7');
    await tester.pumpAndSettle();
    final ponyStart = _field('Start Pressure').at(2);

    await tester.enterText(ponyStart, '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Still missing: Cylinder 3'), findsOneWidget);

    await tester.enterText(ponyStart, '');
    await tester.pumpAndSettle();
    expect(find.text('32.0 L/min'), findsOneWidget);
  });

  testWidgets('a capacity typed for an unused cylinder asks for its rating', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      settings: _imperial,
      size: const Size(800, 2400),
    );
    final dive = _dive(cylinders: 2);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(
          dive.copyWith(
            tanks: [
              dive.tanks.first,
              const DiveTank(
                id: 'stage',
                role: TankRole.stage,
                startPressure: 200,
                endPressure: 50,
              ),
            ],
          ),
          label: '#7',
        );
    await tester.pumpAndSettle();
    final hint = find.textContaining('Still missing');
    final stageSize = _field('Cylinder Size').at(1);
    final toConsumption = find.textContaining('Plan gas use');
    expect(hint, findsNothing);
    expect(find.text('0.57 cuft/min'), findsOneWidget);
    expect(toConsumption, findsOneWidget);

    await tester.enterText(stageSize, '80');
    await tester.pumpAndSettle();
    expect(
      find.text('Still missing: Cylinder 2: Working pressure'),
      findsOneWidget,
    );
    expect(toConsumption, findsNothing);

    await tester.enterText(stageSize, '');
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(toConsumption, findsOneWidget);

    await tester.enterText(stageSize, '80');
    await tester.enterText(_field('Working pressure').at(1), '3000');
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    // 1800 L from the first and 1665 L from the stage, an AL80 of 11.1 L.
    expect(find.text('1.09 cuft/min'), findsOneWidget);
  });

  testWidgets('hands the RMV to Consumption, rounded up to a step', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _enter(tester, {..._example, 'Dive Time': '44'}); // 16.36 L/min
    final button = find.text('Plan gas use with 17.0 L/min');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('consumption page'), findsOneWidget);
    expect(container.read(consumptionSacProvider), 17);
  });

  testWidgets('hands the exact RMV to the plan it was opened from', (
    tester,
  ) async {
    double? used;
    await _pump(tester, onUseInPlan: (v) => used = v);
    await _enter(tester, {..._example, 'Dive Time': '44'});
    await tester.tap(find.text('Use in plan'));

    expect(used, closeTo(1800 / 44 / 2.5, 1e-9));
  });

  testWidgets('names what is missing, the working pressure included', (
    tester,
  ) async {
    await _pump(tester, settings: _imperial);
    await _enter(tester, {
      'Cylinder Size': '80',
      'Start Pressure': '3000',
      'End Pressure': '1000',
      'Dive Time': '40',
      'Average Depth': '50',
    });

    expect(find.text('Still missing: Working pressure'), findsOneWidget);
  });

  testWidgets('a corrected working pressure keeps the logged water volume', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(
          _dive().copyWith(
            tanks: const [
              DiveTank(
                id: 'a',
                volume: 12.9,
                startPressure: 200,
                endPressure: 50,
              ),
            ],
          ),
          label: '#7',
        );
    await tester.pumpAndSettle();
    final before = _text(tester, 'Cylinder Size');
    await _enter(tester, {'Working pressure': '3442'});

    expect(
      container
          .read(rmvCalculatorProvider)
          .inputs
          .cylinders
          .single
          .volumeLiters,
      12.9,
    );
    expect(_text(tester, 'Cylinder Size'), isNot(before));
  });

  testWidgets('a size typed beside a cleared working pressure is not used', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(), label: '#7');
    await tester.pumpAndSettle();
    await _enter(tester, {'Working pressure': ''});
    await _enter(tester, {'Cylinder Size': '100'});

    expect(find.text('Still missing: Working pressure'), findsOneWidget);
  });

  testWidgets('a cleared working pressure stays empty when the pair stacks', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(), label: '#7');
    await tester.pumpAndSettle();
    await _enter(tester, {'Working pressure': ''});

    tester.view.physicalSize = const Size(360, 1600);
    await tester.pumpAndSettle();

    expect(_text(tester, 'Working pressure'), '');
  });

  testWidgets('a cylinder logged with a rating of 0 can be resized', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(
          _dive().copyWith(
            tanks: const [
              DiveTank(
                id: 'a',
                volume: 12.9,
                workingPressure: 0,
                startPressure: 200,
                endPressure: 50,
              ),
            ],
          ),
          label: '#7',
        );
    await tester.pumpAndSettle();
    expect(_text(tester, 'Cylinder Size'), '91.1');

    await _enter(tester, {'Cylinder Size': '80'});

    expect(tester.takeException(), isNull);
    expect(
      container
          .read(rmvCalculatorProvider)
          .inputs
          .cylinders
          .single
          .volumeLiters,
      closeTo(80 * 28.3168 / 200, 1e-6),
    );
  });

  testWidgets('a cylinder chip keeps its capacity at another rating', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pumpAndSettle();
    final capacity = _text(tester, 'Cylinder Size');
    double? volume() => container
        .read(rmvCalculatorProvider)
        .inputs
        .cylinders
        .single
        .volumeLiters;
    final before = volume()!;
    await _enter(tester, {'Working pressure': '2640'});

    expect(_text(tester, 'Cylinder Size'), capacity);
    expect(volume(), greaterThan(before));
  });

  testWidgets('names the size a diver using liters does not see', (
    tester,
  ) async {
    final container = await _pump(tester);
    container.read(rmvCalculatorProvider.notifier).setSize(0, ratedCuft: 80);
    await _enter(tester, {
      'Start Pressure': '200',
      'End Pressure': '50',
      'Dive Time': '45',
      'Average Depth': '15',
    });

    expect(find.text('Still missing: Cylinder Size'), findsOneWidget);
  });

  testWidgets('the steps lead to the RMV for a diver using psi', (
    tester,
  ) async {
    final container = await _pump(tester, settings: _imperial);
    container
        .read(rmvCalculatorProvider.notifier)
        .useDive(_dive(), label: '#7');
    await tester.pumpAndSettle();

    // 63.6 cuft / (45 min x 2.50) = 0.57 cuft/min
    expect(find.text('63.6 cuft'), findsOneWidget);
    expect(find.text('2.50 bar'), findsOneWidget);
    expect(find.text('0.57 cuft/min'), findsOneWidget);
  });

  testWidgets('another diver starts with empty fields', (tester) async {
    final container = await _pump(tester);
    await _enter(tester, _example);
    container.invalidate(rmvCalculatorProvider);
    await tester.pumpAndSettle();

    expect(_text(tester, 'Start Pressure'), '');
    expect(find.text('16.0 L/min'), findsNothing);
  });

  for (final locale in ['de', 'fr', 'hu', 'ar']) {
    testWidgets('fits a 320 px phone in $locale', (tester) async {
      final container = await _pump(
        tester,
        size: const Size(320, 700),
        locale: Locale(locale),
      );
      container
          .read(rmvCalculatorProvider.notifier)
          .useDive(_dive(cylinders: 2), label: '#12345 ${'Long name ' * 8}');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  }
}
