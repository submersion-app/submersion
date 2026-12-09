import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/enums.dart' hide Visibility;
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/pages/tank_presets_page.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fab_clearance.dart';
import '../../../../helpers/mock_providers.dart';

void main() {
  group('TankPresetsPage', () {
    testWidgets('renders built-in presets with imperial volume and pressure', (
      tester,
    ) async {
      // Tall enough that the list builds every preset it checks below the
      // default-cylinder switches.
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final builtInPresets = TankPresets.all
          .map((p) => TankPresetEntity.fromBuiltIn(p))
          .toList();

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // Create a mock settings notifier with imperial units
      final mockSettings = MockSettingsNotifier();
      await mockSettings.setVolumeUnit(VolumeUnit.cubicFeet);
      await mockSettings.setPressureUnit(PressureUnit.psi);

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
          GoRoute(
            path: '/tank-presets/new',
            builder: (context, state) => const Scaffold(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => mockSettings),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier(builtInPresets),
            ),
          ].cast(),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the page renders
      expect(find.byType(TankPresetsPage), findsOneWidget);

      // AL80 should show 77 cuft (ratedCapacityCuft=77.4, decimals=0)
      expect(find.textContaining('77 cuft'), findsOneWidget);

      // AL80 working pressure 206.843 bar = ~3000 psi, displayed as "3000 psi"
      expect(find.textContaining('3000 psi'), findsWidgets);

      // AL100 (issue #1557): 100 cuft at its own 3300 psi service pressure,
      // listed alongside the 3000 psi aluminium tanks.
      expect(find.text('AL100'), findsOneWidget);
      expect(find.textContaining('3300 psi'), findsOneWidget);
    });

    testWidgets('the last preset clears the Add button (#2029)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier(
                TankPresets.all.map(TankPresetEntity.fromBuiltIn).toList(),
              ),
            ),
          ].cast(),
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLastRowClearOfFab(tester);
    });

    testWidgets('a custom preset whose slug collides with a built-in keeps its '
        'own name', (tester) async {
      // TankPresetEntity.generateSlug('Steel 12L') is 'steel12l', but a diver
      // can land on a built-in slug exactly -- nothing rejects a custom preset
      // named so that it slugs to one. Only isBuiltIn rows may be relabelled
      // from the built-in translation table.
      final now = DateTime(2026);
      final presets = [
        TankPresetEntity.fromBuiltIn(TankPresets.steel12),
        TankPresetEntity(
          id: 'custom-1',
          name: 'steel12',
          displayName: 'My Steel 12L',
          volumeLiters: 12,
          workingPressureBar: 232,
          material: TankMaterial.steel,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final mockSettings = MockSettingsNotifier();
      // Tall enough that the lazily built list reaches the built-in row
      // below the default-tank settings.
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
          GoRoute(
            path: '/tank-presets/new',
            builder: (context, state) => const Scaffold(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => mockSettings),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier(presets),
            ),
          ].cast(),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Steel 12L'), findsOneWidget);
      expect(find.text('Steel 12L'), findsOneWidget);
    });

    testWidgets('a built-in shadowed by the diver\'s own default is not '
        'marked default (#3343)', (tester) async {
      // The diver's own "steel12" is what the name resolves to for new
      // dives, imports and downloads, so only it carries the default star.
      // The built-in's star cannot make the built-in the default either:
      // the name would still resolve to the diver's own.
      // Tall enough that the lazily built list reaches the built-in row
      // below the default-tank settings.
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpPresetsPage(tester, [
        TankPresetEntity.fromBuiltIn(TankPresets.steel12),
        _custom('custom-1', 'steel12', 'My Steel 12L', 12),
      ], defaultTankPreset: 'steel12');

      expect(
        find.descendant(
          of: _row('My Steel 12L'),
          matching: find.byIcon(Icons.star),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row('Steel 12L'),
          matching: find.byIcon(Icons.star),
        ),
        findsNothing,
      );
      final builtInStarSlot = tester.widget<Visibility>(
        find.ancestor(
          of: find.descendant(
            of: _row('Steel 12L'),
            matching: find.byIcon(Icons.star_outline),
          ),
          matching: find.byType(Visibility),
        ),
      );
      expect(builtInStarSlot.visible, isFalse);
      // Pickers always offer the default's name, so hiding it does nothing:
      // the switch stays out of reach, as for the default itself.
      final switchSlot = tester.widget<Visibility>(
        find.ancestor(
          of: find.byKey(const ValueKey('tank-preset-visible-steel12')),
          matching: find.byType(Visibility),
        ),
      );
      expect(switchSlot.visible, isFalse);
    });

    testWidgets('of two custom presets sharing the default\'s name, only '
        'the lowest id is marked default', (tester) async {
      // Creating "Dubbel 7" twice gives two presets named dubbel_7; the
      // name resolves to the lowest id, so only that one carries the star.
      await _pumpPresetsPage(tester, [
        _custom('dubbel_7_1a2b3c4d', 'dubbel_7', 'Dubbel 7 (copy)', 7),
        _custom('dubbel_7', 'dubbel_7', 'Dubbel 7', 14),
      ], defaultTankPreset: 'dubbel_7');

      expect(
        find.descendant(
          of: _row('Dubbel 7'),
          matching: find.byIcon(Icons.star),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row('Dubbel 7 (copy)'),
          matching: find.byIcon(Icons.star),
        ),
        findsNothing,
      );
    });

    group('deleting a custom preset named as the default', () {
      Future<void> deleteRow(WidgetTester tester, String title) async {
        await tester.tap(
          find.descendant(
            of: _row(title),
            matching: find.byIcon(Icons.delete_outline),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
      }

      testWidgets('keeps the default while another of that name remains', (
        tester,
      ) async {
        final (:settings, router: _) = await _pumpPresetsPage(tester, [
          _custom('dubbel_7', 'dubbel_7', 'Dubbel 7', 7),
          _custom('dubbel_7_1a2b3c4d', 'dubbel_7', 'Dubbel 7 (copy)', 7),
        ], defaultTankPreset: 'dubbel_7');

        await deleteRow(tester, 'Dubbel 7');

        expect(settings.state.defaultTankPreset, 'dubbel_7');
      });

      testWidgets('keeps the default while a built-in of that name remains', (
        tester,
      ) async {
        // Once the diver's own steel12 is gone, the name resolves to the
        // built-in Steel 12L, so the default is still a real cylinder.
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final (:settings, router: _) = await _pumpPresetsPage(tester, [
          TankPresetEntity.fromBuiltIn(TankPresets.steel12),
          _custom('custom-1', 'steel12', 'My Steel 12L', 12),
        ], defaultTankPreset: 'steel12');

        await tester.tap(
          find.descendant(
            of: _row('My Steel 12L'),
            matching: find.byIcon(Icons.delete_outline),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('reset to AL80'), findsNothing);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(settings.state.defaultTankPreset, 'steel12');
      });

      testWidgets('resets the default when it was the last of that name', (
        tester,
      ) async {
        final (:settings, router: _) = await _pumpPresetsPage(tester, [
          _custom('dubbel_7', 'dubbel_7', 'Dubbel 7', 7),
        ], defaultTankPreset: 'dubbel_7');

        await deleteRow(tester, 'Dubbel 7');

        expect(settings.state.defaultTankPreset, 'al80');
      });

      testWidgets('resets the default even when the page closes during the '
          'delete', (tester) async {
        final deleteGate = Completer<void>();
        final (:settings, :router) = await _pumpPresetsPage(
          tester,
          [_custom('dubbel_7', 'dubbel_7', 'Dubbel 7', 7)],
          defaultTankPreset: 'dubbel_7',
          onDelete: () => deleteGate.future,
          pushedOverHome: true,
        );

        await deleteRow(tester, 'Dubbel 7');
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byType(TankPresetsPage), findsNothing);
        deleteGate.complete();
        await tester.pumpAndSettle();

        expect(settings.state.defaultTankPreset, 'al80');
      });
    });

    testWidgets('labels the show switch column', (tester) async {
      final builtInPresets = TankPresets.all
          .map((p) => TankPresetEntity.fromBuiltIn(p))
          .toList();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier(builtInPresets),
            ),
          ].cast(),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final label = find.text('Show');
      expect(label, findsOneWidget);
      final firstSwitch = find.byKey(
        const ValueKey('tank-preset-visible-al100'),
      );
      expect(
        tester.getCenter(label).dx,
        moreOrLessEquals(tester.getCenter(firstSwitch).dx, epsilon: 0.5),
      );
    });
  });

  group('TankPresetsPage hiding built-in presets (issue #2305)', () {
    late MockSettingsNotifier mockSettings;

    Future<void> pumpPage(
      WidgetTester tester, {
      List<TankPresetEntity>? presets,
    }) async {
      // Tall enough that every built-in tile is built at once.
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      mockSettings = MockSettingsNotifier();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => mockSettings),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier(
                presets ??
                    TankPresets.all.map(TankPresetEntity.fromBuiltIn).toList(),
              ),
            ),
          ].cast(),
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder switchFor(String name) =>
        find.byKey(ValueKey('tank-preset-visible-$name'));

    testWidgets('every built-in preset but the default has a switch', (
      tester,
    ) async {
      await pumpPage(tester);

      // AL80 is the default out of the box.
      expect(mockSettings.state.defaultTankPreset, 'al80');
      expect(switchFor('al80').hitTestable(), findsNothing);
      for (final preset in TankPresets.all.where((p) => p.name != 'al80')) {
        expect(switchFor(preset.name).hitTestable(), findsOneWidget);
        expect(tester.widget<Switch>(switchFor(preset.name)).value, isTrue);
      }
    });

    testWidgets('a custom preset has no switch', (tester) async {
      final now = DateTime(2026);
      await pumpPage(
        tester,
        presets: [
          TankPresetEntity(
            id: 'custom-1',
            name: 'mine',
            displayName: 'My Tank',
            volumeLiters: 12,
            workingPressureBar: 232,
            material: TankMaterial.steel,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      expect(find.text('My Tank'), findsOneWidget);
      // Only the two default-cylinder switches: applyToImports and the
      // regulator suggestion (#5569).
      expect(find.byType(Switch), findsNWidgets(2));
    });

    // Issue #5569: the tank editor's regulator suggestion can be turned off.
    testWidgets('the suggest-regulator switch reflects and sets the setting', (
      tester,
    ) async {
      await pumpPage(tester);
      final toggle = find.byKey(const Key('suggest-regulator-switch'));

      expect(find.text('Suggest regulator from last dive'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(mockSettings.state.suggestRegulatorFromLastDive, isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    });

    testWidgets('switching a preset off hides it and on shows it again', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.tap(switchFor('hp80'));
      await tester.pumpAndSettle();
      expect(mockSettings.state.hiddenTankPresetIds, {'hp80'});
      expect(tester.widget<Switch>(switchFor('hp80')).value, isFalse);
      final tile = tester.widget<ListTile>(
        find.ancestor(of: find.text('HP80'), matching: find.byType(ListTile)),
      );
      // Dimmed, but not disabled: its star and switch stay usable.
      expect(tile.enabled, isTrue);
      expect(tile.textColor, isNotNull);

      await tester.tap(switchFor('hp80'));
      await tester.pumpAndSettle();
      expect(mockSettings.state.hiddenTankPresetIds, isEmpty);
      expect(tester.widget<Switch>(switchFor('hp80')).value, isTrue);
    });

    testWidgets('starring a hidden preset makes it the visible default', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.tap(switchFor('lp85'));
      await tester.pumpAndSettle();
      expect(mockSettings.state.hiddenTankPresetIds, {'lp85'});

      final lp85Tile = find.ancestor(
        of: find.text('LP85'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: lp85Tile,
          matching: find.byIcon(Icons.star_outline),
        ),
      );
      await tester.pumpAndSettle();

      expect(mockSettings.state.defaultTankPreset, 'lp85');
      expect(mockSettings.state.hiddenTankPresetIds, isEmpty);
      expect(switchFor('lp85').hitTestable(), findsNothing);
      expect(switchFor('al80').hitTestable(), findsOneWidget);
    });

    testWidgets('a built-in preset offers Duplicate, a custom one does not '
        '(#800)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final custom = TankPresetEntity(
        id: 'c1',
        diverId: 'diver-1',
        name: 'my_twin',
        displayName: 'My Twin',
        volumeLiters: 24,
        workingPressureBar: 232,
        material: TankMaterial.steel,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TankPresetsPage(),
          ),
          GoRoute(
            path: '/tank-presets/new',
            builder: (context, state) => Scaffold(
              body: Text('new from ${state.uri.queryParameters['from']}'),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            tankPresetListNotifierProvider.overrideWith(
              (ref) => _MockTankPresetListNotifier([
                custom,
                ...TankPresets.all.map(TankPresetEntity.fromBuiltIn),
              ]),
            ),
          ].cast(),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('tank-preset-duplicate-my_twin')),
        findsNothing,
      );
      final duplicate = find.byKey(const Key('tank-preset-duplicate-al80'));
      await tester.scrollUntilVisible(
        duplicate,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(duplicate);
      await tester.pumpAndSettle();
      expect(find.text('new from al80'), findsOneWidget);
    });
  });
}

