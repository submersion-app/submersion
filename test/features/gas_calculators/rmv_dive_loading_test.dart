import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/dive_search.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_picker_row.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_calculators_page.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/rmv_calculator_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv_calculator.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

/// Two dives whose loading the test finishes by hand, in any order.
class _SlowRepository implements DiveRepository {
  final loads = <String, Completer<Dive?>>{};

  @override
  Future<List<DivePickerRow>> getDivePickerRows({
    String? diverId,
    String query = '',
    DiveSummaryCursor? cursor,
    int limit = kDivePickerPageSize,
    bool loggedOnly = false,
  }) async => [
    for (final name in ['Reef', 'Wreck'])
      DivePickerRow(
        id: name,
        name: name,
        dateTime: DateTime.utc(2024, 5, 1),
        sortTimestamp: 0,
      ),
  ];

  @override
  Future<Dive?> getDiveById(String id) =>
      (loads[id] = Completer<Dive?>()).future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Dive _dive({required double start}) => Dive(
  id: 'd',
  dateTime: DateTime.utc(2024),
  runtime: const Duration(minutes: 45),
  avgDepth: 15,
  tanks: [DiveTank(id: 'a', volume: 12, startPressure: start, endPressure: 50)],
);

void main() {
  late _SlowRepository repository;
  late ProviderContainer container;

  RmvCalculatorState state() => container.read(rmvCalculatorProvider);
  double? start() => state().inputs.cylinders.first.startBar;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = _SlowRepository();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          diveRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        ],
        child: const RmvCalculator(),
      ),
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(RmvCalculator)),
    );
  }

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.text('Choose a dive'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(name));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester, String name, Dive? dive) async {
    repository.loads[name]!.complete(dive);
    await tester.pumpAndSettle();
  }

  testWidgets('fills in the chosen dive', (tester) async {
    await pump(tester);
    await choose(tester, 'Reef');
    await finish(tester, 'Reef', _dive(start: 210));

    expect(state().diveLabel, startsWith('Reef'));
    expect(start(), 210);
  });

  testWidgets('a slow dive does not replace the one chosen after it', (
    tester,
  ) async {
    await pump(tester);
    await choose(tester, 'Reef');
    await choose(tester, 'Wreck');
    await finish(tester, 'Wreck', _dive(start: 180));
    await finish(tester, 'Reef', _dive(start: 210));

    expect(state().diveLabel, startsWith('Wreck'));
    expect(start(), 180);
  });

  testWidgets('a slow dive does not fill a calculator reset meanwhile', (
    tester,
  ) async {
    await pump(tester);
    await choose(tester, 'Reef');
    container.read(rmvCalculatorProvider.notifier).reset();
    await finish(tester, 'Reef', _dive(start: 210));

    expect(state().diveLabel, isNull);
    expect(start(), isNull);
  });

  testWidgets('a slow dive does not reach the next diver', (tester) async {
    await pump(tester);
    await choose(tester, 'Reef');
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver('someone-else');
    await tester.pumpAndSettle();
    await finish(tester, 'Reef', _dive(start: 210));

    expect(state().diveLabel, isNull);
    expect(start(), isNull);
  });

  // The narrow layout shows the calculator list, so the card that opened the
  // dive list is gone by the time a dive is tapped.
  testWidgets('a tablet turned while choosing still loads the dive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1210, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = _SlowRepository();
    final router = GoRouter(
      initialLocation: '$kGasCalculatorsRoutePrefix?calc=rmv',
      routes: [
        GoRoute(
          path: kGasCalculatorsRoutePrefix,
          builder: (_, _) => const GasCalculatorsPage(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          diveRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        ].cast(),
      ),
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(RmvCalculator)),
    );
    await tester.tap(find.text('Choose a dive'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(834, 1210);
    await tester.pumpAndSettle();
    expect(find.byType(RmvCalculator), findsNothing);

    await tester.tap(find.textContaining('Reef'));
    await tester.pumpAndSettle();
    await finish(tester, 'Reef', _dive(start: 210));

    expect(state().diveLabel, startsWith('Reef'));
    expect(start(), 210);
  });

  testWidgets('says so when the dive cannot be loaded', (tester) async {
    await pump(tester);
    await choose(tester, 'Reef');
    await finish(tester, 'Reef', null);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(state().diveLabel, isNull);
  });

  testWidgets('says so when loading fails, unless another dive was chosen', (
    tester,
  ) async {
    await pump(tester);
    await choose(tester, 'Reef');
    await choose(tester, 'Wreck');
    repository.loads['Reef']!.completeError(StateError('gone'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    repository.loads['Wreck']!.completeError(StateError('gone'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
