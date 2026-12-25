import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/pages/chart_presets_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

import '../../../../helpers/fake_chart_preset_repository.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';

ChartPreset _preset(
  String id,
  String name, {
  Set<ChartPresetSwitch> on = const {},
  ChartPresetRule rule = ChartPresetRule.none,
  int sortOrder = 0,
}) => ChartPreset(
  id: id,
  diverId: 'me',
  name: name,
  values: ChartPresetValues(
    switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
    rightAxisMetric: ProfileRightAxisMetric.temperature,
  ),
  rule: rule,
  sortOrder: sortOrder,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final _three = [
  _preset(
    'a',
    'Tech CCR',
    on: {ChartPresetSwitch.ppO2, ChartPresetSwitch.ceiling},
    rule: const ChartPresetRule(
      modes: {DiveMode.ccr},
      helium: HeliumCondition.withHelium,
    ),
  ),
  _preset(
    'b',
    'Reef',
    on: {ChartPresetSwitch.temperature},
    rule: const ChartPresetRule(
      modes: {DiveMode.oc},
      deco: DecoCondition.noDeco,
    ),
    sortOrder: 1,
  ),
  _preset('c', 'Mine', on: {ChartPresetSwitch.sac}, sortOrder: 2),
];

void main() {
  Future<FakeChartPresetRepository> open(
    WidgetTester tester, {
    List<ChartPreset> presets = const [],
    Size size = const Size(800, 1400),
    Object? listError,
    bool fromSettings = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final repo = FakeChartPresetRepository(presets);
    final router = GoRouter(
      initialLocation: fromSettings ? '/settings' : '/settings/chart-presets',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/settings/chart-presets'),
              child: const Text('open presets'),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/chart-presets',
          builder: (_, _) => const ChartPresetsPage(),
          routes: [
            GoRoute(
              path: ':presetId',
              builder: (_, state) => Scaffold(
                body: Text('editor ${state.pathParameters['presetId']}'),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          chartPresetRepositoryProvider.overrideWithValue(repo),
          chartPresetsProvider.overrideWith(
            (ref) => listError != null
                ? Future.error(listError)
                : repo.getAll('me', builtIn: builtInChartPresetValues),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  final defaultShown = builtInChartPresetValues.shownCount;

  testWidgets('with no named presets it shows the help, Default and Add', (
    tester,
  ) async {
    await open(tester);

    expect(find.textContaining('first preset below'), findsOneWidget);
    expect(find.textContaining('Drag to change the order'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(
      find.text('Used when no rule matches · Shown: $defaultShown'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FloatingActionButton, 'Add preset'), findsOne);
    expect(find.byType(ChartPresetTile), findsNothing);
    expect(find.byTooltip('Delete preset'), findsNothing);
    expect(find.byType(ReorderableDragStartListener), findsNothing);
  });

  testWidgets('lists the presets in order with their rule and count', (
    tester,
  ) async {
    await open(tester, presets: _three);

    final names = tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name);
    expect(names, ['Tech CCR', 'Reef', 'Mine']);
    expect(find.text('CCR, With helium · Shown: 2'), findsOneWidget);
    expect(find.text('OC, No-deco dives · Shown: 1'), findsOneWidget);
    expect(find.text('Picked by hand · Shown: 1'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Default')).dy,
      greaterThan(tester.getTopLeft(find.text('Mine')).dy),
    );
  });

  testWidgets('a row has two actions only: edit and delete', (tester) async {
    await open(tester, presets: _three);

    final row = find.widgetWithText(ChartPresetTile, 'Reef');
    expect(
      find.descendant(of: row, matching: find.byType(IconButton)),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: row, matching: find.byTooltip('Edit preset')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byTooltip('Delete preset')),
      findsOneWidget,
    );
    expect(find.byType(PopupMenuButton<Object>), findsNothing);
  });

  testWidgets('delete removes the row, and Undo puts it back in place', (
    tester,
  ) async {
    final repo = await open(tester, presets: _three);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ChartPresetTile, 'Reef'),
        matching: find.byTooltip('Delete preset'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reef'), findsNothing);
    expect(find.text('Reef deleted'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(repo.restored.single.id, 'b');
    final names = tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name);
    expect(names, ['Tech CCR', 'Reef', 'Mine']);
  });

  testWidgets('a delete that fails keeps the row and says why', (tester) async {
    final repo = await open(tester, presets: _three);
    repo.fail = StateError('disk full');

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ChartPresetTile, 'Reef'),
        matching: find.byTooltip('Delete preset'),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(ChartPresetTile, 'Reef'), findsOneWidget);
    expect(find.text('Reef deleted'), findsNothing);
    expect(find.textContaining('disk full'), findsOneWidget);
  });

  testWidgets('an Undo that fails says why', (tester) async {
    final repo = await open(tester, presets: _three);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ChartPresetTile, 'Reef'),
        matching: find.byTooltip('Delete preset'),
      ),
    );
    await tester.pumpAndSettle();
    repo.fail = StateError('disk full');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repo.restored, isEmpty);
    expect(find.textContaining('disk full'), findsOneWidget);
  });

  testWidgets('an add that fails says why', (tester) async {
    final repo = await open(tester);
    repo.fail = StateError('disk full');

    await tester.tap(find.text('Add preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cave');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repo.presets, isEmpty);
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.textContaining('editor'), findsNothing);
  });

  testWidgets('a view-only browser lists the presets and offers no change', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await open(tester, presets: _three);

    expect(find.byType(ViewOnlySettingsNote), findsOneWidget);
    expect(find.text('Add preset'), findsNothing);
    expect(find.byTooltip('Delete preset'), findsNothing);
    expect(find.byKey(chartPresetDragHandleKey('b')), findsNothing);
    // Nothing can be moved, so the help says how a preset is picked and
    // not how to reorder.
    expect(find.textContaining('first preset below'), findsOneWidget);
    expect(find.textContaining('Drag'), findsNothing);
    // Nothing can be edited, so a row says only that it opens.
    expect(find.byTooltip('Edit preset'), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(4));

    // A preset can still be opened, to see what it holds.
    await tester.tap(find.text('Reef'));
    await tester.pumpAndSettle();
    expect(find.text('editor b'), findsOneWidget);
  });

  testWidgets('Add refuses an empty name', (tester) async {
    final repo = await open(tester);

    await tester.tap(find.text('Add preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a name'), findsOneWidget);
    expect(repo.presets, isEmpty);
  });

  testWidgets('Enter in the name field adds the preset', (tester) async {
    final repo = await open(tester);

    await tester.tap(find.text('Add preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cave');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(repo.presets.single.name, 'Cave');
  });

  testWidgets('Cancel in the name dialog adds nothing', (tester) async {
    final repo = await open(tester);

    await tester.tap(find.text('Add preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cave');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(repo.presets, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a list that fails to load says why', (tester) async {
    await open(tester, listError: StateError('disk full'));

    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.byType(ChartPresetTile), findsNothing);
  });

  testWidgets('the back button returns to Settings', (tester) async {
    await open(tester, fromSettings: true);
    await tester.tap(find.text('open presets'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('open presets'), findsOneWidget);
    expect(find.byType(ChartPresetsPage), findsNothing);
  });

  testWidgets('Add creates a preset from Default and opens its editor', (
    tester,
  ) async {
    final repo = await open(tester, presets: _three);

    await tester.tap(find.text('Add preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Cave  ');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final created = repo.presets.last;
    expect(created.name, 'Cave');
    expect(created.values, builtInChartPresetValues);
    expect(created.rule, ChartPresetRule.none);
    expect(repo.presets.map((p) => p.name), [
      'Tech CCR',
      'Reef',
      'Mine',
      'Cave',
    ]);
    expect(find.text('editor ${created.id}'), findsOneWidget);
  });

  testWidgets('the edit button and the row open the editor', (tester) async {
    await open(tester, presets: _three);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ChartPresetTile, 'Mine'),
        matching: find.byTooltip('Edit preset'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('editor c'), findsOneWidget);
  });

  testWidgets('Default opens its editor', (tester) async {
    await open(tester);

    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();

    expect(find.text('editor default'), findsOneWidget);
  });

  testWidgets('dragging a row writes the new order', (tester) async {
    final repo = await open(tester, presets: _three);

    final handle = find.byKey(chartPresetDragHandleKey('c'));
    final top = tester.getTopLeft(find.byType(ChartPresetTile).first);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final distance = top.dy - 40 - tester.getCenter(handle).dy;
    for (var i = 1; i <= 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(repo.reorders.single, ['c', 'a', 'b']);
    final names = tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name);
    expect(names, ['Mine', 'Tech CCR', 'Reef']);
  });

  testWidgets('a dropped row stays where it was dropped while it is saved', (
    tester,
  ) async {
    final repo = await open(tester, presets: _three);
    final write = Completer<void>();
    repo.hold = write.future;

    final handle = find.byKey(chartPresetDragHandleKey('c'));
    final top = tester.getTopLeft(find.byType(ChartPresetTile).first);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final distance = top.dy - 40 - tester.getCenter(handle).dy;
    for (var i = 1; i <= 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    List<String> shown() => tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name)
        .toList();
    expect(shown(), ['Mine', 'Tech CCR', 'Reef'], reason: 'not yet stored');

    write.complete();
    await tester.pumpAndSettle();
    expect(shown(), ['Mine', 'Tech CCR', 'Reef']);
  });

  testWidgets('a dropped row stays put through a reload in the old order', (
    tester,
  ) async {
    final repo = await open(tester, presets: _three);
    final write = Completer<void>();
    repo.hold = write.future;

    final handle = find.byKey(chartPresetDragHandleKey('c'));
    final top = tester.getTopLeft(find.byType(ChartPresetTile).first);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final distance = top.dy - 40 - tester.getCenter(handle).dy;
    for (var i = 1; i <= 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Some other write (a sync, say) reloads the list before this one lands.
    ProviderScope.containerOf(
      tester.element(find.byType(ChartPresetsPage)),
    ).invalidate(chartPresetsProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    List<String> shown() => tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name)
        .toList();
    expect(shown(), ['Mine', 'Tech CCR', 'Reef']);

    write.complete();
    await tester.pumpAndSettle();
    expect(shown(), ['Mine', 'Tech CCR', 'Reef']);
  });

  testWidgets('a reorder that fails to save puts the row back and says why', (
    tester,
  ) async {
    final repo = await open(tester, presets: _three);
    repo.fail = StateError('disk full');

    final handle = find.byKey(chartPresetDragHandleKey('c'));
    final top = tester.getTopLeft(find.byType(ChartPresetTile).first);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final distance = top.dy - 40 - tester.getCenter(handle).dy;
    for (var i = 1; i <= 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final names = tester
        .widgetList<ChartPresetTile>(find.byType(ChartPresetTile))
        .map((tile) => tile.preset.name);
    expect(names, ['Tech CCR', 'Reef', 'Mine']);
    expect(find.textContaining('disk full'), findsOneWidget);
  });

  testWidgets('thirty presets with 40-character names fit a phone', (
    tester,
  ) async {
    await open(
      tester,
      size: const Size(360, 720),
      presets: [
        for (var i = 0; i < 30; i++)
          _preset(
            'p$i',
            '${'W' * 37} $i'.padRight(40, 'W').substring(0, 40),
            on: ChartPresetSwitch.values.toSet(),
            rule: const ChartPresetRule(
              modes: {DiveMode.oc, DiveMode.ccr, DiveMode.scr, DiveMode.gauge},
              helium: HeliumCondition.withoutHelium,
              deco: DecoCondition.noDeco,
            ),
            sortOrder: i,
          ),
      ],
    );

    expect(tester.takeException(), isNull);

    await tester.dragUntilVisible(
      find.text('Default'),
      find.byType(CustomScrollView),
      const Offset(0, -400),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getBottomLeft(find.text('Default')).dy,
      lessThan(tester.getTopLeft(find.byType(FloatingActionButton)).dy),
      reason: 'the last row clears the Add button',
    );
  });
}