Finder _row(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(ListTile));

TankPresetEntity _custom(
  String id,
  String name,
  String displayName,
  double volume,
) => TankPresetEntity(
  id: id,
  name: name,
  displayName: displayName,
  volumeLiters: volume,
  workingPressureBar: 232,
  material: TankMaterial.steel,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// Pumps the presets page over [presets] with [defaultTankPreset] as the
/// diver's default, returning the settings notifier it reads and its router.
/// [onDelete] stands in for the delete; [pushedOverHome] opens the page over
/// a home route it can be popped back to.
Future<({MockSettingsNotifier settings, GoRouter router})> _pumpPresetsPage(
  WidgetTester tester,
  List<TankPresetEntity> presets, {
  required String defaultTankPreset,
  Future<void> Function()? onDelete,
  bool pushedOverHome = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = MockSettingsNotifier();
  await settings.setDefaultTankPreset(defaultTankPreset);
  final router = GoRouter(
    initialLocation: pushedOverHome ? '/' : '/presets',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(),
        routes: [
          GoRoute(
            path: 'presets',
            builder: (context, state) => const TankPresetsPage(),
          ),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => settings),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        tankPresetListNotifierProvider.overrideWith(
          (ref) => _MockTankPresetListNotifier(presets, onDelete: onDelete),
        ),
      ].cast(),
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (pushedOverHome) {
    router.push('/presets');
    await tester.pumpAndSettle();
  }
  return (settings: settings, router: router);
}

/// Simple mock that directly holds preset data in state
class _MockTankPresetListNotifier
    extends StateNotifier<AsyncValue<List<TankPresetEntity>>>
    implements TankPresetListNotifier {
  _MockTankPresetListNotifier(List<TankPresetEntity> presets, {this.onDelete})
    : super(AsyncValue.data(presets));

  final Future<void> Function()? onDelete;

  @override
  Future<void> refresh() async {}

  @override
  Future<TankPresetEntity> addPreset(TankPresetEntity preset) async => preset;

  @override
  Future<void> updatePreset(TankPresetEntity preset) async {}

  @override
  Future<void> deletePreset(String id) async => onDelete?.call();
}
